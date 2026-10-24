local createLocomotion = dofile("lua/vrmod2/locomotion/cl_locomotion.lua")
local locomotion = createLocomotion()
local settings = {speed = 200, deadzone = .2, turnRate = 90}
local command = 0

local function near(actual, expected)
	assert(math.abs(actual - expected) < 1e-9, tostring(actual) .. " ~= " .. tostring(expected))
end

local function step(input, options, dt)
	command = command + 1
	return locomotion.step(command, input, options or settings, dt or .05)
end

for _, axis in ipairs({{0, 1}, {0, -1}, {1, 0}, {-1, 0}}) do
	local output = step({walkX = axis[1], walkY = axis[2]})
	near(output.forwardMove, axis[2] * 200)
	near(output.sideMove, axis[1] * 200)
end

local diagonal = step({walkX = 1, walkY = 1})
near(diagonal.forwardMove, 200 / math.sqrt(2))
near(diagonal.sideMove, 200 / math.sqrt(2))
near(math.sqrt(diagonal.forwardMove ^ 2 + diagonal.sideMove ^ 2), 200)
near(step({walkY = .2}).forwardMove, 0)
near(step({walkX = .1, walkY = .1}).sideMove, 0)
near(step({walkY = .6}).forwardMove, 100)
local analog = step({walkX = .3, walkY = .4})
near(analog.sideMove, 45)
near(analog.forwardMove, 60)
near(step({walkY = .200001}).forwardMove, .00025)

near(step({turnX = 1}).yawDelta, -4.5)
near(step({turnX = -1}).yawDelta, 4.5)
near(step({turnX = .6}).yawDelta, -2.25)
near(step({turnX = .2}).yawDelta, 0)
near(step({turnX = 1}, nil, .025).yawDelta, -2.25)
near(step({turnX = 1}, nil, 2).yawDelta, -9)
near(step({turnX = 1}, nil, -1).yawDelta, 0)

local held = {walkY = 1, turnX = 1, jump = true}
local first = step(held)
local duplicate = locomotion.step(command, held, settings, .05)
near(duplicate.yawDelta, 0)
near(duplicate.forwardMove, 200)
assert(duplicate.jump and first ~= duplicate)
duplicate.forwardMove = -999
near(first.forwardMove, 200)
local zero = locomotion.step(0, held, settings, .05)
near(zero.yawDelta, 0)
near(zero.forwardMove, 200)
assert(zero.jump)
near(locomotion.step(command, held, settings, .05).yawDelta, 0)
locomotion.reset()
near(locomotion.step(command, held, settings, .05).yawDelta, -4.5)
near(createLocomotion().step(command, held, settings, .05).yawDelta, -4.5)

local empty = step({})
near(empty.forwardMove, 0)
near(empty.sideMove, 0)
near(empty.yawDelta, 0)
assert(not empty.jump, "empty/stale input must release held jump")

local malformed = {false, "1", {}, 0 / 0, math.huge, -math.huge}
for _, value in ipairs(malformed) do
	local output = step({walkX = value, walkY = value, turnX = value, jump = value})
	near(output.forwardMove, 0)
	near(output.sideMove, 0)
	near(output.yawDelta, 0)
	assert(not output.jump)
	near(step(held, {speed = value, deadzone = value, turnRate = value}).forwardMove, 0)
	near(step(held, {speed = value, deadzone = value, turnRate = value}).yawDelta, 0)
	near(locomotion.step(command + 1000, held, settings, value).yawDelta, 0)
	near(locomotion.step(value, held, settings, .05).yawDelta, 0)
	assert(not step(value).jump)
end

near(step({walkY = 5}, {speed = 5000}).forwardMove, 1000)
near(step({walkY = -5}, {speed = -10}).forwardMove, 0)
near(step({turnX = 5}, {turnRate = 999}, .1).yawDelta, -36)
near(step({turnX = -5}, {turnRate = -1}).yawDelta, 0)
near(step({walkY = .95}, {speed = 200, deadzone = 1}).forwardMove, 0)
near(step({walkY = .5}, {speed = 200, deadzone = -1}).forwardMove, 100)
local missing = locomotion.step()
assert(missing.forwardMove == 0 and missing.sideMove == 0 and missing.yawDelta == 0 and not missing.jump)
near(step(held, {}).forwardMove, 0)
near(step(held, {}).yawDelta, 0)
assert(held.walkY == 1 and settings.speed == 200, "inputs and settings must remain unchanged")

print("locomotion_test: passed")
