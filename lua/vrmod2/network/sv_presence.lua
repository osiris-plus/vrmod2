return function(scope, wire, protocol, registry)
	local peers, controlAt = {}, {}
	local serial = rawget(registry, "vrmod2.networkSerial") or 0
	local nextRelay, accepted, rejected = 0, 0, 0

	local function nextSerial()
		serial = serial % 4294967295 + 1
		rawset(registry, "vrmod2.networkSerial", serial)
		return serial
	end

	local function eligible(pl)
		return IsValid(pl) and pl:Alive() and not pl:InVehicle() and pl:GetMoveType() == MOVETYPE_WALK
	end

	for _, name in ipairs({ wire.control, wire.upload, wire.snapshot }) do util.AddNetworkString(name) end

	wire.receive(scope, wire.control, function(length, pl)
		local now = SysTime()
		if not IsValid(pl) or now < (controlAt[pl] or 0) then return end
		controlAt[pl] = now + .4
		if length ~= 49 then return end
		local version, revision, publish = net.ReadUInt(16), net.ReadUInt(32), net.ReadBool()
		local token = 0
		if version == protocol then
			local peer = peers[pl] or {}
			if publish and (not peer.token or peer.revision ~= revision or peer.expires <= now) then
				peer = { token = nextSerial() }
			elseif not publish then
				peer = { sent = peer.sent }
			end
			peer.revision, peer.expires = revision, now + wire.lease
			peers[pl], token = peer, peer.token or 0
		else
			peers[pl] = nil
		end
		net.Start(wire.control)
		net.WriteUInt(protocol, 16)
		net.WriteUInt(revision, 32)
		net.WriteUInt(token, 32)
		net.Send(pl)
	end)

	wire.receive(scope, wire.upload, function(length, pl)
		local peer, now = peers[pl], SysTime()
		if not peer or not peer.token or now >= peer.expires or now < (peer.nextUpload or 0) then return end
		peer.nextUpload = now + .06
		if length ~= 48 + wire.frameBits or not eligible(pl) then return end
		local token, sequence = net.ReadUInt(32), net.ReadUInt(16)
		if token ~= peer.token or not wire.newer(sequence, peer.sequence, 65536) then return end
		local frame = wire.readFrame()
		if frame and peer.frame and now - peer.at <= wire.timeout then
			local maxStep = 24 + 850 * (now - peer.at)
			for index = 1, 3 do
				if frame[index] and peer.frame[index] and frame[index].pos:DistToSqr(peer.frame[index].pos) > maxStep ^ 2 then
					frame = nil
					break
				end
			end
		end
		if not frame then rejected = math.min(rejected + 1, 2147483647) return end
		peer.sequence, peer.at, peer.frame = sequence, now, frame
		accepted = math.min(accepted + 1, 2147483647)
	end)

	local function relay()
		local now = SysTime()
		if now < nextRelay then return end
		nextRelay = now + wire.interval
		local actors = {}
		for pl, peer in pairs(peers) do
			if not IsValid(pl) or now >= peer.expires then
				peers[pl] = nil
			elseif not eligible(pl) then
				peer.frame = nil
			elseif peer.frame and peer.frame[1] and now - peer.at <= wire.timeout then
				actors[#actors + 1] = { pl = pl, peer = peer, pos = pl:GetPos() }
			end
		end

		local sequence
		for pl, peer in pairs(peers) do
			local position, nearby = pl:GetPos(), {}
			for _, actor in ipairs(actors) do
				local distance = position:DistToSqr(actor.pos)
			if actor.pl ~= pl and distance <= 1536 ^ 2 and pl:TestPVS(actor.pl) then
					nearby[#nearby + 1] = { actor = actor, distance = distance }
				end
			end
			local count = math.min(#nearby, wire.maxActors)
			if count > 0 or peer.sent then
				if count > 0 then
					table.sort(nearby, function(a, b)
						if a.distance == b.distance then return a.actor.pl:EntIndex() < b.actor.pl:EntIndex() end
						return a.distance < b.distance
					end)
				end
				-- Each bounded snapshot is its own baseline, including an empty exit snapshot.
				sequence = sequence or nextSerial()
				net.Start(wire.snapshot, true)
				net.WriteUInt(sequence, 32)
				net.WriteUInt(count, 5)
				for index = 1, count do
					local actor = nearby[index].actor
					net.WriteUInt(actor.pl:EntIndex(), 16)
					net.WriteUInt(actor.pl:UserID(), 32)
					net.WriteUInt(actor.peer.token, 32)
					wire.writeFrame(actor.peer.frame)
				end
				net.Send(pl)
				peer.sent = count > 0
			end
		end
	end

	local function clear(pl)
		if peers[pl] then peers[pl].frame = nil end
	end

	for event, callback in pairs({ Think = relay, PlayerDeath = clear, PlayerSpawn = clear,
		PlayerDisconnected = function(pl) peers[pl], controlAt[pl] = nil, nil end }) do
		local name = "vrmod2.presence.server"
		scope.defer(event .. " presence", function() hook.Remove(event, name) end)
		hook.Add(event, name, callback)
	end

	return function()
		local subscribers, publishers = 0, 0
		for _, peer in pairs(peers) do
			subscribers = subscribers + 1
			if peer.token then publishers = publishers + 1 end
		end
		return { subscribers = subscribers, publishers = publishers, accepted = accepted, rejected = rejected }
	end
end
