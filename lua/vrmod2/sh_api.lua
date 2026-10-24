return function(version, operations)
	local api = {}

	function api.GetVersion()
		return version.release
	end

	function api.GetStatus()
		return operations.status()
	end

	function api.Start()
		if operations.disposed then return false, { code = "runtime_disposed", message = "VRMod2 runtime was disposed" } end
		if not operations.start then return false, { code = "client_only", message = "VR starts only in the client realm" } end
		return operations.start()
	end

	function api.Stop()
		if operations.disposed then return false, { code = "runtime_disposed", message = "VRMod2 runtime was disposed" } end
		if not operations.stop then return false, { code = "client_only", message = "VR stops only in the client realm" } end
		return operations.stop("requested")
	end

	function api.IsActive()
		return api.GetStatus().state == "running"
	end

	-- NxRP SprintLimiter consumes this legacy query. Stage B has no server
	-- membership: a local preview must not grant gameplay eligibility in either realm.
	function api.IsPlayerInVR()
		return false
	end

	function api.Probe()
		if not operations.probe then return false, { code = "client_only", message = "Native backend is client-only" } end
		return operations.probe()
	end

	function api.Recenter()
		if operations.disposed then return false, { code = "runtime_disposed", message = "VRMod2 runtime was disposed" } end
		if not operations.recenter then return false, { code = "client_only", message = "Tracking is client-only" } end
		return operations.recenter()
	end

	function api.GetPose(name)
		if not operations.pose then return nil end
		return operations.pose(name)
	end

	return api
end
