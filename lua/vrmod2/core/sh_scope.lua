local function errorMessage(value)
	local ok, message = pcall(tostring, value)
	return ok and message or "Unprintable cleanup error"
end

return function()
	local scope = {}
	local cleanups = {}
	local closed = false
	local errors = {}

	function scope.defer(label, cleanupFn)
		if closed then return false, {code = "scope_closed", message = "Scope is closed"} end

		if type(label) ~= "string" or type(cleanupFn) ~= "function" then
			return false, {code = "invalid_cleanup", message = "Cleanup requires a string label and function"}
		end

		table.insert(cleanups, {label = label, cleanup = cleanupFn})
		return true
	end

	function scope.close()
		if not closed then
			closed = true

			for cleanupId = #cleanups, 1, -1 do
				local entry = cleanups[cleanupId]
				cleanups[cleanupId] = nil
				local ok, err = pcall(entry.cleanup)

				if not ok then
					table.insert(errors, {
						code = "cleanup_failed",
						message = errorMessage(err),
						label = entry.label,
					})
				end
			end
		end

		local snapshot = {}

		for errorId, err in ipairs(errors) do
			snapshot[errorId] = {code = err.code, message = err.message, label = err.label}
		end

		return snapshot
	end

	return scope
end
