-- Standalone Lua 5.2 integration: real runtime, mocked engine math and I/O only.
local function near(actual, expected)
	assert(math.abs(actual - expected) < 1e-8, tostring(actual) .. " ~= " .. tostring(expected))
end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
local function vector(x, y, z)
	if type(x) == "table" then return vector(x.x, x.y, x.z) end
	return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vectorMeta)
end
function vectorMeta.__add(left, right) return vector(left.x + right.x, left.y + right.y, left.z + right.z) end
function vectorMeta.__sub(left, right) return vector(left.x - right.x, left.y - right.y, left.z - right.z) end
function vectorMeta.__mul(left, right) return vector(left.x * right, left.y * right, left.z * right) end
function vectorMeta:Rotate(ang)
	local cosine, sine = math.cos(math.rad(ang.y)), math.sin(math.rad(ang.y))
	self.x, self.y = self.x * cosine - self.y * sine, self.x * sine + self.y * cosine
end
local angleMeta = {}
local function angle(pitch, yaw, roll)
	if type(pitch) == "table" then return angle(pitch.p, pitch.y, pitch.r) end
	return setmetatable({ p = pitch or 0, y = yaw or 0, r = roll or 0 }, angleMeta)
end

local function harness()
	local state = { hooks = {}, registry = {}, now = 1, focus = true, cvars = {}, command = 0 }
	local pl = { pos = vector(100, 200, 10), alive = true, walk = 200, maximum = 120, moveType = 2 }
	function pl:GetPos() return self.pos end
	function pl:EyeAngles() return angle(0, 30, 0) end
	function pl:Alive() return self.alive end
	function pl:InVehicle() return self.vehicle end
	function pl:IsFrozen() return self.frozen end
	function pl:GetMoveType() return self.moveType end
	function pl:GetWalkSpeed() return self.walk end
	function pl:GetMaxSpeed() return self.maximum end
	function pl:SetPos() error("direct SetPos forbidden") end
	function pl:SetVelocity() error("direct SetVelocity forbidden") end
	state.pl = pl
	local env = setmetatable({ CLIENT = true, SERVER = false, unpack = table.unpack }, { __index = _G })
	env._G = env
	env.net = { Receivers = {}, Receive = function(name, callback) env.net.Receivers[name] = callback end }
	env.Color = function() return {} end
	env.Vector, env.Angle = vector, angle
	env.isvector = function(value) return getmetatable(value) == vectorMeta end
	env.isangle = function(value) return getmetatable(value) == angleMeta end
	-- Origin rotations are yaw-only; raw HMD pitch/roll remain independent.
	env.LocalToWorld = function(pos, ang, origin, rotation)
		local rotated = vector(pos)
		rotated:Rotate(rotation)
		return origin + rotated, angle(ang.p, ang.y + rotation.y, ang.r)
	end
	env.debug = { getregistry = function() return state.registry end }
	env.print = function() end
	env.ErrorNoHalt = function(message) error(message) end
	env.require = function() error("native loading forbidden") end
	env.RunConsoleCommand = function() error("console actions forbidden") end
	env.SysTime = function() return state.now end
	env.LocalPlayer = function() return pl end
	env.IsValid = function(value) return value == pl end
	env.system = { HasFocus = function() return state.focus end }
	env.gui = { IsGameUIVisible = function() return state.menu end }
	env.vgui = { CursorVisible = function() return state.cursor end }
	env.input = { IsKeyDown = function() return false end }
	env.engine = { TickInterval = function() return .05 end }
	env.MOVETYPE_WALK = 2
	env.IN_ATTACK, env.IN_JUMP, env.IN_FORWARD, env.IN_BACK = 1, 2, 8, 16
	env.IN_USE, env.IN_MOVELEFT, env.IN_MOVERIGHT = 32, 512, 1024
	env.bit = { bor = bit32.bor }
	env.CreateClientConVar = function(name, default)
		state.cvars[name] = tonumber(default)
		return { GetFloat = function() return state.cvars[name] end }
	end
	env.hook = {
		Add = function(event, name, callback) state.hooks[event .. ":" .. name] = callback end,
		Remove = function(event, name) state.hooks[event .. ":" .. name] = nil end,
		Run = function() end
	}
	env.concommand = { Add = function() end, Remove = function() end }
	local function load(path) return assert(loadfile("lua/" .. path, "t", env))() end
	env.include = function(path)
		if path == "vrmod2/backend/cl_openvr.lua" then
			return function()
				return {
					initialize = function() return true end,
					sample = function() return true, state.poses, state.inputs end,
					status = function() return {} end,
					probe = function() return true end
				}
			end
		end

		if path == "vrmod2/input/cl_bindings.lua" then return function() return true, "fake-manifest.txt" end end

		if path == "vrmod2/render/cl_renderer.lua" then
			return function(_, _, _, _, updateFrame)
				state.updateFrame = updateFrame
				return {
					preflight = function() return true end,
					prepare = function() return true end,
					install = function() return true end,
					isBusy = function() return false end,
					status = function() return {} end
				}
			end
		end

		return load(path)
	end
	state.poses = {
		hmd = { pos = vector(.5, .25, 1.7), ang = angle(12, 20, 3) },
		pose_lefthand = { pos = vector(-.2, 0, 1), ang = angle() },
		pose_righthand = { pos = vector(.2, 0, 1), ang = angle() }
	}
	state.inputs = {
		vector2_walkdirection = { x = 1, y = 1 }, vector2_smoothturn = { x = 0, y = 0 },
		boolean_jump = true, boolean_primaryfire = true, boolean_use = true
	}
	assert(load("vrmod2/sh_bootstrap.lua")())
	state.api = env.vrmod
	assert(not state.api.IsPlayerInVR(pl))
	assert(state.api.Start())
	assert(state.updateFrame())
	function state.move(number)
		state.command = state.command + 1
		local cmd = { number = number or state.command, buttons = 33, forward = 999, side = 999, up = 999 }
		function cmd:CommandNumber() return self.number end
		function cmd:ClearButtons() self.buttons = 0 end
		function cmd:ClearMovement() self.forward, self.side, self.up = 0, 0, 0 end
		function cmd:SetViewAngles(value) self.angles = value end
		function cmd:SetForwardMove(value) self.forward = value end
		function cmd:SetSideMove(value) self.side = value end
		function cmd:SetButtons(value) self.buttons = value end
		assert(state.hooks["CreateMove:vrmod2.locomotion"])(cmd)
		assert(bit32.band(cmd.buttons, env.IN_ATTACK + env.IN_USE) == 0)
		assert(not state.api.IsPlayerInVR(pl), "local session must not grant server eligibility")
		return cmd
	end
	return state
end

local tests = 0
local function test(name, callback)
	local state = harness()
	local ok, err = pcall(callback, state)
	assert(state.api.Stop())
	assert(state.registry["vrmod2.runtime"].dispose())
	assert(ok, name .. ": " .. tostring(err))
	tests = tests + 1
	print("PASS " .. name)
end

test("ordinary command flags, bounded speed and HMD heading", function(state)
	for _, speeds in ipairs({ { 200, 120 }, { 75, 300 } }) do
		state.pl.walk, state.pl.maximum = speeds[1], speeds[2]
		for _, sign in ipairs({ 1, -1 }) do
			state.inputs.vector2_walkdirection = { x = sign, y = sign }
			assert(state.updateFrame())
			local cmd = state.move()
			local speed = math.min(speeds[1], speeds[2])
			near(cmd.forward, sign * speed / math.sqrt(2))
			near(cmd.side, sign * speed / math.sqrt(2))
			near(math.sqrt(cmd.forward ^ 2 + cmd.side ^ 2), speed)
			assert(cmd.buttons == (sign == 1 and 1034 or 530))
			near(cmd.up, 0)
			near(cmd.angles.p, 12)
			near(cmd.angles.y, 50)
			near(cmd.angles.r, 0)
		end
	end
end)

test("negative smooth yaw, fixed roomscale head pivot and duplicate command", function(state)
	state.inputs.vector2_smoothturn.x = 1
	assert(state.updateFrame())
	local before = state.api.GetPose("hmd")
	local cmd = state.move(123)
	near(cmd.angles.y, 45.5)
	local after = state.api.GetPose("hmd")
	for _, component in ipairs({ "x", "y", "z" }) do near(after.pos[component], before.pos[component]) end
	near(state.move(123).angles.y, 45.5)
	near(state.move(124).angles.y, 41)
	for _, component in ipairs({ "x", "y", "z" }) do near(state.api.GetPose("hmd").pos[component], before.pos[component]) end
end)

test("fractional stick circles retain continuous X/Y command magnitudes", function(state)
	state.inputs.boolean_jump = false
	local speed = math.min(state.pl.walk, state.pl.maximum)

	for _, radius in ipairs({ .2, .5, .9 }) do
		local magnitude = (radius - .15) / .85 * speed

		for step = 0, 31 do
			local angle = step * math.pi / 16
			state.inputs.vector2_walkdirection = { x = math.sin(angle) * radius, y = math.cos(angle) * radius }
			assert(state.updateFrame())
			local cmd = state.move()
			near(cmd.forward, math.cos(angle) * magnitude)
			near(cmd.side, math.sin(angle) * magnitude)
		end
	end
end)

for _, reason in ipairs({ "focus", "menu", "cursor", "stale HMD", "dead", "frozen", "vehicle", "unsupported movetype" }) do
	test(reason .. " suppresses held movement, jump and turn", function(state)
		state.inputs.vector2_smoothturn.x = 1
		assert(state.updateFrame())
		if reason == "focus" then state.focus = false end
		if reason == "menu" then state.menu = true end
		if reason == "cursor" then state.cursor = true end
		if reason == "stale HMD" then state.now = state.now + .251 end
		if reason == "dead" then state.pl.alive = false end
		if reason == "frozen" then state.pl.frozen = true end
		if reason == "vehicle" then state.pl.vehicle = true end
		if reason == "unsupported movetype" then state.pl.moveType = 8 end
		local function suppressed()
			local cmd = state.move()
			near(cmd.forward, 0)
			near(cmd.side, 0)
			assert(cmd.buttons == 0 and cmd.angles == nil)
		end
		suppressed()
		if reason ~= "stale HMD" then assert(state.updateFrame()) suppressed() end
	end)
end

test("lost hands clear their axes and jump independently", function(state)
	state.inputs.vector2_smoothturn.x = 1
	state.poses.pose_lefthand = nil
	assert(state.updateFrame())
	assert(state.api.GetStatus().input.axisCount == 1)
	local cmd = state.move()
	near(cmd.forward, 0)
	near(cmd.side, 0)
	assert(cmd.buttons == 2)
	near(cmd.angles.y, 45.5)
	state.poses.pose_lefthand = { pos = vector(), ang = angle() }
	state.poses.pose_righthand = nil
	assert(state.updateFrame())
	assert(state.api.GetStatus().input.axisCount == 1)
	cmd = state.move()
	assert(cmd.forward > 0 and cmd.side > 0 and cmd.buttons == 1032)
	near(cmd.angles.y, 45.5)
end)

test("stop removes hook and releases axes without fake authorization", function(state)
	assert(state.api.GetStatus().input.axisCount == 2)
	assert(state.api.Stop())
	assert(state.hooks["CreateMove:vrmod2.locomotion"] == nil)
	local status = state.api.GetStatus()
	assert(status.state == "stopped" and not status.input.enabled)
	assert(status.input.axisCount == 0 and status.input.heldCount == 0)
	assert(state.api.GetPose("hmd") == nil and not state.api.IsPlayerInVR(state.pl))
end)

print("Passed " .. tests .. " locomotion integration tests")
