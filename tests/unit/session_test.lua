local createScope = dofile("lua/vrmod2/core/sh_scope.lua")
local createSession = dofile("lua/vrmod2/core/cl_session.lua")
local tests = 0

local function test(name, callback)
	local ok, err = pcall(callback)
	if not ok then error(name .. ": " .. tostring(err), 0) end
	tests = tests + 1
	print("PASS " .. name)
end

local function equal(actual, expected)
	assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

test("scope closes LIFO, continues errors, and is idempotent", function()
	local scope = createScope()
	local order = {}
	scope.defer("first", function() table.insert(order, "first") end)
	scope.defer("bad", function() error("cleanup exploded") end)
	scope.defer("last", function()
		table.insert(order, "last")
		equal(#scope.close(), 0)
		local ok, err = scope.defer("late", function() error("must not run") end)
		equal(ok, false)
		equal(err.code, "scope_closed")
	end)
	local errors = scope.close()
	equal(table.concat(order, ","), "last,first")
	equal(#errors, 1)
	equal(errors[1].code, "cleanup_failed")
	equal(errors[1].label, "bad")
	assert(errors[1].message:find("cleanup exploded", 1, true))
	errors[1].message = "mutated"
	assert(scope.close()[1].message ~= "mutated")
	equal(#order, 2)
end)

test("scope rejects invalid cleanup", function()
	local scope = createScope()
	local ok, err = scope.defer("bad", nil)
	equal(ok, false)
	equal(err.code, "invalid_cleanup")
	equal(#scope.close(), 0)
end)

test("start order, status notifications, duplicate calls, and restart", function()
	local order = {}
	local states = {}
	local steps = {}

	for stepId = 1, 3 do
		steps[stepId] = {name = "step" .. stepId, start = function(scope, generation)
			equal(generation, 1)
			table.insert(order, "start" .. stepId)
			scope.defer("step" .. stepId, function() table.insert(order, "stop" .. stepId) end)
			return true
		end}
	end

	local session = createSession(createScope, steps, function(status)
		table.insert(states, status.state)
	end)
	equal(session.getStatus().state, "stopped")
	equal(session.stop(), true)
	equal(session.start(), true)
	local ok, err = session.start()
	equal(ok, false)
	equal(err.code, "already_running")
	equal(session.stop("requested"), true)
	equal(session.stop("duplicate"), true)
	equal(session.getStatus().reason, "requested")
	equal(table.concat(order, ","), "start1,start2,start3,stop3,stop2,stop1")
	equal(table.concat(states, ","), "starting,running,stopping,stopped")
end)

for failedStep = 1, 3 do
	for _, throws in ipairs({false, true}) do
		test("rollback step " .. failedStep .. (throws and " exception" or " failure"), function()
			local order = {}
			local steps = {}

			for stepId = 1, 3 do
				steps[stepId] = {name = "step" .. stepId, start = function(scope)
					table.insert(order, "start" .. stepId)
					scope.defer("partial" .. stepId, function() table.insert(order, "stop" .. stepId) end)

					if stepId == failedStep then
						if throws then error("step exploded") end
						return false, {code = "unavailable", message = "step unavailable"}
					end

					return true
				end}
			end

			local session = createSession(createScope, steps)
			local ok, err = session.start()
			equal(ok, false)
			equal(err.code, throws and "start_failed" or "unavailable")
			equal(err.step, "step" .. failedStep)
			equal(session.getStatus().state, "stopped")
			equal(session.getStatus().lastError.code, err.code)
			equal(#order, failedStep * 2)

			for stepId = 1, failedStep do
				equal(order[stepId], "start" .. stepId)
				equal(order[failedStep + stepId], "stop" .. (failedStep - stepId + 1))
			end

			equal(session.stop(), true)
			equal(session.getStatus().lastError.code, err.code)
		end)
	end
end

test("generations invalidate before cleanup and restart", function()
	local session
	local generations = {}
	session = createSession(createScope, {{name = "async", start = function(scope, generation)
		table.insert(generations, generation)
		equal(session.isCurrent(generation), true)
		scope.defer("async", function() equal(session.isCurrent(generation), false) end)
		return true
	end}}, function(status)
		if status.state == "stopping" then equal(session.isCurrent(status.generation), false) end
	end)
	equal(session.isCurrent(0), false)
	assert(session.start())
	assert(session.stop())
	equal(session.isCurrent(generations[1]), false)
	assert(session.start())
	assert(generations[2] > generations[1])
	equal(session.isCurrent(generations[1]), false)
	equal(session.isCurrent(generations[2]), true)
	assert(session.stop())
end)

test("cleanup errors do not replace primary error and snapshots are independent", function()
	local failure = true
	local session = createSession(createScope, {{name = "partial", start = function(scope)
		scope.defer("broken", function() error("cleanup error") end)
		if failure then return false, {code = "primary", message = "primary error"} end
		return true
	end}})
	local ok, err = session.start()
	equal(ok, false)
	equal(err.code, "primary")
	err.code = "mutated"
	local status = session.getStatus()
	equal(status.lastError.code, "primary")
	equal(status.cleanupErrors[1].label, "broken")
	status.lastError.code = "mutated"
	status.cleanupErrors[1].code = "mutated"
	equal(session.getStatus().lastError.code, "primary")
	equal(session.getStatus().cleanupErrors[1].code, "cleanup_failed")
	failure = false
	assert(session.start())
	equal(session.getStatus().lastError, nil)
	equal(#session.getStatus().cleanupErrors, 0)
	ok, err = session.stop()
	equal(ok, false)
	equal(err.code, "cleanup_failed")
	equal(session.getStatus().state, "stopped")
	equal(session.stop(), true)
end)

test("fail normalizes errors and stops active session", function()
	local cleaned = 0
	local session = createSession(createScope, {{name = "resource", start = function(scope)
		scope.defer("resource", function() cleaned = cleaned + 1 end)
		return true
	end}})
	assert(session.start())
	assert(session.fail("device lost"))
	equal(cleaned, 1)
	equal(session.getStatus().lastError.code, "session_failed")
	equal(session.getStatus().lastError.message, "device lost")
	equal(session.getStatus().reason, "fault")
	assert(session.stop())
	equal(session.getStatus().lastError.message, "device lost")
	assert(session.start())
	equal(session.getStatus().lastError, nil)
	assert(session.stop())
end)

test("reentrant transitions rejected in steps notifications and cleanup", function()
	local session
	local attempts = 0

	local function attemptTransitions()
		local ok, err = session.start()
		equal(ok, false)
		equal(err.code, "already_running")
		ok, err = session.stop()
		equal(ok, false)
		equal(err.code, "transition_in_progress")
		ok, err = session.fail("reentrant fault")
		equal(ok, false)
		equal(err.code, "transition_in_progress")
		attempts = attempts + 1
	end

	session = createSession(createScope, {{name = "reentrant", start = function(scope)
		attemptTransitions()
		scope.defer("reentrant", attemptTransitions)
		return true
	end}}, attemptTransitions)
	assert(session.start())
	assert(session.stop())
	equal(attempts, 6)
	equal(#session.getStatus().notificationErrors, 0)
	equal(session.getStatus().lastError, nil)
end)

test("notification exceptions are bounded and cannot interrupt rollback", function()
	local cleaned = 0
	local session = createSession(createScope, {{name = "resource", start = function(scope)
		scope.defer("resource", function() cleaned = cleaned + 1 end)
		return true
	end}}, function() error("observer error") end)
	assert(session.start())
	assert(session.stop())
	equal(cleaned, 1)
	equal(#session.getStatus().notificationErrors, 4)
	equal(session.getStatus().notificationErrors[1].code, "notification_failed")
	local status = session.getStatus()
	status.notificationErrors[1].message = "mutated"
	assert(session.getStatus().notificationErrors[1].message ~= "mutated")
	assert(session.start())
	equal(#session.getStatus().notificationErrors, 2)
	assert(session.fail({code = "fault", message = "backend fault"}))
	equal(cleaned, 2)
	equal(session.getStatus().lastError.code, "fault")
end)

test("scope creation exceptions roll back and allow retry", function()
	local failed = true
	local session = createSession(function()
		if failed then error("scope creation error") end
		return createScope()
	end, {})
	local ok, err = session.start()
	equal(ok, false)
	equal(err.code, "scope_failed")
	equal(session.getStatus().state, "stopped")
	failed = false
	assert(session.start())
	assert(session.stop())
end)

test("missing and string step errors are normalized", function()
	for _, failure in ipairs({{nil, "Session step failed"}, {"not available", "not available"}}) do
		local session = createSession(createScope, {{name = "failure", start = function()
			return false, failure[1]
		end}})
		local ok, err = session.start()
		equal(ok, false)
		equal(err.code, "start_failed")
		equal(err.message, failure[2])
		equal(err.step, "failure")
	end
end)

test("observer and cleanup exceptions cannot interrupt failed startup", function()
	local cleaned = false
	local session = createSession(createScope, {{name = "partial", start = function(scope)
		scope.defer("resource", function() cleaned = true end)
		scope.defer("bad", function() error("cleanup failed") end)
		return false, {code = "unavailable", message = "backend unavailable"}
	end}}, function() error("observer failed") end)
	local ok, err = session.start()
	equal(ok, false)
	equal(err.code, "unavailable")
	equal(cleaned, true)
	local status = session.getStatus()
	equal(status.state, "stopped")
	equal(#status.cleanupErrors, 1)
	equal(#status.notificationErrors, 3)
	equal(status.lastError.code, "unavailable")
end)

test("unprintable thrown errors still permit cleanup", function()
	local unprintable = setmetatable({}, {__tostring = function() error("bad tostring") end})
	local scope = createScope()
	local cleaned = false
	scope.defer("last", function() cleaned = true end)
	scope.defer("broken", function() error(unprintable) end)
	equal(#scope.close(), 1)
	equal(cleaned, true)
	local session = createSession(createScope, {{name = "throws", start = function()
		error(unprintable)
	end}})
	local ok, err = session.start()
	equal(ok, false)
	equal(type(err.message), "string")
	equal(session.getStatus().state, "stopped")
end)

print("Passed " .. tests .. " session/scope tests")
