-- Controller paths/modes adapted and reduced from Catse's VRMod (BSD-3-Clause):
-- lua/vrmod/vrmod_steamvr_bindings.lua, d9580f4fcf0889e44d172dbd9f974e10db01585e.
-- See THIRD_PARTY_NOTICES.md. No gameplay commands are dispatched here.
local directory = "vrmod2/bindings_v1/"
local manifestPath = directory .. "action_manifest.txt"
local controllers = {
	{controllerType = "vive_controller", axis = "trackpad", mode = "trackpad", useHand = "right"},
	{controllerType = "oculus_touch", axis = "joystick", mode = "joystick", useHand = "left"},
	{controllerType = "holographic_controller", axis = "trackpad", mode = "trackpad", useHand = "right"},
	{controllerType = "knuckles", axis = "thumbstick", mode = "joystick", useHand = "right"},
	{controllerType = "vive_cosmos_controller", axis = "joystick", mode = "joystick", useHand = "left"}
}
local definitions = {
	{"/actions/base/in/pose_lefthand", "pose", "Left Hand Pose"},
	{"/actions/base/in/pose_righthand", "pose", "Right Hand Pose"},
	{"/actions/main/in/boolean_primaryfire", "boolean", "Primary Button (Presentation Only)"},
	{"/actions/main/in/boolean_use", "boolean", "Use Button (Presentation Only)"},
	{"/actions/main/in/boolean_exit", "boolean", "Exit VR"},
	{"/actions/main/in/vector2_walkdirection", "vector2", "Walk Axis (Presentation Only)"},
	{"/actions/main/in/vector2_smoothturn", "vector2", "Turn Axis (Presentation Only)"}
}

local function source(hand, input, mode, component, action)
	return {
		path = "/user/hand/" .. hand .. "/input/" .. input,
		mode = mode,
		inputs = {[component] = {output = "/actions/main/in/" .. action}}
	}
end

local function makeBinding(controller)
	local use = source(controller.useHand, "grip", "button", "click", "boolean_use")

	if controller.controllerType == "knuckles" then
		use.parameters = {
			force_input = "force", click_activate_threshold = "0.45",
			click_deactivate_threshold = "0.4", haptic_amplitude = "0"
		}
	end

	local walk = source("left", controller.axis, controller.mode, "position", "vector2_walkdirection")
	local turn = source("right", controller.axis, controller.mode, "position", "vector2_smoothturn")
	walk.parameters = {deadzone_pct = controller.mode == "joystick" and "10" or "0"}
	turn.parameters = {deadzone_pct = controller.mode == "joystick" and "10" or "70"}
	local sources = {
		source("right", "trigger", "button", "click", "boolean_primaryfire"),
		use, walk, turn
	}
	local exitInput = "application_menu"
	if controller.controllerType == "oculus_touch" or controller.controllerType == "vive_cosmos_controller" then exitInput = "y" end
	if controller.controllerType == "knuckles" then exitInput = "b" end
	-- Exit is the only added mapping; avoid the system-reserved menu button on Touch/Index.
	table.insert(sources, source("left", exitInput, "button", "click", "boolean_exit"))

	return {
		action_manifest_version = 0,
		app_key = "system.generated.gmod.exe",
		category = "steamvr_input",
		controller_type = controller.controllerType,
		description = "VRMod2 minimal presentation bindings v1",
		name = "VRMod2 Default v1",
		bindings = {
			["/actions/base"] = {
				poses = {
					{output = "/actions/base/in/pose_lefthand", path = "/user/hand/left/pose/raw"},
					{output = "/actions/base/in/pose_righthand", path = "/user/hand/right/pose/raw"}
				}
			},
			["/actions/main"] = {sources = sources}
		}
	}
end

local function validBinding(binding, controllerType)
	if type(binding) ~= "table" or binding.controller_type ~= controllerType
		or type(binding.bindings) ~= "table"
		or type(binding.bindings["/actions/base"]) ~= "table"
		or type(binding.bindings["/actions/base"].poses) ~= "table"
		or type(binding.bindings["/actions/main"]) ~= "table"
		or type(binding.bindings["/actions/main"].sources) ~= "table" then return false end

	local poses = {}

	for _, pose in ipairs(binding.bindings["/actions/base"].poses) do
		if type(pose) ~= "table" or type(pose.output) ~= "string" or type(pose.path) ~= "string" then return false end
		poses[pose.output] = true
	end

	if not poses["/actions/base/in/pose_lefthand"] or not poses["/actions/base/in/pose_righthand"] then return false end
	local knownOutputs = {}
	for _, definition in ipairs(definitions) do knownOutputs[definition[1]] = true end

	for _, input in ipairs(binding.bindings["/actions/main"].sources) do
		if type(input) ~= "table" or type(input.path) ~= "string"
			or type(input.mode) ~= "string" or type(input.inputs) ~= "table" then return false end

		for _, component in pairs(input.inputs) do
			if type(component) ~= "table" or not knownOutputs[component.output] then return false end
		end
	end

	return true
end

local function validManifest(manifest)
	if type(manifest) ~= "table" or type(manifest.actions) ~= "table"
		or #manifest.actions ~= #definitions or type(manifest.action_sets) ~= "table"
		or #manifest.action_sets ~= 2 or type(manifest.default_bindings) ~= "table"
		or #manifest.default_bindings ~= #controllers then return false end

	local actionTypes = {}
	for _, action in ipairs(manifest.actions) do
		if type(action) ~= "table" or type(action.name) ~= "string" then return false end
		if actionTypes[action.name] then return false end
		actionTypes[action.name] = action.type
	end

	for _, definition in ipairs(definitions) do
		if actionTypes[definition[1]] ~= definition[2] then return false end
	end

	local sets = {}
	for _, set in ipairs(manifest.action_sets) do
		if type(set) ~= "table" or type(set.name) ~= "string" then return false end
		sets[set.name] = true
	end

	if not sets["/actions/base"] or not sets["/actions/main"] then return false end
	local urls = {}

	for _, binding in ipairs(manifest.default_bindings) do
		if type(binding) ~= "table" or type(binding.controller_type) ~= "string" then return false end
		urls[binding.controller_type] = binding.binding_url
	end

	for _, controller in ipairs(controllers) do
		if urls[controller.controllerType] ~= "vrmod_bindings_" .. controller.controllerType .. ".txt" then return false end
	end

	return true
end

local function ensureJson(path, default, validate)
	local text = file.Read(path, "DATA")

	if file.Exists(path, "DATA") then
		if type(text) == "string" and validate(util.JSONToTable(text)) then return true end
		return false, {code = "bindings_invalid", message = "Invalid existing bindings file (preserved): " .. path}
	end

	text = util.TableToJSON(default, true)

	if type(text) ~= "string" or not validate(util.JSONToTable(text)) then
		return false, {code = "bindings_encode_failed", message = "Unable to encode bindings: " .. path}
	end

	file.Write(path, text)
	local readback = file.Read(path, "DATA")

	if readback ~= text or not validate(util.JSONToTable(readback)) then
		return false, {code = "bindings_write_failed", message = "Bindings readback failed: " .. path}
	end

	return true
end

local function ensureBindings()
	file.CreateDir("vrmod2/bindings_v1")
	local manifest = {
		actions = {}, default_bindings = {},
		action_sets = {{name = "/actions/base", usage = "leftright"}, {name = "/actions/main", usage = "leftright"}},
		localization = {{language_tag = "en_us", ["/actions/base"] = "Base", ["/actions/main"] = "Presentation"}}
	}

	-- HMD is supplied automatically by native GetPoses; only hands need pose actions.
	for _, definition in ipairs(definitions) do
		table.insert(manifest.actions, {name = definition[1], type = definition[2], requirement = "optional"})
		manifest.localization[1][definition[1]] = definition[3]
	end

	-- All referenced files must be ready before the caller registers the manifest.
	for _, controller in ipairs(controllers) do
		local filename = "vrmod_bindings_" .. controller.controllerType .. ".txt"
		local ok, err = ensureJson(directory .. filename, makeBinding(controller), function(binding)
			return validBinding(binding, controller.controllerType)
		end)

		if not ok then return false, err end
		table.insert(manifest.default_bindings, {controller_type = controller.controllerType, binding_url = filename})
	end

	local ok, err = ensureJson(manifestPath, manifest, validManifest)
	if not ok then return false, err end
	return true, manifestPath
end

return function()
	local ok, ready, pathOrError = pcall(ensureBindings)
	if not ok then return false, {code = "bindings_io_failed", message = tostring(ready)} end
	return ready, pathOrError
end
