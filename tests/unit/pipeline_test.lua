-- Standalone mocks only: no game, native DLL, rendering, or SteamVR calls.
local tests, failures = 0, 0

local function equal(actual, expected)
	assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function near(actual, expected)
	assert(math.abs(actual - expected) < .000001, "expected approximately " .. expected .. ", got " .. tostring(actual))
end

local function test(name, callback)
	tests = tests + 1
	local ok, err = pcall(callback)

	if not ok then
		failures = failures + 1
		print("FAIL " .. name .. ": " .. tostring(err))
		return
	end

	print("PASS " .. name)
end

local function environment()
	local registry = {}
	local env = setmetatable({ unpack = table.unpack }, { __index = _G })
	env._G = env
	env.debug = { getregistry = function() return registry end, traceback = debug.traceback }
	env.require = function() error("unexpected native require") end
	return env, registry
end

local function loadModule(path, env)
	return assert(loadfile("lua/" .. path, "t", env))()
end

local function display()
	local info = { RecommendedWidth = 1000, RecommendedHeight = 800 }

	for eyeIndex, name in ipairs({ "Left", "Right" }) do
		info["Projection" .. name] = {
			{ 1, 0, eyeIndex == 1 and .2 or -.1, 0 },
			{ 0, 2, eyeIndex == 1 and .1 or -.2, 0 },
			{ 0, 0, -1, -2 }
		}
		info["Transform" .. name] = {
			{ 1, 0, 0, eyeIndex == 1 and -.032 or .032 },
			{ 0, 1, 0, .01 },
			{ 0, 0, 1, .02 }
		}
	end

	return info
end

local project = loadModule("vrmod2/render/sh_projection.lua", environment())

test("projection keeps submission rectangles inside the atlas and separates optical shift", function()
	local ok, result = project(display(), true, 1)
	equal(ok, true)
	equal(result.width, 2400)
	equal(result.height, 960)
	local expected = { 1 / 12, 0, .5, 10 / 11, .5, 1 / 6, 21 / 22, 1 }
	equal(#result.bounds, #expected)
	for index, value in ipairs(expected) do near(result.bounds[index], value) end
	near(result.eyes[1].fov, math.deg(math.atan(1.2)) * 2)
	near(result.eyes[1].aspect, 1.2 / .55)
	equal(result.eyes[1].x, 0)
	equal(result.eyes[2].x, 1200)
	near(result.eyes[1].offset[1], -.02)
	near(result.eyes[1].offset[2], .032)
	near(result.eyes[1].offset[3], .01)
	near(result.eyes[1].window.left, 1 / 6)
	near(result.eyes[1].window.right, 1)
	near(result.eyes[1].window.top, 1 / 11)
	near(result.eyes[1].window.bottom, 1)
end)

test("symmetric eyes do not enlarge the nominal frustum", function()
	local info = display()
	for _, name in ipairs({ "Left", "Right" }) do info["Projection" .. name][1][3], info["Projection" .. name][2][3] = 0, 0 end
	local ok, result = project(info, true, 1)
	equal(ok, true)

	for _, eye in ipairs(result.eyes) do
		near(eye.fov, 90)
		near(eye.aspect, 2)
		near(eye.window.left, 0)
		near(eye.window.right, 1)
		near(eye.window.top, 0)
		near(eye.window.bottom, 1)
	end
end)

test("non-Windows projection flips V only and dimensions remain bounded", function()
	local ok, result = project(display(), false, 100)
	equal(ok, true)
	assert(result.width <= 16384 and result.height <= 8192)
	assert(result.width * result.height <= 32000000 and result.limited)
	near(result.bounds[1], 1 / 12)
	near(result.bounds[2], 1)
	near(result.bounds[3], .5)
	near(result.bounds[4], 1 / 11)
	local winOk, win = project(display(), true, 100)
	equal(winOk, true)

	for _, index in ipairs({ 2, 4, 6, 8 }) do near(result.bounds[index], 1 - win.bounds[index]) end
	for index, eye in ipairs(result.eyes) do
		for component, value in ipairs(eye.uv) do near(value, win.eyes[index].uv[component]) end
	end
	ok, result = project(display(), true, .001)
	equal(ok, true)
	equal(result.width, 32)
	equal(result.height, 16)
end)

test("recommended density is preserved after crop instead of capping the envelope at 2048", function()
	local info = display()
	info.RecommendedWidth, info.RecommendedHeight = 3056, 3292
	for _, name in ipairs({ "Left", "Right" }) do
		info["Projection" .. name][1][3] = name == "Left" and -.24251264333724976 or .24251264333724976
		info["Projection" .. name][2][3] = -.193187415599823
	end
	local ok, result = project(info, true, 1)
	equal(ok, true)
	equal(result.width, 7596)
	equal(result.height, 3928)
	equal(result.limited, false)

	for _, eye in ipairs(result.eyes) do
		assert(math.floor((eye.uv[3] - eye.uv[1]) * result.width) >= 3056)
		assert(math.floor((eye.uv[4] - eye.uv[2]) * result.height) >= 3292)
	end
end)

test("resolution scales sample density and budgets preserve optics", function()
	local info = display()
	local ok, base = project(info, true, 1)
	equal(ok, true)
	local scaledOk, scaled = project(info, true, 1.5)
	equal(scaledOk, true)
	equal(scaled.width, base.width * 1.5)
	equal(scaled.height, base.height * 1.5)

	for _, limits in ipairs({
		{ width = 2048, height = 1024, pixels = 1000000 },
		{ width = 16384, height = 8192, pixels = 512 },
		{ width = 100, height = 20, pixels = 2000 }
	}) do
		local limitedOk, limited = project(info, true, 1.5, limits)
		equal(limitedOk, true)
		assert(limited.width <= limits.width and limited.height <= limits.height)
		assert(limited.width * limited.height <= limits.pixels and limited.limited)
		for index, value in ipairs(base.bounds) do near(limited.bounds[index], value) end
	end
	local invalid = project(info, true, 1, { width = 32, height = 16, pixels = 511 })
	equal(invalid, false)
end)

test("bounded UV crops reconstruct OpenVR NDC without asymmetric engine views", function()
	for _, xoffset in ipairs({ -1.5, -.552, -.1, 0, .2, 1.3 }) do
		for _, yoffset in ipairs({ -1.2, -.214, 0, .1, 1.1 }) do
			for _, xscale in ipairs({ .5, 1, 2 }) do
				local info = display()
				local matrix = info.ProjectionLeft
				local yscale = 1.7
				matrix[1][1], matrix[1][3] = xscale, xoffset
				matrix[2][2], matrix[2][3] = yscale, yoffset
				local ok, result = project(info, true, 1)
				equal(ok, true)
				local eye = result.eyes[1]
				local window = eye.window
				local baseX = 1 / math.tan(math.rad(eye.fov) / 2)
				local baseY = baseX * eye.aspect
				for _, edge in pairs(window) do assert(edge >= 0 and edge <= 1, "offcenter leaves nominal culling frustum") end
				local umin, umax = eye.uv[1] * 2, eye.uv[3] * 2
				local vmin, vmax = eye.uv[2], eye.uv[4]

				for _, slope in ipairs({ (xoffset - 1) / xscale, 0, .37, (xoffset + 1) / xscale }) do
					local imageU = .5 * (baseX * slope + 1)
					local ndc = 2 * (imageU - umin) / (umax - umin) - 1
					near(ndc, xscale * slope - xoffset)
				end
				assert(math.abs((xoffset - 1) / xscale) <= 1 / baseX + .00000001)
				assert(math.abs((xoffset + 1) / xscale) <= 1 / baseX + .00000001)
				assert(math.abs((yoffset - 1) / yscale) <= 1 / baseY + .00000001)
				assert(math.abs((yoffset + 1) / yscale) <= 1 / baseY + .00000001)

				for _, slope in ipairs({ (yoffset - 1) / yscale, 0, -.23, (yoffset + 1) / yscale }) do
					local imageV = .5 * (1 - baseY * slope)
					local ndc = 1 - 2 * (imageV - vmin) / (vmax - vmin)
					near(ndc, yscale * slope - yoffset)
				end

				for _, value in ipairs(result.bounds) do assert(value >= 0 and value <= 1) end
			end
		end
	end
end)

local invalidDisplays = {
	{ "missing display", function() return nil, 1 end },
	{ "missing dimensions", function() return {}, 1 end },
	{ "zero width", function(info) info.RecommendedWidth = 0 return info, 1 end },
	{ "NaN dimensions", function(info) info.RecommendedHeight = 0 / 0 return info, 1 end },
	{ "infinite resolution", function(info) return info, math.huge end },
	{ "NaN resolution", function(info) return info, 0 / 0 end },
	{ "string resolution", function(info) return info, "1" end },
	{ "zero resolution", function(info) return info, 0 end },
	{ "negative resolution", function(info) return info, -1 end },
	{ "missing eye", function(info) info.ProjectionRight = nil return info, 1 end },
	{ "missing row", function(info) info.TransformLeft[2] = nil return info, 1 end },
	{ "nonfinite matrix", function(info) info.ProjectionLeft[2][3] = math.huge return info, 1 end },
	{ "zero projection scale", function(info) info.ProjectionRight[1][1] = 0 return info, 1 end },
	{ "negative projection scale", function(info) info.ProjectionLeft[2][2] = -1 return info, 1 end },
	{ "skew projection", function(info) info.ProjectionLeft[1][2] = .1 return info, 1 end },
	{ "translated projection", function(info) info.ProjectionLeft[2][4] = .1 return info, 1 end },
	{ "unrepresentable offset", function(info) info.ProjectionLeft[1][3] = 1e100 return info, 1 end },
	{ "overflowing projection", function(info)
		info.ProjectionLeft[1][1], info.ProjectionLeft[2][2] = 1e-320, 1e-320
		return info, 1
	end }
}

for _, entry in ipairs(invalidDisplays) do
	test("projection rejects " .. entry[1], function()
		local info, resolution = entry[2](display())
		local ok, err = project(info, true, resolution)
		equal(ok, false)
		equal(err.code, "display_invalid")
	end)
end

local function mockBackend(version)
	local env, registry = environment()
	local calls = {}
	local native = {}
	local names = {
		"GetVersion", "IsHMDPresent", "Init", "Shutdown", "GetDisplayInfo",
		"SetActionManifest", "SetActiveActionSets", "UpdatePosesAndActions",
		"GetPoses", "GetActions", "ShareTextureBegin", "ShareTextureFinish",
		"SetSubmitTextureBounds", "SubmitSharedTexture"
	}

	for _, name in ipairs(names) do
		native[name] = function(...)
			table.insert(calls, { name = name, args = { ... } })
			if name == "GetVersion" then return version end
			if name == "IsHMDPresent" then return true end
			if name == "GetPoses" or name == "GetActions" then return {} end
		end
	end

	env.require = function(name)
		equal(name, "vrmod")
		table.insert(calls, { name = "require" })
		env.vrmod = native
	end
	local factory = loadModule("vrmod2/backend/cl_openvr.lua", env)
	local backend = factory()
	return backend, native, calls, env, registry
end

test("backend include and construction do not load or call native", function()
	local _, _, calls = mockBackend(21)
	equal(#calls, 0)
end)

test("missing module preserves public global and returns structured error", function()
	local backend, _, _, env, registry = mockBackend(21)
	local public = {}
	env.vrmod = public
	env.require = function() error("module not installed") end
	local ok, err = backend.probe()
	equal(ok, false)
	equal(err.code, "native_unavailable")
	equal(env.vrmod, public)
	equal(registry["vrmod2.native"], nil)
end)

test("unknown native version is refused before initialization", function()
	local backend, _, calls = mockBackend(999)
	local ok, err = backend.probe()
	equal(ok, false)
	equal(err.code, "native_contract_unknown")
	equal(#calls, 2)
	equal(calls[2].name, "GetVersion")
end)

test("missing required export is refused without invoking native", function()
	local backend, native, calls = mockBackend(21)
	native.GetPoses = nil
	local ok, err = backend.probe()
	equal(ok, false)
	equal(err.code, "native_export_missing")
	equal(err.message, "GetPoses")
	equal(#calls, 1)
end)

test("known contracts cache exports and forward canonical bounds unchanged", function()
	for _, version in ipairs({ 20, 21, 23 }) do
		local backend, _, calls, env = mockBackend(version)
		local public = {}
		env.vrmod = public
		local ok, details = backend.probe()
		equal(ok, true)
		equal(details.version, version)
		equal(env.vrmod, public)
		equal(backend.probe(), true)
		equal(#calls, 3)
		local _, projected = project(display(), true, 1)
		equal(backend.setBounds(projected.bounds), true)
		local forwarded = calls[#calls]
		equal(forwarded.name, "SetSubmitTextureBounds")
		for index, value in ipairs(projected.bounds) do equal(forwarded.args[index], value) end
	end
end)

test("backend refuses screenshot-unsafe bounds before invoking native", function()
	local backend, _, calls = mockBackend(21)
	equal(backend.probe(), true)
	local count = #calls

	for _, bounds in ipairs({
		{ -.138, 0, .5, 1, .5, 0, 1, 1 },
		{ 0, 0, .5, 1.107, .5, 0, 1, 1 },
		{ 0, 0, .5, math.huge, .5, 0, 1, 1 },
		{ 0, 0, .5, 0 / 0, .5, 0, 1, 1 },
		{ 0, 0, 0, 1, .5, 0, 1, 1 },
		{ .5, 0, 0, 1, .5, 0, 1, 1 },
		{ 0, 0, .5, 0, .5, 0, 1, 1 },
		{ 0, 0, .5, 1 }
	}) do
		local ok, err = backend.setBounds(bounds)
		equal(ok, false)
		equal(err.code, "texture_bounds_invalid")
		equal(#calls, count)
	end
end)

local function initializeBackend(backend, env)
	local scope = loadModule("vrmod2/core/sh_scope.lua", env)()
	equal(backend.initialize(scope, "manifest.txt"), true)
	return scope
end

for _, reused in ipairs({ true, false }) do
	test("backend clears prior outer pose table with " .. (reused and "reused" or "fresh") .. " native tables", function()
		local backend, native, _, env = mockBackend(21)
		local scope = initializeBackend(backend, env)
		local outer, hand = {}, { pos = "retained native inner pose" }
		local sample = 0
		native.GetPoses = function()
			sample = sample + 1
			if sample > 1 then equal(next(outer), nil) end
			if not reused then outer = {} end
			outer.hmd = { frame = sample }
			if sample == 1 then outer.pose_lefthand = hand end
			return outer
		end
		local ok, first = backend.sample()
		equal(ok, true)
		equal(first.pose_lefthand, hand)
		local secondOk, second = backend.sample()
		equal(secondOk, true)
		equal(second.pose_lefthand, nil)
		equal(second.hmd.frame, 2)
		equal(hand.pos, "retained native inner pose")
		equal(first == second, reused)
		if not reused then equal(next(first), nil) end
		equal(#scope.close(), 0)
	end)
end

test("repeated malformed native pose result stays a structured failure", function()
	local backend, native, _, env = mockBackend(21)
	local scope = initializeBackend(backend, env)
	native.GetPoses = function() return "invalid poses" end

	for attempt = 1, 2 do
		local ok, err = backend.sample()
		equal(ok, false)
		equal(err.code, "native_sample_invalid")
	end

	equal(#scope.close(), 0)
end)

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
	local yaw = math.rad(ang.y)
	self.x, self.y = self.x * math.cos(yaw) - self.y * math.sin(yaw), self.x * math.sin(yaw) + self.y * math.cos(yaw)
end

local angleMeta = {}

local function angle(pitch, yaw, roll)
	if type(pitch) == "table" then return angle(pitch.p, pitch.y, pitch.r) end
	return setmetatable({ p = pitch or 0, y = yaw or 0, r = roll or 0 }, angleMeta)
end

local function trackingEnvironment()
	local env = environment()
	env.Vector, env.Angle = vector, angle
	env.isvector = function(value) return getmetatable(value) == vectorMeta end
	env.isangle = function(value) return getmetatable(value) == angleMeta end
	env.now = 10
	env.SysTime = function() return env.now end
	-- Yaw-only transform is sufficient for the origin contract exercised here.
	env.LocalToWorld = function(pos, ang, originPos, originAng)
		local rotated = vector(pos)
		rotated:Rotate(originAng)
		return originPos + rotated, angle(ang.p, ang.y + originAng.y, ang.r)
	end
	return env
end

test("tracking validates values, copies facade poses, expires and drops lost devices", function()
	local env = trackingEnvironment()
	local tracking = loadModule("vrmod2/tracking/cl_tracking.lua", env)({
		transform = function(pos, ang, scale) return pos * scale, angle(ang) end
	})
	local raw = { pos = vector(1, 2, 3), ang = angle(4, 5, 6) }
	tracking.update({ hmd = raw, pose_lefthand = raw, untrusted = raw }, 2)
	local pose = tracking.get("hmd")
	equal(pose.pos.x, 2)
	equal(pose.sequence, 1)
	equal(pose.sampledAt, 10)
	equal(pose.space, "world")
	equal(pose.valid, true)
	pose.pos.x, pose.ang.y = 99, 99
	equal(tracking.get("hmd").pos.x, 2)
	equal(tracking.get("hmd").ang.y, 5)
	raw.pos.x = 77
	equal(tracking.getRawHmd().pos.x, 1)
	equal(tracking.get("untrusted"), nil)
	env.now = 10.251
	equal(tracking.get("hmd"), nil)
	equal(tracking.getRawHmd(), nil)
	tracking.update({ hmd = { pos = vector(0 / 0, 0, 0), ang = angle() }, pose_righthand = raw }, 1)
	equal(tracking.peek("hmd"), nil)
	equal(tracking.peek("pose_lefthand"), nil)
	equal(tracking.get("pose_righthand").sequence, 2)
	tracking.update({ hmd = { pos = vector(), ang = angle(math.huge) } }, 1)
	equal(tracking.peek("hmd"), nil)
	tracking.update({ hmd = { pos = {}, ang = {} } }, 1)
	equal(tracking.peek("hmd"), nil)
	tracking.clear()
	equal(tracking.peek("pose_righthand"), nil)
end)

test("origin follows player displacement and recenters horizontal HMD offset", function()
	local env = trackingEnvironment()
	local origin = loadModule("vrmod2/tracking/cl_origin.lua", env)()
	local playerPos, playerYaw = vector(100, 200, 300), 90
	local pl = { GetPos = function() return playerPos end, EyeAngles = function() return angle(0, playerYaw, 0) end }
	origin.reset(pl)
	local pos = origin.transform(vector(1, 0, 2), angle(), 10)
	near(pos.x, 100)
	near(pos.y, 210)
	near(pos.z, 320)
	playerPos = vector(110, 220, 330)
	origin.follow(pl)
	pos = origin.transform(vector(), angle(), 10)
	near(pos.x, 110)
	near(pos.y, 220)
	near(pos.z, 330)
	local ok, err = origin.recenter(pl, nil, 10)
	equal(ok, false)
	equal(err.code, "tracking_unavailable")
	local raw = { pos = vector(2, 3, 1.7), ang = angle(0, 30, 0) }
	equal(origin.recenter(pl, raw, 10), true)
	local worldPos, worldAng = origin.transform(raw.pos, raw.ang, 10)
	near(worldPos.x, 110)
	near(worldPos.y, 220)
	near(worldPos.z, 347)
	near(worldAng.y, 90)
	equal(raw.pos.x, 2)
end)

test("smooth turn pivots around the HMD and preserves room-scale position", function()
	local env = trackingEnvironment()
	local origin = loadModule("vrmod2/tracking/cl_origin.lua", env)()
	local playerPos = vector(100, 200, 10)
	local pl = { GetPos = function() return playerPos end, EyeAngles = function() return angle(0, 20, 0) end }
	origin.reset(pl)
	local rawHead, rawHand = vector(2, 1, 1.7), vector(2, .5, 1.3)
	local headBefore, angleBefore = origin.transform(rawHead, angle(), 38.7)
	local handBefore = origin.transform(rawHand, angle(), 38.7)
	assert(origin.turn(-90, headBefore))
	local headAfter, angleAfter = origin.transform(rawHead, angle(), 38.7)
	local handAfter = origin.transform(rawHand, angle(), 38.7)
	near(headAfter.x, headBefore.x)
	near(headAfter.y, headBefore.y)
	near(headAfter.z, headBefore.z)
	near(angleAfter.y - angleBefore.y, -90)
	local displacement = handBefore - headBefore
	displacement:Rotate(angle(0, -90, 0))
	near(handAfter.x - headAfter.x, displacement.x)
	near(handAfter.y - headAfter.y, displacement.y)
	near(handAfter.z - headAfter.z, displacement.z)
	playerPos = playerPos + vector(10, -5, 2)
	origin.follow(pl)
	local headFollowed = origin.transform(rawHead, angle(), 38.7)
	near(headFollowed.x, headBefore.x + 10)
	near(headFollowed.y, headBefore.y - 5)
	near(headFollowed.z, headBefore.z + 2)
end)

test("rebasing tracking after turning cannot refresh stale sample timestamps", function()
	local env = trackingEnvironment()
	local origin = loadModule("vrmod2/tracking/cl_origin.lua", env)()
	origin.reset({ GetPos = function() return vector() end, EyeAngles = function() return angle() end })
	local tracking = loadModule("vrmod2/tracking/cl_tracking.lua", env)(origin)
	tracking.update({ hmd = { pos = vector(.2, .3, 1.7), ang = angle() } }, 38.7)
	local before = tracking.get("hmd")
	env.now = 10.1
	origin.turn(-30, before.pos)
	tracking.rebase(38.7)
	local after = tracking.get("hmd")
	near(after.pos.x, before.pos.x)
	near(after.pos.y, before.pos.y)
	equal(after.sequence, before.sequence)
	equal(after.sampledAt, before.sampledAt)
	near(after.ang.y, -30)
	env.now = 10.251
	tracking.rebase(38.7)
	equal(tracking.get("hmd"), nil)
	equal(tracking.getRawHmd(), nil)
end)

test("API forwards client operations and returns their complete results", function()
	local createApi = loadModule("vrmod2/sh_api.lua", environment())
	local status, pose, detail = { state = "running" }, {}, {}
	local api = createApi({ release = "test" }, {
		status = function() return status end,
		start = function() return true, detail end,
		stop = function(reason) equal(reason, "requested") return false, detail end,
		probe = function() return true, detail end,
		recenter = function() return false, detail end,
		pose = function(name) equal(name, "hmd") return pose end
	})
	equal(api.GetVersion(), "test")
	equal(api.GetStatus(), status)
	equal(api.IsActive(), true)
	status.state = "starting"
	equal(api.IsActive(), false)
	local ok, result = api.Start()
	equal(ok, true)
	equal(result, detail)
	ok, result = api.Stop()
	equal(ok, false)
	equal(result, detail)
	ok, result = api.Probe()
	equal(ok, true)
	equal(result, detail)
	ok, result = api.Recenter()
	equal(ok, false)
	equal(result, detail)
	equal(api.GetPose("hmd"), pose)
end)

test("server API refuses client operations without native access", function()
	local api = loadModule("vrmod2/sh_api.lua", environment())({}, { status = function() return { state = "ready" } end })

	for _, name in ipairs({ "Start", "Stop", "Probe", "Recenter" }) do
		local ok, err = api[name]()
		equal(ok, false)
		equal(err.code, "client_only")
	end

	equal(api.GetPose("hmd"), nil)
	equal(api.IsActive(), false)
end)

local function loaderEnvironment(server, mutateManifest)
	local env, registry = environment()
	local included, sent, hooks, commands = {}, {}, {}, {}
	env.SERVER, env.CLIENT = server, not server
	env.print = function() end
	env.SysTime = function() return 10 end
	env.ErrorNoHalt = function(message) error(message) end
	env.AddCSLuaFile = function(path) sent[path or "autorun/vrmod2_init.lua"] = true end
	env.net = { Receivers = {}, Receive = function(name, callback) env.net.Receivers[name] = callback end }
	env.util = { AddNetworkString = function() end }
	env.Color, env.Vector = function() return {} end, function() return {} end
	env.CreateClientConVar = function(_, default)
		return { GetFloat = function() return tonumber(default) end, GetBool = function() return default ~= "0" end }
	end
	env.hook = {
		Add = function(event, name, callback) hooks[event .. ":" .. name] = callback end,
		Remove = function(event, name) hooks[event .. ":" .. name] = nil end,
		Run = function() error("unexpected hook dispatch during bootstrap") end
	}
	env.concommand = {
		Add = function(name, callback) commands[name] = callback end,
		Remove = function(name) commands[name] = nil end
	}
	env.include = function(path)
		table.insert(included, path)
		if path == "vrmod2/tests/server_sentinel.lua" then return {} end
		if path == "vrmod2/tests/client_sentinel.lua" then return {} end
		local value = loadModule(path, env)
		if path == "vrmod2/sh_manifest.lua" and mutateManifest then mutateManifest(value) end
		return value
	end
	return env, registry, included, sent, commands
end

for _, server in ipairs({ true, false }) do
	test("manifest loader isolates " .. (server and "server" or "client") .. " includes and performs no native require", function()
		local manifest = loadModule("vrmod2/sh_manifest.lua", environment())
		local env, registry, included, sent, commands = loaderEnvironment(server, function(entries)
			table.insert(entries, { id = "serverSentinel", path = "tests/server_sentinel.lua", realm = "server" })
			table.insert(entries, { id = "clientSentinel", path = "tests/client_sentinel.lua", realm = "client" })
		end)
		loadModule("autorun/vrmod2_init.lua", env)
		local seen = {}
		for _, path in ipairs(included) do seen[path] = (seen[path] or 0) + 1 end

		for _, entry in ipairs(manifest) do
			local shouldInclude = entry.realm == "shared" or entry.realm == (server and "server" or "client")
			equal(seen["vrmod2/" .. entry.path], shouldInclude and 1 or nil)
			equal(sent["vrmod2/" .. entry.path], server and entry.realm ~= "server" or nil)
		end

		equal(seen["vrmod2/tests/server_sentinel.lua"], server and 1 or nil)
		equal(seen["vrmod2/tests/client_sentinel.lua"], not server and 1 or nil)
		equal(sent["vrmod2/tests/server_sentinel.lua"], nil)
		equal(sent["vrmod2/tests/client_sentinel.lua"], server or nil)
		equal(sent["vrmod2/sh_manifest.lua"], server or nil)
		equal(sent["vrmod2/sh_bootstrap.lua"], server or nil)
		equal(registry["vrmod2.native"], nil)
		equal(type(commands.vrmod2_status), "function")
		equal(type(commands.vrmod2_start), server and "nil" or "function")
		equal(env.vrmod.GetStatus().realm, server and "server" or "client")
		equal(env.vrmod.GetStatus().gameplay, not server)
		equal(registry["vrmod2.runtime"].dispose(), true)
		equal(next(env.net.Receivers), nil)
		equal(next(commands), nil)
	end)
end

for _, invalid in ipairs({ "duplicate id", "duplicate path", "unknown realm", "nil definition" }) do
	test("manifest rejects " .. invalid, function()
		local env = loaderEnvironment(true, function(entries)
			local entry = { id = "invalid", path = "tests/server_sentinel.lua", realm = "server" }
			if invalid == "duplicate id" then entry.id = entries[1].id end
			if invalid == "duplicate path" then entry.path = entries[1].path end
			if invalid == "unknown realm" then entry.realm = "menu" end
			if invalid == "nil definition" then entry.path = "tests/nil.lua" end
			table.insert(entries, entry)
		end)
		local originalInclude = env.include
		env.include = function(path)
			if path == "vrmod2/tests/nil.lua" then return nil end
			return originalInclude(path)
		end
		local ok, err = pcall(loadModule, "autorun/vrmod2_init.lua", env)
		equal(ok, false)
		local expected = invalid == "unknown realm" and "Invalid VRMod2 realm"
			or invalid == "nil definition" and "include returned no definition" or "Duplicate VRMod2 manifest entry"
		assert(tostring(err):find(expected, 1, true), tostring(err))
	end)
end

print(tests .. " pipeline tests, " .. failures .. " failures")
if failures > 0 then error("pipeline regression failures: " .. failures, 0) end
