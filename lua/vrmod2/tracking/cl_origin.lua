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
