-- Sources are complete per-frame snapshots. Context/focus loss passes enabled=false.
return function(onAction)
	assert(type(onAction) == "function", "onAction must be a function")
	local states = {}
	local axes = {}
	local enabled = false
	local lastError
	local actions = {}

	local function dispatch(name, value)
		local ok, message = pcall(onAction, name, value)
		if ok then return true end

		lastError = {code = "action_callback_failed", message = tostring(message)}
		return false, lastError
	end

	function actions.releaseAll()
		local previous = states
		states = {}
		axes = {}
		enabled = false
		local firstError

		-- Clear before callbacks, and continue releasing even if a consumer fails.
		for name in pairs(previous) do
			local ok, err = dispatch(name, false)
			if not ok and not firstError then firstError = err end
		end

		if firstError then return false, firstError end
		return true
	end

	function actions.update(sources, inputEnabled, axisSources)
		if not inputEnabled then return actions.releaseAll() end
		assert(type(sources) == "table", "sources must be a table")
		local nextStates = {}
		local nextAxes = {}

		for name, axis in pairs(axisSources or {}) do
			if type(name) == "string" and type(axis) == "table"
				and type(axis.x) == "number" and type(axis.y) == "number"
				and axis.x == axis.x and axis.y == axis.y
				and math.abs(axis.x) < math.huge and math.abs(axis.y) < math.huge then
				nextAxes[name] = { x = math.max(-1, math.min(1, axis.x)), y = math.max(-1, math.min(1, axis.y)) }
			end
		end

		for _, source in pairs(sources) do
			assert(type(source) == "table" and type(source.action) == "string"
				and source.action ~= "" and type(source.value) == "boolean", "invalid action source")
			if source.value then nextStates[source.action] = true end
		end

		enabled = true
		axes = nextAxes
		local firstError

		for name in pairs(states) do
			if states[name] and not nextStates[name] then
				states[name] = nil
				local ok, err = dispatch(name, false)
				if not ok and not firstError then firstError = err end
			end
		end

		-- Do not issue new presses after a failed release or reentrant stop.
		if not firstError then
			for name in pairs(nextStates) do
				if not enabled then break end
				if not states[name] then
					states[name] = true
					local ok, err = dispatch(name, true)
					if not ok then firstError = err break end
				end
			end
		end

		if firstError then
			actions.releaseAll()
			lastError = firstError
			return false, firstError
		end

		return true
	end

	function actions.getState(name)
		return states[name] == true
	end

	function actions.getAxis(name)
		local axis = axes[name]
		if not enabled or not axis then return 0, 0 end
		return axis.x, axis.y
	end

	function actions.status()
		local heldCount = 0
		local axisCount = 0
		for _ in pairs(states) do heldCount = heldCount + 1 end
		for _ in pairs(axes) do axisCount = axisCount + 1 end
		return {
			enabled = enabled,
			heldCount = heldCount,
			axisCount = axisCount,
			lastError = lastError and {code = lastError.code, message = lastError.message} or nil
		}
	end

	return actions
end
