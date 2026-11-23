local wire = {
	control = "vrmod2_presence", upload = "vrmod2_pose", snapshot = "vrmod2_snapshot",
	names = { "hmd", "pose_lefthand", "pose_righthand" },
	frameBits = 291, maxActors = 16, timeout = .55, interval = .1, lease = 8
}
-- Fixed-size mask plus three records keeps length validation ahead of decoding.
wire.actorBits = 16 + 32 + 32 + wire.frameBits

function wire.newer(value, previous, modulus)
	if previous == nil then return true end
	local delta = (value - previous) % modulus
	return delta > 0 and delta < modulus / 2
end

function wire.receive(scope, name, callback)
	scope.defer("network " .. name, function()
		if net.Receivers[name] == callback then net.Receivers[name] = nil end
	end)
	net.Receive(name, callback)
end

local function pack(value, scale)
	return math.floor(value * scale + .5)
end

function wire.capture(getPose, base)
	local frame = {}
	for index, name in ipairs(wire.names) do
		local pose = getPose(name)
		if pose then
			local pos = pose.pos - base
			local limit = index == 1 and 128 or 192
			if pos:LengthSqr() <= limit ^ 2 then
				frame[index] = { pos = pos, ang = pose.ang }
			end
		end
	end
	return frame[1] and frame or {}
end

function wire.writeFrame(frame)
	local mask = 0
	for index = 1, 3 do if frame[index] then mask = mask + 2 ^ (index - 1) end end
	net.WriteUInt(mask, 3)
	for index = 1, 3 do
		local pose = frame[index]
		local pos, ang
		if pose then pos, ang = pose.pos, pose.ang end
		net.WriteInt(pos and pack(pos.x, 8) or 0, 16)
		net.WriteInt(pos and pack(pos.y, 8) or 0, 16)
		net.WriteInt(pos and pack(pos.z, 8) or 0, 16)
		net.WriteInt(ang and pack((ang.p + 180) % 360 - 180, 100) or 0, 16)
		net.WriteInt(ang and pack((ang.y + 180) % 360 - 180, 100) or 0, 16)
		net.WriteInt(ang and pack((ang.r + 180) % 360 - 180, 100) or 0, 16)
	end
end

function wire.readFrame()
	local mask = net.ReadUInt(3)
	local frame, valid = {}, mask == 0 or mask % 2 == 1
	for index = 1, 3 do
		local x, y, z = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
		local p, yaw, roll = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
		if math.floor(mask / 2 ^ (index - 1)) % 2 == 1 then
			local limit = (index == 1 and 129 or 193) * 8
			if x * x + y * y + z * z > limit ^ 2 or math.abs(p) > 18000 or math.abs(yaw) > 18000 or math.abs(roll) > 18000 then
				valid = false
			else
				frame[index] = { pos = Vector(x / 8, y / 8, z / 8), ang = Angle(p / 100, yaw / 100, roll / 100) }
			end
		elseif x ~= 0 or y ~= 0 or z ~= 0 or p ~= 0 or yaw ~= 0 or roll ~= 0 then
			valid = false
		end
	end
	return valid and frame or nil
end

return wire
