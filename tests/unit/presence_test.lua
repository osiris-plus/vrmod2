local createScope = dofile("lua/vrmod2/core/sh_scope.lua")
local protocol = dofile("lua/vrmod2/core/sh_version.lua").protocol
local networkPath = "lua/vrmod2/network/"
local control, upload, snapshot = "vrmod2_presence", "vrmod2_pose", "vrmod2_snapshot"
local tests = 0

local function equal(actual, expected)
	assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function test(name, callback)
	local ok, err = xpcall(callback, debug.traceback)
	if not ok then error(name .. ": " .. err, 0) end
	tests = tests + 1
	print("PASS " .. name)
end

local vectorMeta = {}
local function vector(x, y, z)
	return setmetatable({x = x, y = y, z = z}, vectorMeta)
end

function vectorMeta.__add(a, b) return vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function vectorMeta.__sub(a, b) return vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function vectorMeta.__mul(a, n) return vector(a.x * n, a.y * n, a.z * n) end
vectorMeta.__index = {
	LengthSqr = function(a) return a.x ^ 2 + a.y ^ 2 + a.z ^ 2 end,
	DistToSqr = function(a, b) return (a - b):LengthSqr() end
}

local function angle(p, y, r)
	return {p = p, y = y, r = r, Forward = function() return vector(1, 0, 0) end}
end

local function player(index, user, x)
	return {
		index = index, user = user, pos = vector(x, 0, 0), inPVS = true,
		EntIndex = function(pl) return pl.index end,
		UserID = function(pl) return pl.user end,
		GetPos = function(pl) return pl.pos end,
		TestPVS = function(pl) return pl.inPVS end,
		Alive = function() return true end,
		InVehicle = function() return false end,
		GetMoveType = function() return 2 end,
		IsPlayer = function() return true end,
		IsDormant = function(pl) return pl.dormant == true end
	}
end

local function readUInt(bits, offset, width)
	local value = 0
	for bit = 0, width - 1 do
		value = value + assert(bits[offset + bit], "net read past payload") * 2 ^ bit
	end
	return value
end

local function fixture()
	local world = {now = 0, packets = {}}
	local names, clients, entities = {}, {}, {}
	local publisherPl, desktopPl = player(7, 7001, 100), player(9, 9001, 200)
	entities[7], entities[9] = publisherPl, desktopPl

	local function realm(pl)
		local side = {pl = pl, scope = createScope(), drawn = {}}
		local hooks, incoming, outgoing, cursor = {}
		local net = {Receivers = {}}
		local env = setmetatable({
			SERVER = pl == nil, CLIENT = pl ~= nil, net = net,
			SysTime = function() return world.now end,
			IsValid = function(entity) return entity ~= nil end,
			MOVETYPE_WALK = 2,
			Vector = vector, Angle = angle, Color = function(...) return {...} end,
			LocalPlayer = function() return pl end,
			Entity = function(index) return entities[index] end,
			LerpVector = function(fraction, a, b) return a + (b - a) * fraction end,
			LerpAngle = function(fraction, a, b)
				return angle(a.p + (b.p - a.p) * fraction, a.y + (b.y - a.y) * fraction, a.r + (b.r - a.r) * fraction)
			end,
			render = {
				DrawWireframeBox = function(pos, ang) side.drawn[#side.drawn + 1] = {pos = pos, ang = ang} end,
				DrawLine = function() end
			},
			util = {
				AddNetworkString = function(name) assert(not pl) names[name] = true end,
				NetworkStringToID = function(name) return names[name] and 1 or 0 end
			},
			hook = {
				Add = function(event, name, callback)
					hooks[event] = hooks[event] or {}
					hooks[event][name] = callback
				end,
				Remove = function(event, name) hooks[event][name] = nil end
			}
		}, {__index = _G})
		env._G = env
		side.net = net
		side.wire = assert(loadfile(networkPath .. "sh_pose_wire.lua", "t", env))()
		function side.run(event, ...)
			for _, callback in pairs(hooks[event] or {}) do callback(...) end
		end

		function side.deliver(packet, sender)
			assert(not incoming, "nested receive in the same realm")
			incoming, cursor = packet.bits, 1
			assert(net.Receivers[packet.name], "missing receiver for " .. packet.name)(#incoming, sender)
			incoming = nil
		end

		function net.Receive(name, callback) net.Receivers[name] = callback end
		function net.Start(name, unreliable)
			assert(names[name] and not outgoing, "unexpected net.Start: " .. name)
			outgoing = {name = name, unreliable = unreliable == true, bits = {}, from = side}
		end

		local function write(value, width, min, max)
			assert(value % 1 == 0 and value >= min and value <= max, "value outside net field range")
			local bits = outgoing.bits
			value = value % 2 ^ width
			for _ = 1, width do
				bits[#bits + 1] = value % 2
				value = math.floor(value / 2)
			end
		end

		function net.WriteUInt(value, width) write(value, width, 0, 2 ^ width - 1) end
		function net.WriteInt(value, width) write(value, width, -2 ^ (width - 1), 2 ^ (width - 1) - 1) end
		function net.WriteBool(value) net.WriteUInt(value and 1 or 0, 1) end
		function net.ReadUInt(width)
			local value = readUInt(incoming, cursor, width)
			cursor = cursor + width
			return value
		end

		function net.ReadInt(width)
			local value = net.ReadUInt(width)
			return value >= 2 ^ (width - 1) and value - 2 ^ width or value
		end

		function net.ReadBool() return net.ReadUInt(1) == 1 end
		local function send(recipient)
			local packet = assert(outgoing)
			outgoing, packet.to = nil, recipient
			world.packets[#world.packets + 1] = packet
			recipient.deliver(packet, pl)
		end

		if pl then
			function net.SendToServer() send(world.server) end
			clients[pl] = side
		else
			function net.Send(recipient) send(assert(clients[recipient])) end
		end

		local moduleName = pl and "cl_presence.lua" or "sv_presence.lua"
		side.start = assert(loadfile(networkPath .. moduleName, "t", env))()
		return side
	end

	world.server, world.publisher, world.desktop = realm(), realm(publisherPl), realm(desktopPl)
	local server, publisher, desktop = world.server, world.publisher, world.desktop
	world.share = true
	local poses = {
		hmd = {pos = vector(102.2, -1.1, 64), ang = angle(-12.34, 181, 3.21)},
		pose_lefthand = {pos = vector(95, 8, 45), ang = angle(0, 0, 0)}
	}
	server.status = server.start(server.scope, server.wire, protocol, {})
	publisher.status = publisher.start(publisher.scope, publisher.wire, protocol, {}, function() return true end,
		function(name) return poses[name] end, function() return world.share end)
	desktop.status = desktop.start(desktop.scope, desktop.wire, protocol, {}, function() return false end,
		function() error("desktop tried to sample a pose") end, function() return true end)

	function world.take(name, from, to, length, unreliable)
		local packet = assert(table.remove(world.packets, 1), "no packet for " .. name)
		equal(packet.name, name)
		equal(packet.from, from)
		equal(packet.to, to)
		equal(#packet.bits, length)
		equal(packet.unreliable, unreliable == true)
		return packet.bits
	end

	function world.connect()
		desktop.run("Think")
		local request = world.take(control, desktop, server, 49)
		equal(readUInt(request, 1, 16), protocol)
		equal(readUInt(request, 49, 1), 0)
		local ack = world.take(control, server, desktop, 80)
		equal(readUInt(ack, 17, 32), readUInt(request, 17, 32))
		equal(readUInt(ack, 49, 32), 0)
		equal(desktop.status().state, "observing")

		publisher.run("Think")
		request = world.take(control, publisher, server, 49)
		equal(readUInt(request, 49, 1), 1)
		ack = world.take(control, server, publisher, 80)
		equal(readUInt(ack, 17, 32), readUInt(request, 17, 32))
		world.token = readUInt(ack, 49, 32)
		assert(world.token ~= 0)
		local pose = world.take(upload, publisher, server, 339, true)
		equal(readUInt(pose, 1, 32), world.token)
		equal(readUInt(pose, 33, 16), 1)
		equal(readUInt(pose, 49, 3), 3)
		equal(publisher.status().state, "publishing")
		equal(server.status().subscribers, 2)
		equal(server.status().publishers, 1)
		equal(server.status().accepted, 1)
		equal(#world.packets, 0)
	end

	function world.relay(count)
		server.run("Think")
		local bits = world.take(snapshot, server, desktop, 37 + count * 371, true)
		equal(readUInt(bits, 33, 5), count)
		equal(#world.packets, 0)
		return bits
	end

	return world
end

test("handshake and quantized pose relay to a desktop observer", function()
	local world = fixture()
	world.connect()
	local packet = world.relay(1)
	equal(readUInt(packet, 38, 16), world.publisher.pl.index)
	equal(readUInt(packet, 54, 32), world.publisher.pl.user)
	equal(readUInt(packet, 86, 32), world.token)
	equal(world.publisher.status().visible, 0)
	equal(world.desktop.status().visible, 1)
	world.desktop.run("PostDrawOpaqueRenderables", false, false, false)
	local drawn = world.desktop.drawn
	equal(#drawn, 2)
	equal(drawn[1].pos.x, 102.25)
	equal(drawn[1].pos.y, -1.125)
	equal(drawn[1].pos.z, 64)
	equal(drawn[1].ang.p, -12.34)
	equal(drawn[1].ang.y, -179)
	equal(drawn[2].pos.x, 95)
	equal(drawn[2].pos.y, 8)
end)

test("interest exits clear the snapshot and re-entry sends a baseline", function()
	local world = fixture()
	world.connect()
	world.relay(1)
	world.now, world.desktop.pl.inPVS = .125, false
	world.relay(0)
	equal(world.desktop.status().visible, 0)
	world.now, world.desktop.pl.inPVS, world.desktop.pl.pos = .25, true, vector(2000, 0, 0)
	world.server.run("Think")
	equal(#world.packets, 0)
	world.now, world.desktop.pl.pos = .375, vector(200, 0, 0)
	world.relay(1)
	equal(world.desktop.status().visible, 1)
end)

test("local pose timeout, server frame expiry and subscription lease expiry", function()
	local world = fixture()
	world.connect()
	world.relay(1)
	world.now = .5
	equal(world.desktop.status().visible, 1)
	world.now = .625
	equal(world.desktop.status().visible, 0)
	world.relay(0)
	equal(world.server.status().publishers, 1)
	world.now = 8
	world.server.run("Think")
	equal(world.server.status().subscribers, 0)
	equal(world.server.status().publishers, 0)
	equal(#world.packets, 0)
end)

test("disabling sharing stops uploads and clears the desktop before pose expiry", function()
	local world = fixture()
	world.connect()
	world.now = .25
	world.publisher.run("Think")
	world.take(upload, world.publisher, world.server, 339, true)
	world.relay(1)
	world.now, world.share = .5, false
	world.publisher.run("Think")
	local request = world.take(control, world.publisher, world.server, 49)
	equal(readUInt(request, 49, 1), 0)
	local ack = world.take(control, world.server, world.publisher, 80)
	equal(readUInt(ack, 49, 32), 0)
	equal(world.publisher.status().state, "observing")
	equal(world.server.status().subscribers, 2)
	equal(world.server.status().publishers, 0)
	equal(world.desktop.status().visible, 1)
	world.relay(0)
	equal(world.desktop.status().visible, 0)
end)

local function injectUpload(world, sequence, token, frameTable, extraBit)
	world.now = world.now + .125
	local publisher, net = world.publisher, world.publisher.net
	net.Start(upload, true)
	net.WriteUInt(token, 32)
	net.WriteUInt(sequence, 16)
	publisher.wire.writeFrame(frameTable)
	if extraBit then net.WriteBool(false) end
	net.SendToServer()
	world.take(upload, publisher, world.server, extraBit and 340 or 339, true)
end

local head = {pos = vector(2, -1, 64), ang = angle(0, 0, 0)}

test("upload sequence wraps at 16 bits and rejects duplicates and older packets", function()
	local world = fixture()
	world.connect()
	-- Reach the wrap point from the real first upload using forward jumps below half the range.
	for _, sequence in ipairs({32768, 65535, 0}) do
		injectUpload(world, sequence, world.token, {head})
	end
	equal(world.server.status().accepted, 4)
	for _, sequence in ipairs({0, 65535, 32768}) do
		injectUpload(world, sequence, world.token, {head})
		equal(world.server.status().accepted, 4)
	end
	injectUpload(world, 1, world.token, {head})
	equal(world.server.status().accepted, 5)
	world.relay(1)
	equal(world.desktop.status().visible, 1)
end)

test("upload validation rejects wrong tokens, lengths and frame schemas without advancing sequence", function()
	local world = fixture()
	world.connect()
	injectUpload(world, 2, 0, {head})
	equal(world.server.status().accepted, 1)
	injectUpload(world, 2, world.token, {head}, true)
	equal(world.server.status().accepted, 1)
	local farHead = {pos = vector(130, 0, 0), ang = head.ang}
	for index, invalidFrame in ipairs({{[2] = head}, {farHead}}) do
		injectUpload(world, 2, world.token, invalidFrame)
		equal(world.server.status().accepted, 1)
		equal(world.server.status().rejected, index)
	end
	injectUpload(world, 2, world.token, {head})
	equal(world.server.status().accepted, 2)
	world.relay(1)
	equal(world.desktop.status().visible, 1)
end)

local function injectSnapshot(world, serial, actors)
	local server, desktop = world.server, world.desktop
	local net, pl = server.net, world.publisher.pl
	net.Start(snapshot, true)
	net.WriteUInt(serial, 32)
	net.WriteUInt(#actors, 5)
	for _, token in ipairs(actors) do
		net.WriteUInt(pl.index, 16)
		net.WriteUInt(pl.user, 32)
		net.WriteUInt(token, 32)
		server.wire.writeFrame({head})
	end
	net.Send(desktop.pl)
	world.take(snapshot, server, desktop, 37 + #actors * 371, true)
end

test("snapshot serial wraps at 32 bits; invalid and out-of-order snapshots do not replace actors", function()
	local world = fixture()
	world.connect()
	injectSnapshot(world, 4294967295, {})
	injectSnapshot(world, 0, {world.token})
	equal(world.desktop.status().visible, 1)
	for _, serial in ipairs({0, 4294967295, 2147483648}) do
		injectSnapshot(world, serial, {})
		equal(world.desktop.status().visible, 1)
	end
	injectSnapshot(world, 1, {0})
	equal(world.desktop.status().visible, 1)
	injectSnapshot(world, 1, {world.token, world.token})
	equal(world.desktop.status().visible, 1)
	injectSnapshot(world, 1, {})
	equal(world.desktop.status().visible, 0)
end)

test("closing the publisher scope withdraws presence and removes its hooks and receivers", function()
	local world = fixture()
	world.connect()
	world.relay(1)
	world.now = .5
	equal(#world.publisher.scope.close(), 0)
	local request = world.take(control, world.publisher, world.server, 49)
	equal(readUInt(request, 49, 1), 0)
	world.take(control, world.server, world.publisher, 80)
	equal(world.publisher.status().state, "stopped")
	equal(next(world.publisher.net.Receivers), nil)
	world.relay(0)
	equal(world.desktop.status().visible, 0)
	world.now = 2.125
	world.publisher.run("Think")
	equal(#world.packets, 0)
end)

print("OK " .. tests .. " presence tests")
