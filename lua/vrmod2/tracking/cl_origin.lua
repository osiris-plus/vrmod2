return function()
	local position, angles, anchor
	local origin = {}

	function origin.reset(pl)
		anchor = Vector(pl:GetPos())
		position = Vector(anchor)
		angles = Angle(0, pl:EyeAngles().y, 0)
	end

	function origin.follow(pl)
		local current = pl:GetPos()
		position = position + current - anchor
		anchor = Vector(current)
	end

	function origin.transform(pos, ang, scale)
		return LocalToWorld(pos * scale, ang, position, angles)
	end

	function origin.turn(delta, pivot)
		if not position or type(delta) ~= "number" or delta ~= delta or math.abs(delta) == math.huge then return false end
		if delta == 0 then return true end

		-- Rotate playspace around the current HMD, not the player's feet: a
		-- room-scale offset must not make the user's head orbit while turning.
		local displacement = position - pivot
		displacement:Rotate(Angle(0, delta, 0))
		position = pivot + displacement
		angles.y = (angles.y + delta + 180) % 360 - 180
		return true
	end

	function origin.recenter(pl, rawHmd, scale)
		if not rawHmd then return false, { code = "tracking_unavailable", message = "No current HMD pose" } end
		angles = Angle(0, pl:EyeAngles().y - rawHmd.ang.y, 0)
		local displacement = rawHmd.pos * scale
		displacement.z = 0
		displacement:Rotate(angles)
		anchor = Vector(pl:GetPos())
		position = anchor - displacement
		return true
	end

	return origin
end
