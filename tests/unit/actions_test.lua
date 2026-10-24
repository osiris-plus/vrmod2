local createActions = dofile("lua/vrmod2/input/cl_actions.lua")
local events = {}
local actions = createActions(function(name, value)
	table.insert(events, {name = name, value = value})
end)

local function expectEvent(index, name, value)
	assert(events[index] and events[index].name == name and events[index].value == value, "unexpected transition")
end

local both = {
	left = {action = "boolean_use", value = true},
	right = {action = "boolean_use", value = true}
}
assert(actions.update(both, true))
assert(actions.getState("boolean_use"))
assert(#events == 1)
expectEvent(1, "boolean_use", true)
assert(actions.update(both, true))
both.left.value = false
assert(actions.update(both, true))
assert(#events == 1, "one released source must not release the aggregate")
assert(actions.update({other = {action = "boolean_use", value = true}}, true))
assert(#events == 1, "source replacement must not retrigger the aggregate")
assert(actions.update({}, true))
assert(#events == 2)
expectEvent(2, "boolean_use", false)
assert(not actions.getState("boolean_use"))
assert(not actions.getState("unknown"))

-- Focus loss releases held actions even if the raw source still reports pressed.
assert(actions.update(both, true))
assert(actions.update(both, false))
expectEvent(3, "boolean_use", true)
expectEvent(4, "boolean_use", false)
assert(not actions.status().enabled and actions.status().heldCount == 0)
assert(actions.update(both, false))
assert(actions.releaseAll())
assert(actions.releaseAll())
assert(#events == 4)
assert(actions.update(both, true))
expectEvent(5, "boolean_use", true)

-- Mapping/context changes release the old action before pressing the new one.
assert(actions.update({right = {action = "boolean_exit", value = true}}, true))
expectEvent(6, "boolean_use", false)
expectEvent(7, "boolean_exit", true)
assert(actions.releaseAll())
expectEvent(8, "boolean_exit", false)
assert(#events == 8 and actions.status().heldCount == 0)

local releases = {}
local failing = createActions(function(name, value)
	if not value then releases[name] = true end
	error("consumer failure")
end)
local ok, err = failing.update(both, true)
assert(not ok and err.code == "action_callback_failed")
assert(releases.boolean_use and not failing.getState("boolean_use"))
assert(failing.status().heldCount == 0 and not failing.status().enabled)
assert(failing.releaseAll(), "cleanup remains idempotent after a callback failure")
assert(failing.status().lastError.code == "action_callback_failed")
local attempted, released = {}, {}
local partial = createActions(function(name, value)
	if value then attempted[name] = true else released[name] = true end
	if value then error("press failure") end
end)
assert(not partial.update({a = {action = "a", value = true}, b = {action = "b", value = true}}, true))
for name in pairs(released) do assert(attempted[name], "never release an undispatched press") end
assert(partial.status().heldCount == 0)
local status = failing.status()
status.lastError.code = "changed"
assert(failing.status().lastError.code == "action_callback_failed")

local failRelease = false
releases = {}
local cleanup = createActions(function(name, value)
	if not value then releases[name] = true end
	if failRelease then error("release failure") end
end)
assert(cleanup.update({a = {action = "a", value = true}, b = {action = "b", value = true}}, true))
failRelease = true
ok, err = cleanup.releaseAll()
assert(not ok and err.code == "action_callback_failed")
assert(releases.a and releases.b, "all releases attempted despite callback errors")
assert(cleanup.status().heldCount == 0)
assert(cleanup.releaseAll())

local reentrant
reentrant = createActions(function(_, value)
	if value then reentrant.releaseAll() end
end)
assert(reentrant.update({a = {action = "a", value = true}, b = {action = "b", value = true}}, true))
assert(reentrant.status().heldCount == 0)

-- In-memory DATA/JSON boundary mocks test ownership and failures, not SteamVR parsing.
local stored, encoded, writes = {}, {}, {}
local serial = 0
local failWrite, throwWrite, corruptRead
file = {
	CreateDir = function(path) assert(path == "vrmod2/bindings_v2") end,
	Exists = function(path, realm) assert(realm == "DATA") return stored[path] ~= nil end,
	Read = function(path, realm)
		assert(realm == "DATA")
		if corruptRead and stored[path] then return "corrupt" end
		return stored[path]
	end,
	Write = function(path, text)
		if throwWrite then error("disk failure") end
		table.insert(writes, path)
		if not failWrite then stored[path] = text end
	end
}
util = {
	TableToJSON = function(value, pretty)
		assert(pretty)
		serial = serial + 1
		local text = "json:" .. serial
		encoded[text] = value
		return text
	end,
	JSONToTable = function(text) return encoded[text] end
}
local ensureBindings = dofile("lua/vrmod2/input/cl_bindings.lua")
local manifestPath = "vrmod2/bindings_v2/action_manifest.txt"
local ready, path = ensureBindings()
assert(ready and path == manifestPath and #writes == 6)
assert(writes[6] == manifestPath, "manifest is generated after controller files")
local manifest = encoded[stored[path]]
assert(#manifest.actions == 8 and #manifest.actions < 64)
assert(#manifest.action_sets == 2 and #manifest.default_bindings == 5)
local knownActions = {}
for _, action in ipairs(manifest.actions) do knownActions[action.name] = true end
assert(not knownActions["/actions/base/in/hmd"])

for _, binding in ipairs(manifest.default_bindings) do
	assert(not binding.binding_url:find("/", 1, true), "binding URLs are relative to manifest")
	local controller = encoded[stored["vrmod2/bindings_v2/" .. binding.binding_url]]
	assert(controller.controller_type == binding.controller_type)
	assert(#controller.bindings["/actions/base"].poses == 2)
	local jumpCount = 0

	for _, input in ipairs(controller.bindings["/actions/main"].sources) do
		for _, component in pairs(input.inputs) do assert(knownActions[component.output]) end
		if input.inputs.click and input.inputs.click.output == "/actions/main/in/boolean_jump" then
			jumpCount = jumpCount + 1
			local fallback = binding.controller_type == "vive_controller" or binding.controller_type == "holographic_controller"
			assert(input.path == "/user/hand/right/input/" .. (fallback and "trackpad" or "a"))
		end
		if input.mode == "joystick" then assert(input.parameters.deadzone_pct == "0") end
	end
	assert(jumpCount == 1)
end

assert(ensureBindings())
assert(#writes == 6, "existing defaults must never be rewritten")
local firstBindingPath = writes[1]
local custom = encoded[stored[firstBindingPath]]
custom.name = "Custom user binding"
assert(ensureBindings())
assert(#writes == 6 and encoded[stored[firstBindingPath]].name == "Custom user binding")
stored[firstBindingPath] = "corrupt"
ready, err = ensureBindings()
assert(not ready and err.code == "bindings_invalid" and stored[firstBindingPath] == "corrupt")
stored = {}
writes = {}
failWrite = true
ready, err = ensureBindings()
assert(not ready and err.code == "bindings_write_failed" and not stored[manifestPath])
failWrite = false
throwWrite = true
ready, err = ensureBindings()
assert(not ready and err.code == "bindings_io_failed" and not stored[manifestPath])
throwWrite = false
corruptRead = true
ready, err = ensureBindings()
assert(not ready and err.code == "bindings_write_failed" and not stored[manifestPath])
corruptRead = false
stored = {}
assert(ensureBindings())
encoded[stored[manifestPath]].actions[1].type = "boolean"
ready, err = ensureBindings()
assert(not ready and err.code == "bindings_invalid")

-- Build a customized seven-action v1 snapshot, then migrate without touching it.
stored = {}
writes = {}
assert(ensureBindings())
local legacy = {}
for path, text in pairs(stored) do legacy[path:gsub("bindings_v2", "bindings_v1")] = text end
local oldManifest = encoded[legacy["vrmod2/bindings_v1/action_manifest.txt"]]
table.remove(oldManifest.actions, 8)
for path, text in pairs(legacy) do
	local binding = encoded[text]
	if binding.bindings then
		local sources = binding.bindings["/actions/main"].sources
		for index = #sources, 1, -1 do
			if sources[index].inputs.click and sources[index].inputs.click.output == "/actions/main/in/boolean_jump" then
				table.remove(sources, index)
			end
		end
		binding.name = "User custom"
		sources[3].parameters.deadzone_pct = "23"
		if binding.controller_type == "oculus_touch" then
			table.insert(sources, {path = "/user/hand/right/input/a", mode = "button",
				inputs = {click = {output = "/actions/main/in/boolean_use"}, touch = {output = "/actions/main/in/boolean_primaryfire"}}})
		end
	end
end
stored = legacy
writes = {}
assert(ensureBindings())
assert(#writes == 6)
for path, text in pairs(legacy) do
	if path:find("bindings_v1", 1, true) then assert(stored[path] == text) end
end
local touchPath = "vrmod2/bindings_v2/vrmod_bindings_oculus_touch.txt"
local migrated = encoded[stored[touchPath]]
assert(migrated.name == "User custom")
assert(migrated.bindings["/actions/main"].sources[3].parameters.deadzone_pct == "23")
local a = migrated.bindings["/actions/main"].sources[6]
assert(a.inputs.click.output == "/actions/main/in/boolean_jump")
assert(a.inputs.touch.output == "/actions/main/in/boolean_primaryfire")
local oldTouch = encoded[stored[touchPath:gsub("bindings_v2", "bindings_v1")]]
assert(oldTouch.bindings["/actions/main"].sources[6].inputs.click.output == "/actions/main/in/boolean_use")
assert(ensureBindings() and #writes == 6)
stored[touchPath] = nil
stored[touchPath:gsub("bindings_v2", "bindings_v1")] = "corrupt"
ready, err = ensureBindings()
assert(not ready and err.code == "bindings_invalid" and err.preserved and #writes == 6)

print("actions_test: passed (logical input and mocked bindings storage)")
