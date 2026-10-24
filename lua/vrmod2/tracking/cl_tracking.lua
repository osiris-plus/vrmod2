return function(origin)
	local poses, rawSamples = {}, {}
	local sampledAt, sequence = 0, 0
	local tracking = {}

	local function finite(value)
		return type(value) == "number" and value == value and value > -math.huge and value < math.huge
	end

	local function valid(pose)
		return type(pose) == "table" and isvector(pose.pos) and isangle(pose.ang)
			and finite(pose.pos.x) and finite(pose.pos.y) and finite(pose.pos.z)
			and finite(pose.ang.p) and finite(pose.ang.y) and finite(pose.ang.r)
	end

	function tracking.clear()
		poses, rawSamples = {}, {}
		sampledAt = 0
	end

	function tracking.rebase(scale)
		poses = {}

		for _, name in ipairs({ "hmd", "pose_lefthand", "pose_righthand" }) do
			local raw = rawSamples[name]

			if raw then
				local pos, ang = origin.transform(raw.pos, raw.ang, scale)
				poses[name] = { pos = pos, ang = ang, sequence = sequence, sampledAt = sampledAt, space = "world", valid = true }
			end
		end
	end

	function tracking.update(rawPoses, scale)
		sequence = sequence + 1
		sampledAt = SysTime()
		rawSamples = {}

		for _, name in ipairs({ "hmd", "pose_lefthand", "pose_righthand" }) do
			local raw = rawPoses[name]
			if valid(raw) then rawSamples[name] = { pos = Vector(raw.pos), ang = Angle(raw.ang) } end
		end

		tracking.rebase(scale)
	end

	-- Internal borrowed frame access; facade returns independent copies.
	function tracking.peek(name)
		if SysTime() - sampledAt > .25 then return nil end
		return poses[name]
	end

	function tracking.get(name)
		local pose = tracking.peek(name)
		if not pose then return nil end
		return { pos = Vector(pose.pos), ang = Angle(pose.ang), sequence = pose.sequence, sampledAt = pose.sampledAt, space = pose.space, valid = true }
	end

	function tracking.getRawHmd()
		if not tracking.peek("hmd") then return nil end
		return rawSamples.hmd
	end

	return tracking
end
