local function normalizeError(value, code, message, step)
	local err = {code = code, message = message, step = step}

	if type(value) == "table" then
		if type(rawget(value, "code")) == "string" then err.code = rawget(value, "code") end
		if type(rawget(value, "message")) == "string" then err.message = rawget(value, "message") end
	elseif value ~= nil then
		local ok, text = pcall(tostring, value)
		if ok then err.message = text end
	end

	return err
end

local function copyError(err)
	if not err then return nil end
	return {code = err.code, message = err.message, step = err.step, label = err.label}
end

local function copyErrors(errors)
	local snapshot = {}
	for errorId, err in ipairs(errors) do snapshot[errorId] = copyError(err) end
	return snapshot
end

return function(createScope, steps, onChange)
	assert(type(createScope) == "function", "createScope must be a function")
	assert(type(steps) == "table", "steps must be a dense array")
	assert(onChange == nil or type(onChange) == "function", "onChange must be a function")

	local orderedSteps = {}

	for stepId, step in ipairs(steps) do
		assert(type(step.name) == "string" and type(step.start) == "function", "Invalid session step")
		orderedSteps[stepId] = {name = step.name, start = step.start}
	end

	local session = {}
	local state = "stopped"
	local generation = 0
	local scope
	local lastError
	local cleanupErrors = {}
	local notificationErrors = {}
	local reason
	local transitioning = false

	function session.getStatus()
		return {
			state = state,
			generation = generation,
			lastError = copyError(lastError),
			cleanupErrors = copyErrors(cleanupErrors),
			notificationErrors = copyErrors(notificationErrors),
			reason = reason,
		}
	end

	local function notify()
		if not onChange then return end
		local ok, err = pcall(onChange, session.getStatus())
		if ok then return end
		if #notificationErrors == 16 then table.remove(notificationErrors, 1) end
		table.insert(notificationErrors, normalizeError(err, "notification_failed", "State notification failed"))
	end

	local function stop(reasonValue)
		-- Leaving starting/running invalidates callbacks before notification or cleanup.
		state = "stopping"
		reason = type(reasonValue) == "string" and reasonValue or nil
		notify()

		if scope then
			local ok, errors = pcall(scope.close)
			scope = nil

			if ok then
				cleanupErrors = errors
			else
				cleanupErrors = {normalizeError(errors, "cleanup_failed", "Scope cleanup failed")}
			end
		end

		state = "stopped"
		notify()
		transitioning = false
		if #cleanupErrors > 0 then return false, copyError(cleanupErrors[1]) end
		return true
	end

	function session.isCurrent(value)
		return value == generation and (state == "starting" or state == "running")
	end

	function session.isTransitioning()
		return transitioning
	end

	function session.start()
		if transitioning or state ~= "stopped" then
			return false, {code = "already_running", message = "Session is active or transitioning"}
		end

		transitioning = true
		generation = generation + 1
		lastError = nil
		cleanupErrors = {}
		notificationErrors = {}
		reason = nil
		state = "starting"
		notify()
		local scopeOk, scopeOrError = pcall(createScope)

		if not scopeOk then
			lastError = normalizeError(scopeOrError, "scope_failed", "Failed to create session scope")
			stop("start_failed")
			return false, copyError(lastError)
		end

		scope = scopeOrError

		for _, step in ipairs(orderedSteps) do
			local callOk, ok, err = pcall(step.start, scope, generation)

			if not callOk or ok ~= true then
				local failure = err
				if not callOk then failure = ok end
				lastError = normalizeError(failure, "start_failed", "Session step failed", step.name)
				stop("start_failed")
				return false, copyError(lastError)
			end
		end

		state = "running"
		notify()
		transitioning = false
		return true
	end

	function session.stop(reasonValue)
		if transitioning then
			return false, {code = "transition_in_progress", message = "Session is transitioning"}
		end

		if state == "stopped" then return true end
		transitioning = true
		return stop(reasonValue)
	end

	function session.fail(err)
		if transitioning then
			return false, {code = "transition_in_progress", message = "Session is transitioning"}
		end

		lastError = normalizeError(err, "session_failed", "Session failed")
		if state == "stopped" then return true end
		transitioning = true
		return stop("fault")
	end

	return session
end
