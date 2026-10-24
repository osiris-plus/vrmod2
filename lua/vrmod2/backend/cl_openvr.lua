-- Legacy OpenVR contract: Catse module 20/21 and inspected source version 23.
-- No native functions are exported into _G or called during file inclusion.
return function()
	local backend = {}
	local registry = debug.getregistry()
	local native, active, borrowedPoses
	local lastError
	local nativeVersion
	local required = {
		"GetVersion", "IsHMDPresent", "Init", "Shutdown", "GetDisplayInfo",
		"SetActionManifest", "SetActiveActionSets", "UpdatePosesAndActions",
		"GetPoses", "GetActions", "ShareTextureBegin", "ShareTextureFinish",
		"SetSubmitTextureBounds", "SubmitSharedTexture"
	}

	local function invoke(name, ...)
		local ok, value, extra = pcall(native[name], ...)

		if not ok or value == false then
			lastError = { code = "native_call_failed", message = tostring(value), operation = name }
			return false, lastError
		end

		return true, value, extra
	end

	function backend.probe()
		if not native then
			native = rawget(registry, "vrmod2.native")

			if not native then
				if g_VR and g_VR.active then
					return false, { code = "other_vr_active", message = "Stop the other VR addon before starting VRMod2" }
				end

				local previous = vrmod
				vrmod = {}
				local ok, message = pcall(require, "vrmod")
				local exports = vrmod
				vrmod = previous

				if not ok then return false, { code = "native_unavailable", message = tostring(message) } end
				if type(exports) ~= "table" then return false, { code = "native_exports_missing", message = "Module did not export a table" } end

				native = exports
				rawset(registry, "vrmod2.native", native)
			end
		end

		for _, name in ipairs(required) do
			if type(native[name]) ~= "function" then
				return false, { code = "native_export_missing", message = name }
			end
		end

		local ok, version = invoke("GetVersion")
		if not ok then return false, version end
		if version ~= 20 and version ~= 21 and version ~= 23 then
			return false, { code = "native_contract_unknown", message = "Unsupported native version: " .. tostring(version) }
		end
		nativeVersion = version

		return true, {
			version = version,
			backend = "openvr-legacy",
			poseValidity = "cleared-borrowed-table",
			maxActions = 64,
			gameplay = false,
			boundedNativeWait = false
		}
	end

	function backend.initialize(scope, manifest)
		if rawget(registry, "vrmod2.nativeOwner") then
			return false, { code = "native_session_owned", message = "A native VR session already owns the module; stop it or restart Garry's Mod after failed cleanup" }
		end

		local ok, details = backend.probe()
		if not ok then return false, details end
		if g_VR and g_VR.active then return false, { code = "other_vr_active", message = "Another VR session is active" } end

		local present, hmd = invoke("IsHMDPresent")
		if not present then return false, hmd end
		if not hmd then return false, { code = "hmd_missing", message = "SteamVR did not detect a headset" } end

		-- Register rollback before Init: it can throw after acquiring native resources.
		local owner = {}
		local registered, registerError = scope.defer("native", function()
			if rawget(registry, "vrmod2.nativeOwner") ~= owner then return end
			borrowedPoses = nil
			active = false
			local stopped, err = invoke("Shutdown")
			if not stopped then error(err.message) end
			rawset(registry, "vrmod2.nativeOwner", nil)
		end)
		if not registered then return false, registerError end

		rawset(registry, "vrmod2.nativeOwner", owner)
		ok, details = invoke("Init")
		if not ok then return false, details end
		active = true
		ok, details = invoke("SetActionManifest", manifest)
		if not ok then return false, details end
		ok, details = invoke("SetActiveActionSets", "/actions/base", "/actions/main")
		if not ok then return false, details end
		return true
	end

	function backend.getDisplay()
		return invoke("GetDisplayInfo", 1, 10)
	end

	function backend.shareTexture(createTexture)
		local ok, err = invoke("ShareTextureBegin")
		if not ok then return false, err end
		-- The next allocation must be ours; no callbacks/yields between these calls.
		local created, texture = pcall(createTexture)
		if not created then return false, { code = "texture_allocation_failed", message = tostring(texture) } end
		ok, err = invoke("ShareTextureFinish")
		if not ok then return false, err end
		return true, texture
	end

	function backend.setBounds(bounds)
		if type(bounds) ~= "table" or #bounds ~= 8 then
			return false, { code = "texture_bounds_invalid", message = "Expected two UV rectangles" }
		end

		for index = 1, 8 do
			local value = bounds[index]
			if type(value) ~= "number" or value ~= value or value < 0 or value > 1 then
				return false, { code = "texture_bounds_invalid", message = "Submission UVs must be finite and within [0,1]" }
			end
		end

		for index = 1, 5, 4 do
			if bounds[index + 2] <= bounds[index] or bounds[index + 3] == bounds[index + 1] then
				return false, { code = "texture_bounds_invalid", message = "Empty or reversed eye rectangle" }
			end
		end

		return invoke("SetSubmitTextureBounds", unpack(bounds))
	end

	function backend.sample()
		if not active then return false, { code = "native_not_active", message = "Native session is stopped" } end

		local ok, err = invoke("UpdatePosesAndActions")
		if not ok then return false, err end

		-- Native keeps the outer table alive and only fills valid devices. Clearing it
		-- prevents a lost device from surviving forever as a stale table entry.
		if borrowedPoses then
			for name in pairs(borrowedPoses) do borrowedPoses[name] = nil end
		end

		local posesOk, poses = invoke("GetPoses")
		if not posesOk then return false, poses end
		borrowedPoses = type(poses) == "table" and poses or nil
		local actionsOk, actions = invoke("GetActions")
		if not actionsOk then return false, actions end
		if type(poses) ~= "table" or type(actions) ~= "table" then
			return false, { code = "native_sample_invalid", message = "Expected pose and action tables" }
		end

		return true, poses, actions
	end

	function backend.submit()
		return invoke("SubmitSharedTexture")
	end

	function backend.status()
		return {
			loaded = native ~= nil,
			active = active == true,
			version = nativeVersion,
			boundedNativeWait = false,
			lastError = lastError and { code = lastError.code, message = lastError.message, operation = lastError.operation }
		}
	end

	return backend
end
