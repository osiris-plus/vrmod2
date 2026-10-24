local function clampFinite(value, minimum, maximum)
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return 0 end
	return math.max(minimum, math.min(maximum, value))
end

return function()
	local lastCommand
	local locomotion = {}

	function locomotion.step(commandNumber, input, settings, dt)
		if type(input) ~= "table" then input = {} end
		if type(settings) ~= "table" then settings = {} end

		local walkX = clampFinite(input.walkX, -1, 1)
		local walkY = clampFinite(input.walkY, -1, 1)
		local turnX = clampFinite(input.turnX, -1, 1)
		local speed = clampFinite(settings.speed, 0, 1000)
		local deadzone = clampFinite(settings.deadzone, 0, .95)
		local turnRate = clampFinite(settings.turnRate, 0, 360)
		local elapsed = clampFinite(dt, 0, .1)
		local length = math.sqrt(walkX * walkX + walkY * walkY)
		local moveScale = 0

		if length > deadzone then
			moveScale = (math.min(length, 1) - deadzone) / (1 - deadzone) * speed / length
		end

		local yawDelta = 0
		local validCommand = type(commandNumber) == "number" and commandNumber == commandNumber
			and commandNumber ~= math.huge and commandNumber ~= -math.huge and commandNumber ~= 0

		if validCommand and commandNumber ~= lastCommand then
			lastCommand = commandNumber
			local turnLength = math.abs(turnX)

			if turnLength > deadzone then
				local direction = turnX > 0 and 1 or -1
				yawDelta = -direction * (turnLength - deadzone) / (1 - deadzone) * turnRate * elapsed
			end
		end

		return {
			forwardMove = walkY * moveScale,
			sideMove = walkX * moveScale,
			yawDelta = yawDelta,
			jump = input.jump == true
		}
	end

	function locomotion.reset()
		lastCommand = nil
	end

	return locomotion
end
