return function(scope, wire, protocol, registry, active, getPose, share, installAvatar, showMarkers)
	local token, ackAt, nextControl, nextUpload, sequence = 0, -math.huge, 0, 0, 0
	local desired, compatible, latest, actors
	local revision = rawget(registry, "vrmod2.presenceRevision") or 0
	local status = "waiting"
	local name = "vrmod2.presence.client"
	local colors = { Color(245, 220, 95), Color(85, 180, 255), Color(255, 125, 95) }
	local mins, maxs = Vector(-3, -3, -3), Vector(3, 3, 3)

	local function advanceRevision()
		revision = revision % 4294967295 + 1
		rawset(registry, "vrmod2.presenceRevision", revision)
	end

	local function control(publish)
		net.Start(wire.control)
		net.WriteUInt(protocol, 16)
		net.WriteUInt(revision, 32)
		net.WriteBool(publish)
		net.SendToServer()
	end

	wire.receive(scope, wire.control, function(length)
		if length ~= 80 then return end
		local version, echoed, assigned = net.ReadUInt(16), net.ReadUInt(32), net.ReadUInt(32)
		if echoed ~= revision then return end
		compatible, ackAt = version == protocol, SysTime()
		if not compatible then
			status, token, actors = "incompatible", 0, nil
			return
		end
		if token ~= assigned then sequence, nextUpload = 0, 0 end
		token = desired and assigned or 0
		status = token ~= 0 and "publishing" or "observing"
	end)

	wire.receive(scope, wire.snapshot, function(length)
		if not compatible or length < 37 then return end
		local serial, count = net.ReadUInt(32), net.ReadUInt(5)
		if count > wire.maxActors or length ~= 37 + count * wire.actorBits
			or not wire.newer(serial, latest, 4294967296) then return end
		local now, nextActors = SysTime(), {}
		for _ = 1, count do
			local index, user, id = net.ReadUInt(16), net.ReadUInt(32), net.ReadUInt(32)
			local frame = wire.readFrame()
			if index == 0 or id == 0 or not frame or not frame[1] or nextActors[index] then return end
			local old = actors and actors[index]
			local continuous = old and old.user == user and old.id == id and now - old.at <= wire.timeout
			nextActors[index] = { user = user, id = id, frame = frame, previous = continuous and old.frame,
				at = now, duration = continuous and math.max(.04, math.min(.2, now - old.at)) or 0 }
		end
		latest, actors = serial, nextActors
	end)

	local nextRequest = 0
	local function tick()
		local now, pl = SysTime(), LocalPlayer()
		if not IsValid(pl) or util.NetworkStringToID(wire.control) == 0 then return end
		local publish = active() and share()
		if publish ~= desired then
			desired, token, nextControl = publish, 0, 0
			advanceRevision()
		end
		if now >= nextControl and now >= nextRequest then
			control(desired)
			nextControl, nextRequest = now + 2, now + .5
		end
		if now - ackAt > wire.lease then
			status, token, actors = "waiting", 0, nil
			return
		end
		if not desired or token == 0 or now < nextUpload then return end
		if not pl:Alive() or pl:InVehicle() or pl:GetMoveType() ~= MOVETYPE_WALK then return end
		nextUpload = now + wire.interval
		sequence = (sequence + 1) % 65536
		local frame = wire.capture(getPose, pl:GetPos())
		net.Start(wire.upload, true)
		net.WriteUInt(token, 32)
		net.WriteUInt(sequence, 16)
		wire.writeFrame(frame)
		net.SendToServer()
	end

	local function resolve(index, actor, now)
		if now - actor.at > wire.timeout then return end
		local pl = Entity(index)
		if not IsValid(pl) or pl == LocalPlayer() or not pl:IsPlayer() or not pl:Alive()
			or pl:IsDormant() or pl:UserID() ~= actor.user then return end
		return pl
	end

	local function sample(pl, actor, now)
		local frame, base = {}, pl:GetPos()
		local fraction = actor.duration > 0 and math.min(1, (now - actor.at) / actor.duration) or 1
		for part = 1, 3 do
			local pose = actor.frame[part]
			if pose then
				local previous = actor.previous and actor.previous[part]
				frame[part] = {
					pos = base + (previous and LerpVector(fraction, previous.pos, pose.pos) or pose.pos),
					ang = previous and LerpAngle(fraction, previous.ang, pose.ang) or pose.ang
				}
			end
		end
		return frame
	end

	local syncAvatar, hasAvatar
	if installAvatar then
		syncAvatar, hasAvatar = installAvatar(scope, function(pl, now)
			local index = pl:EntIndex()
			local actor = actors and actors[index]
			if actor and resolve(index, actor, now) == pl then return sample(pl, actor, now) end
		end)
	end

	local function update()
		tick()
		if not syncAvatar then return end
		local visible, now = {}, SysTime()
		for index, actor in pairs(actors or {}) do
			local pl = resolve(index, actor, now)
			if pl then visible[pl] = true end
		end
		syncAvatar(visible)
	end

	local function draw(depth, sky, sky3D)
		if depth or sky or sky3D or not actors then return end
		local now = SysTime()
		for index, actor in pairs(actors) do
			local pl = resolve(index, actor, now)
			if pl and (not hasAvatar or not hasAvatar(pl) or showMarkers()) then
				for part, pose in pairs(sample(pl, actor, now)) do
					render.DrawWireframeBox(pose.pos, pose.ang, mins, maxs, colors[part], true)
					render.DrawLine(pose.pos, pose.pos + pose.ang:Forward() * 10, colors[part], true)
				end
			end
		end
	end

	for event, callback in pairs({ Think = update, PostDrawOpaqueRenderables = draw }) do
		scope.defer(event .. " presence", function() hook.Remove(event, name) end)
		hook.Add(event, name, callback)
	end
	scope.defer("stop pose publication", function()
		if desired and util.NetworkStringToID(wire.control) ~= 0 then
			advanceRevision()
			control(false)
		end
		actors, token, status = nil, 0, "stopped"
	end)

	return function()
		local count, avatars, now = 0, 0, SysTime()
		for index, actor in pairs(actors or {}) do
			local pl = resolve(index, actor, now)
			if pl then
				count = count + 1
				if hasAvatar and hasAvatar(pl) then avatars = avatars + 1 end
			end
		end
		return { state = status, visible = count, avatars = avatars }
	end
end
