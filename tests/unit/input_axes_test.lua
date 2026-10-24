local createActions = dofile("lua/vrmod2/input/cl_actions.lua")
local actions = createActions(function() end)
local nativeAxis = { x = .4, y = -.6 }
assert(actions.update({}, true, { walk = nativeAxis }))
nativeAxis.x = 1
local x, y = actions.getAxis("walk")
assert(x == .4 and y == -.6, "axis snapshot must not retain the native borrowed table")
assert(actions.status().axisCount == 1)
assert(actions.update({}, true, { walk = { x = 2, y = -2 } }))
x, y = actions.getAxis("walk")
assert(x == 1 and y == -1)
assert(actions.update({}, true, { walk = { x = 0 / 0, y = 1 }, turn = { x = math.huge, y = 0 } }))
assert(actions.getAxis("walk") == 0 and actions.getAxis("turn") == 0)
assert(actions.status().axisCount == 0)
assert(actions.update({}, true, { walk = { x = 1, y = 0 } }))
assert(actions.update({}, true))
assert(actions.getAxis("walk") == 0, "missing axes must not stay held")
assert(actions.update({}, true, { walk = { x = 1, y = 0 } }))
assert(actions.update({}, false, { walk = { x = 1, y = 0 } }))
assert(actions.getAxis("walk") == 0 and not actions.status().enabled)

local reentrant
reentrant = createActions(function(_, value)
	if value then reentrant.releaseAll() end
end)
assert(reentrant.update({ jump = { action = "jump", value = true } }, true, { walk = { x = 1, y = 0 } }))
assert(reentrant.getAxis("walk") == 0 and not reentrant.getState("jump"))

local failing = createActions(function() error("consumer failure") end)
assert(not failing.update({ jump = { action = "jump", value = true } }, true, { walk = { x = 1, y = 0 } }))
assert(failing.getAxis("walk") == 0 and not failing.status().enabled)
print("input_axes_test: passed")
