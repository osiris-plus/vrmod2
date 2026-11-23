-- Standalone lifecycle mocks only: no game, renderer, native DLL, or SteamVR.
local tests = 0
local createScope = dofile("lua/vrmod2/core/sh_scope.lua")

local function equal(actual, expected)
	assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function test(name, callback)
	local ok, err = pcall(callback)
	if not ok then error(name .. ": " .. tostring(err), 0) end
	tests = tests + 1
	print("PASS " .. name)
end

local function harness()
	local state = { registry = {}, hooks = {}, commands = {}, calls = {}, apis = {}, commandAdds = 0 }
	state.metatables, state.registrations = {}, 0
	-- GMod retains registered metatables after the facade's raw entry is deleted.
	setmetatable(state.registry, {
		__index = function(_, key) return state.metatables[key] end,
		__newindex = function(registry, key, value)
			rawset(registry, key, value)

			if type(key) == "string" and type(value) == "table" then
				state.metatables[key] = value
				state.registrations = state.registrations + 1
			end
		end
	})
	local env = setmetatable({ CLIENT = true, SERVER = false, unpack = table.unpack }, { __index = _G })
	env.net = { Receivers = {}, Receive = function(name, callback) env.net.Receivers[name] = callback end }
	env.Color, env.Vector = function() return {} end, function() return {} end
	state.env = env
	env._G = env
	env.debug = { getregistry = function() return state.registry end }
	env.print = function(message)
		if state.failPrint and message:find(" loaded ", 1, true) then error("print failure") end
	end
	env.ErrorNoHalt = function() end
	env.require = function() error("unexpected native require") end
	env.SysTime = function() return 1 end
	env.KEY_F8 = 119
	env.input = { IsKeyDown = function() return false end }
	env.system = { HasFocus = function() return true end }
	env.LocalPlayer = function() return {} end
	env.IsValid = function() return true end
	env.CreateClientConVar = function(_, default)
		if state.failConfig then error("config failure") end
		return { GetFloat = function() return tonumber(default) end }
	end
	env.hook = {
		Add = function(event, name, callback)
			state.hooks[event .. ":" .. name] = callback
			if state.failHook == event then error("hook failure: " .. event) end
		end,
		Remove = function(event, name) state.hooks[event .. ":" .. name] = nil end,
		Run = function(event, status)
			if event == "VRMod2_LocalStateChanged" and state.onState then state.onState(status) end
		end
	}
	env.concommand = {
		Add = function(name, callback)
			state.commands[name] = callback
			state.commandAdds = state.commandAdds + 1
			if state.commandAdds == state.failCommandAt then error("command failure") end
		end,
		Remove = function(name) state.commands[name] = nil end
	}

	local native = {}
	local names = {
		"GetVersion", "IsHMDPresent", "Init", "Shutdown", "GetDisplayInfo",
		"SetActionManifest", "SetActiveActionSets", "UpdatePosesAndActions",
		"GetPoses", "GetActions", "ShareTextureBegin", "ShareTextureFinish",
		"SetSubmitTextureBounds", "SubmitSharedTexture"
	}

	for _, name in ipairs(names) do
		native[name] = function()
			state.calls[name] = (state.calls[name] or 0) + 1
			if name == "GetVersion" then return 21 end
			if name == "IsHMDPresent" then return true end

			if name == "Init" then
				assert(not state.nativeActive, "another session already initialized")
				state.nativeActive = true
			end

			if state.failNative == name then error("native failure: " .. name) end
			if name == "Shutdown" then state.nativeActive = false end
			if name == "GetPoses" or name == "GetActions" then return {} end
		end
	end

	rawset(state.registry, "vrmod2.native", native)

	function state.load(path)
		return assert(loadfile("lua/" .. path, "t", env))()
	end

	env.include = function(path)
		if state.failInclude == path then error("include failure") end
		if path == "vrmod2/input/cl_bindings.lua" then return function() return true, "manifest.txt" end end

		if path == "vrmod2/tracking/cl_origin.lua" then
			return function() return { reset = function() end, recenter = function() return true end } end
		end

		if path == "vrmod2/tracking/cl_tracking.lua" then
			return function()
				return { clear = function() end, peek = function() end, get = function() end, getRawHmd = function() end }
			end
		end

		if path == "vrmod2/render/cl_renderer.lua" then
			return function()
				return {
					preflight = function() return true end,
					prepare = function() return true end,
					install = function() return true end,
					isBusy = function() return state.renderBusy == true end,
					status = function() return {} end
				}
			end
		end

		local definition = state.load(path)
		if path ~= "vrmod2/sh_api.lua" then return definition end

		return function(...)
			local api = definition(...)
			table.insert(state.apis, api)
			return api
		end
	end

	state.bootstrap = state.load("vrmod2/sh_bootstrap.lua")
	return state
end

local function rejected(callback, code)
	local ok, err = callback()
	equal(ok, false)
	equal(err.code, code)
end

test("registry facade retains deleted registrations", function()
	local state = harness()
	local value = {}
	state.registry.example = value
	state.registry.example = nil
	equal(rawget(state.registry, "example"), nil)
	equal(state.registry.example, value)
	equal(state.registrations, 1)
end)

test("stop restart and bootstrap disposal bypass registry metatable fallback", function()
	local state = harness()
	local staleOwner, staleRuntime = {}, { dispose = function() error("stale runtime") end }
	state.metatables["vrmod2.nativeOwner"] = staleOwner
	state.metatables["vrmod2.runtime"] = staleRuntime
	assert(state.bootstrap())
	local runtime, api = rawget(state.registry, "vrmod2.runtime"), state.env.vrmod
	assert(api.Start())
	assert(api.Stop())
	equal(rawget(state.registry, "vrmod2.nativeOwner"), nil)
	equal(state.registry["vrmod2.nativeOwner"], staleOwner)
	assert(api.Start())
	equal(state.calls.Init, 2)
	assert(runtime.dispose())
	equal(rawget(state.registry, "vrmod2.runtime"), nil)
	equal(state.registry["vrmod2.runtime"], staleRuntime)
	equal(state.env.vrmod, nil)
	equal(state.calls.Shutdown, 2)
	equal(next(state.hooks), nil)
	equal(next(state.commands), nil)
	assert(state.bootstrap())
	assert(state.env.vrmod.Start())
	assert(state.bootstrap())
	rejected(api.Start, "runtime_disposed")
	assert(state.env.vrmod.Start())
	assert(rawget(state.registry, "vrmod2.runtime").dispose())
	equal(state.calls.Init, 4)
	equal(state.calls.Shutdown, 4)
	equal(state.registrations, 0)
end)

test("native export cache ignores fallback and never registers private state", function()
	local state = harness()
	local exports = rawget(state.registry, "vrmod2.native")
	rawset(state.registry, "vrmod2.native", nil)
	state.metatables["vrmod2.native"] = {}
	local requires = 0
	state.env.require = function(name)
		equal(name, "vrmod")
		requires = requires + 1
		state.env.vrmod = exports
	end
	local factory = state.load("vrmod2/backend/cl_openvr.lua")
	assert(factory().probe())
	equal(rawget(state.registry, "vrmod2.native"), exports)
	assert(factory().probe())
	equal(requires, 1)
	equal(state.registrations, 0)
end)

test("stale facade cannot restart, stop, or recenter a disposed runtime", function()
	local state = harness()
	assert(state.bootstrap())
	local previous, oldApi = state.registry["vrmod2.runtime"], state.env.vrmod
	assert(oldApi.Start())
	assert(state.bootstrap())
	equal(state.calls.Shutdown, 1)
	local current, newApi = state.registry["vrmod2.runtime"], state.env.vrmod
	assert(newApi.Start())
	local owner = state.registry["vrmod2.nativeOwner"]

	for _, callback in ipairs({ oldApi.Start, oldApi.Stop, oldApi.Recenter }) do
		rejected(callback, "runtime_disposed")
	end

	equal(oldApi.GetStatus().state, "stopped")
	equal(oldApi.GetPose("hmd"), nil)
	equal(state.calls.Init, 2)
	equal(state.calls.Shutdown, 1)
	equal(state.registry["vrmod2.nativeOwner"], owner)
	equal(newApi.IsActive(), true)
	assert(previous.dispose())
	equal(state.registry["vrmod2.runtime"], current)
	equal(state.env.vrmod, newApi)
	assert(state.commands.vrmod2_start)
	assert(current.dispose())
	equal(state.env.vrmod, nil)
	equal(state.registry["vrmod2.runtime"], nil)
	equal(state.calls.Shutdown, 2)
end)

test("native owner rejects competing and duplicate initialization before native calls", function()
	local state = harness()
	local factory = state.load("vrmod2/backend/cl_openvr.lua")
	local first, second = factory(), factory()
	local firstScope, secondScope = createScope(), createScope()
	assert(first.initialize(firstScope, "manifest.txt"))
	local versionCalls = state.calls.GetVersion
	rejected(function() return second.initialize(secondScope, "manifest.txt") end, "native_session_owned")
	rejected(function() return first.initialize(secondScope, "manifest.txt") end, "native_session_owned")
	equal(state.calls.GetVersion, versionCalls)
	equal(state.calls.Init, 1)
	equal(#secondScope.close(), 0)
	equal(state.calls.Shutdown, nil)
	equal(#firstScope.close(), 0)
	equal(state.registry["vrmod2.nativeOwner"], nil)
	local nextScope = createScope()
	assert(second.initialize(nextScope, "manifest.txt"))
	equal(#firstScope.close(), 0)
	equal(state.calls.Shutdown, 1)
	equal(state.nativeActive, true)
	equal(#nextScope.close(), 0)
	equal(state.calls.Shutdown, 2)
end)

for _, operation in ipairs({ "Init", "SetActionManifest", "SetActiveActionSets" }) do
	test("partial native " .. operation .. " failure rolls back only its owner", function()
		local state = harness()
		state.failNative = operation
		local backend = state.load("vrmod2/backend/cl_openvr.lua")()
		local scope = createScope()
		rejected(function() return backend.initialize(scope, "manifest.txt") end, "native_call_failed")
		assert(state.registry["vrmod2.nativeOwner"])
		equal(#scope.close(), 0)
		equal(state.calls.Shutdown, 1)
		equal(state.registry["vrmod2.nativeOwner"], nil)
		equal(state.nativeActive, false)
	end)
end

test("failed native shutdown retains ownership and prevents another rollback shutdown", function()
	local state = harness()
	local factory = state.load("vrmod2/backend/cl_openvr.lua")
	local first, second = factory(), factory()
	local scope = createScope()
	assert(first.initialize(scope, "manifest.txt"))
	state.failNative = "Shutdown"
	equal(#scope.close(), 1)
	local blocked = createScope()
	rejected(function() return second.initialize(blocked, "manifest.txt") end, "native_session_owned")
	equal(#blocked.close(), 0)
	equal(state.calls.Init, 1)
	equal(state.calls.Shutdown, 1)
	assert(state.registry["vrmod2.nativeOwner"])
end)

test("closed scope cannot acquire native ownership", function()
	local state = harness()
	local backend = state.load("vrmod2/backend/cl_openvr.lua")()
	local scope = createScope()
	scope.close()
	rejected(function() return backend.initialize(scope, "manifest.txt") end, "scope_closed")
	equal(state.calls.Init, nil)
	equal(state.calls.Shutdown, nil)
	equal(state.registry["vrmod2.nativeOwner"], nil)
end)

test("disposal refuses every session transition without consuming lifetime", function()
	local state = harness()
	assert(state.bootstrap())
	local runtime, api = state.registry["vrmod2.runtime"], state.env.vrmod
	local attempts = 0
	state.onState = function()
		attempts = attempts + 1
		rejected(runtime.dispose, "transition_in_progress")
		equal(state.env.vrmod, api)
		equal(state.registry["vrmod2.runtime"], runtime)
		assert(state.commands.vrmod2_start)
		assert(state.hooks["Think:vrmod2.emergency"])
	end
	assert(api.Start())
	assert(api.Stop())
	equal(attempts, 4)
	equal(#api.GetStatus().notificationErrors, 0)
	state.onState = nil
	assert(api.Start())
	assert(runtime.dispose())
	equal(state.calls.Shutdown, 2)
	equal(next(state.hooks), nil)
	equal(next(state.commands), nil)
end)

test("bootstrap replacement in running notification leaves current runtime usable", function()
	local state = harness()
	assert(state.bootstrap())
	local runtime, api = state.registry["vrmod2.runtime"], state.env.vrmod
	state.onState = function(status)
		if status.state == "running" then equal(state.bootstrap(), false) end
	end
	assert(api.Start())
	equal(api.GetStatus().state, "running")
	equal(#api.GetStatus().notificationErrors, 0)
	equal(state.registry["vrmod2.runtime"], runtime)
	assert(state.commands.vrmod2_start)
	state.onState = nil
	assert(runtime.dispose())
	equal(state.calls.Shutdown, 1)
end)

test("busy renderer rejects restart and disposal before lifetime changes", function()
	local state = harness()
	assert(state.bootstrap())
	local runtime, api = state.registry["vrmod2.runtime"], state.env.vrmod
	assert(api.Start())
	state.renderBusy = true
	assert(api.Stop())
	rejected(api.Start, "render_in_progress")
	rejected(runtime.dispose, "render_in_progress")
	equal(state.env.vrmod, api)
	assert(state.commands.vrmod2_start)
	state.renderBusy = false
	assert(api.Start())
	assert(runtime.dispose())
	equal(state.calls.Init, 2)
	equal(state.calls.Shutdown, 2)
end)

for _, phase in ipairs({ "config", "Think", "commands", "ShutDown", "print" }) do
	test("bootstrap rolls back replacement failure during " .. phase, function()
		local state = harness()
		assert(state.bootstrap())
		local oldApi = state.env.vrmod
		assert(oldApi.Start())
		state.commandAdds = 0
		state.failConfig = phase == "config"
		state.failHook = phase
		state.failCommandAt = phase == "commands" and 2 or nil
		state.failPrint = phase == "print"
		local ok, err = state.bootstrap()
		equal(ok, false)
		equal(err.code, "bootstrap_failed")
		equal(#err.cleanupErrors, 0)
		equal(state.env.vrmod, nil)
		equal(state.registry["vrmod2.runtime"], nil)
		equal(state.registry["vrmod2.nativeOwner"], nil)
		equal(next(state.hooks), nil)
		equal(next(state.commands), nil)
		equal(state.calls.Shutdown, 1)
		rejected(oldApi.Start, "runtime_disposed")
		rejected(state.apis[#state.apis].Start, "runtime_disposed")
		state.failConfig, state.failHook, state.failCommandAt, state.failPrint = nil, nil, nil, nil
		assert(state.bootstrap())
		assert(state.env.vrmod.Start())
		assert(state.registry["vrmod2.runtime"].dispose())
	end)
end

test("definition failure occurs before previous runtime disposal", function()
	local state = harness()
	assert(state.bootstrap())
	local runtime, api = state.registry["vrmod2.runtime"], state.env.vrmod
	assert(api.Start())
	state.failInclude = "vrmod2/sh_api.lua"
	equal(pcall(state.bootstrap), false)
	equal(state.env.vrmod, api)
	equal(state.registry["vrmod2.runtime"], runtime)
	equal(api.IsActive(), true)
	equal(state.calls.Shutdown, nil)
	assert(runtime.dispose())
end)

print("Passed " .. tests .. " runtime tests")
