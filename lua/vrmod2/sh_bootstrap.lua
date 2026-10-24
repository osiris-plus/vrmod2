local function initialize(definitions, lifetime, runtime, operations, registry)
	local version = definitions.version
	local session, renderer

	function runtime.dispose()
		if session and session.isTransitioning() then
			return false, { code = "transition_in_progress", message = "Session is transitioning; runtime was not disposed" }
		end

		if renderer and renderer.isBusy() then
			return false, { code = "render_in_progress", message = "A VR frame is active; runtime was not disposed" }
		end

		operations.disposed = true
		local errors = lifetime.close()
		if vrmod == runtime.api then vrmod = nil end
		if rawget(registry, "vrmod2.runtime") == runtime then rawset(registry, "vrmod2.runtime", nil) end
		if #errors > 0 then return false, errors[1] end
		return true
	end

	local config = definitions.config()

	if CLIENT then
		local backend = definitions.backend()
		local origin = definitions.origin()
		local tracking = definitions.tracking(origin)
		local exitRequested = false
		local actions = definitions.actions(function(name, value)
			-- Presentation-only stage: never issue +attack/+use or network gameplay.
			if name == "boolean_exit" and value then exitRequested = true end
			hook.Run("VRMod2_Action", name, value)
		end)
		local manifestPath
		local sessionScale
		local function updateFrame()
			local pl = LocalPlayer()
			if not IsValid(pl) then return false, { code = "player_unavailable", message = "Local player disappeared" } end
			local ok, poses, inputs = backend.sample()
			if not ok then return false, poses end
			if inputs.boolean_exit == true then exitRequested = true end
			origin.follow(pl)
			tracking.update(poses, sessionScale)
			local sources = {}

			for name, value in pairs(inputs) do
				if type(value) == "boolean" then sources[name] = { action = name, value = value } end
			end

			return actions.update(sources, system.HasFocus() and tracking.peek("hmd") ~= nil)
		end

		renderer = definitions.renderer(backend, definitions.projection, config, tracking, updateFrame,
			function(err) session.fail(err) end, function(generation) return session.isCurrent(generation) end)

		local steps = {
			{ name = "preflight", start = function()
				if not IsValid(LocalPlayer()) then return false, { code = "player_unavailable", message = "Join a game first" } end
				local ok, err = renderer.preflight()
				if not ok then return false, err end
				ok, manifestPath = definitions.bindings()
				return ok, manifestPath
			end },
			{ name = "native", start = function(scope) return backend.initialize(scope, manifestPath) end },
			{ name = "tracking", start = function(scope)
				exitRequested = false
				sessionScale = config.scale:GetFloat()
				if sessionScale ~= sessionScale or sessionScale < 10 or sessionScale > 100 then
					return false, { code = "config_invalid", message = "vrmod2_scale must be finite and between 10 and 100" }
				end
				origin.reset(LocalPlayer())
				scope.defer("tracking", tracking.clear)
				scope.defer("input", function()
					local ok, err = actions.releaseAll()
					if not ok then error(err.message) end
				end)
				return true
			end },
			{ name = "texture", start = renderer.prepare },
			{ name = "frame", start = function(scope, generation)
				-- Stage B is a local preview: desktop input must not fire/use behind it.
				scope.defer("preview input guard", function() hook.Remove("CreateMove", "vrmod2.preview") end)
				hook.Add("CreateMove", "vrmod2.preview", function(cmd)
					if not session.isCurrent(generation) then return end
					cmd:ClearButtons()
					cmd:ClearMovement()
				end)
				return renderer.install(scope, generation)
			end }
		}
		session = definitions.session(definitions.scope, steps, function(status)
			print("[VRMod2] " .. status.state)
			if status.lastError then ErrorNoHalt("[VRMod2] " .. status.lastError.code .. ": " .. status.lastError.message .. "\n") end
			hook.Run("VRMod2_LocalStateChanged", status)
		end)
		operations.start = function()
			if renderer.isBusy() then return false, { code = "render_in_progress", message = "A VR frame is active; wait for it to finish" } end
			return session.start()
		end
		operations.stop = session.stop
		operations.probe = backend.probe
		operations.pose = tracking.get
		operations.recenter = function()
			if not session.isCurrent(session.getStatus().generation) then return false, { code = "session_stopped", message = "Start VR first" } end
			return origin.recenter(LocalPlayer(), tracking.getRawHmd(), sessionScale)
		end
		operations.status = function()
			local status = session.getStatus()
			status.realm, status.stage, status.release = "client", version.stage, version.release
			status.gameplay, status.protocol = false, version.protocol
			status.render = renderer.status()
			status.native = backend.status()
			status.tracking = {
				hmd = tracking.peek("hmd") ~= nil,
				left = tracking.peek("pose_lefthand") ~= nil,
				right = tracking.peek("pose_righthand") ~= nil
			}
			status.input = actions.status()
			return status
		end

		lifetime.defer("stop local session", function()
			local ok, err = session.stop("runtime_disposed")
			if not ok then error(err.message) end
		end)

		local function emergency()
			if session.getStatus().state ~= "running" then return end
			if exitRequested then session.stop("controller_exit") return end
			if input.IsKeyDown(KEY_F8) then session.stop("emergency_key") end
		end
		lifetime.defer("emergency hook", function() hook.Remove("Think", "vrmod2.emergency") end)
		hook.Add("Think", "vrmod2.emergency", emergency)
	else
		operations.status = function()
			return { state = "ready", realm = "server", release = version.release, stage = version.stage, gameplay = false, protocol = version.protocol }
		end
	end

	local api = definitions.api(version, operations)
	runtime.api = api

	local commands = {
		vrmod2_status = function() print(util.TableToJSON(api.GetStatus(), true)) end
	}

	if CLIENT then
		local function command(operation)
			return function()
				local ok, err = operation()
				if not ok then ErrorNoHalt("[VRMod2] " .. err.code .. ": " .. err.message .. "\n") end
			end
		end

		commands.vrmod2_start = command(api.Start)
		commands.vrmod2_stop = command(api.Stop)
		commands.vrmod2_recenter = command(api.Recenter)
		commands.vrmod2_probe = function()
			local ok, details = api.Probe()
			print("[VRMod2] probe " .. tostring(ok) .. " " .. util.TableToJSON(details, true))
		end
	end

	for name, callback in pairs(commands) do
		lifetime.defer("command " .. name, function() concommand.Remove(name) end)
		concommand.Add(name, callback)
	end

	lifetime.defer("shutdown hook", function() hook.Remove("ShutDown", "vrmod2.shutdown") end)
	hook.Add("ShutDown", "vrmod2.shutdown", function() runtime.dispose() end)

	print("[VRMod2] " .. version.release .. " loaded (" .. (CLIENT and "client" or "server") .. ", local preview only)")
	vrmod = api
	rawset(registry, "vrmod2.runtime", runtime)
	return true
end

return function()
	local registry = debug.getregistry()
	local previous = rawget(registry, "vrmod2.runtime")
	if vrmod ~= nil and (not previous or previous.api ~= vrmod) then
		ErrorNoHalt("[VRMod2] Another addon owns vrmod; VRMod2 was not loaded.\n")
		return false
	end

	local definitions, seenIds, seenPaths = {}, {}, {}
	local manifest = include("vrmod2/sh_manifest.lua")

	for _, entry in ipairs(manifest) do
		assert(not seenIds[entry.id] and not seenPaths[entry.path], "Duplicate VRMod2 manifest entry")
		assert(entry.realm == "shared" or entry.realm == "client" or entry.realm == "server", "Invalid VRMod2 realm")
		seenIds[entry.id], seenPaths[entry.path] = true, true
		local path = "vrmod2/" .. entry.path
		if SERVER and entry.realm ~= "server" then AddCSLuaFile(path) end

		if entry.realm == "shared" or (CLIENT and entry.realm == "client") or (SERVER and entry.realm == "server") then
			definitions[entry.id] = include(path)
			assert(definitions[entry.id] ~= nil, "VRMod2 include returned no definition: " .. path)
		end
	end

	if previous then
		local ok, err = previous.dispose()
		if not ok then
			ErrorNoHalt("[VRMod2] Reload refused: " .. tostring(err.message) .. "\n")
			return false
		end
	end

	local lifetime = definitions.scope()
	local runtime, operations = {}, {}
	local ok, err = pcall(initialize, definitions, lifetime, runtime, operations, registry)

	if not ok then
		operations.disposed = true
		local cleanupErrors = lifetime.close()
		local printable, message = pcall(tostring, err)
		message = printable and message or "Unprintable initialization error"
		ErrorNoHalt("[VRMod2] Bootstrap failed: " .. message .. "\n")
		return false, { code = "bootstrap_failed", message = message, cleanupErrors = cleanupErrors }
	end

	return true
end
