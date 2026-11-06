-- Explicit engine-only offscreen projection diagnostic. No native VR calls.
assert(CLIENT and vrmod and not vrmod.IsActive(), "Stop VR before testing projection")
local target = GetRenderTarget("vrmod2_projection_probe_atlas", 1024, 512)
local position = LocalPlayer():EyePos()
local angles = Angle(0, 0, 0)
local phase, captured, sampleUV
local pushed = false
local results = {}
-- ToScreen uses the desktop projection size; ScrW/ScrH inside RenderView report
-- the current RT size instead. Normalize against the captured desktop values.
local screenWidth, screenHeight = ScrW(), ScrH()
local projectionChunk = CompileString(file.Read("addons/vrmod2/lua/vrmod2/render/sh_projection.lua", "MOD"), "vrmod2_probe_projection", false)
assert(type(projectionChunk) == "function", tostring(projectionChunk))
local matrix = { { 1, 0, .2, 0 }, { 0, 1, .1, 0 }, { 0, 0, -1, -2 } }
local transform = { { 1, 0, 0, 0 }, { 0, 1, 0, 0 }, { 0, 0, 1, 0 } }
local projected, display = projectionChunk()({
	RecommendedWidth = 512, RecommendedHeight = 512,
	ProjectionLeft = matrix, ProjectionRight = matrix,
	TransformLeft = transform, TransformRight = transform
}, true, 1)
assert(projected, display and display.message)
local uv = display.eyes[1].uv

hook.Add("PostDrawOpaqueRenderables", "vrmod2.test_projection", function(_, skybox, skybox3D)
	if not phase or captured or skybox or skybox3D then return end
	if render.GetViewSetup(true).origin:DistToSqr(position) > .01 then return end
	captured = true
	local center = position + angles:Forward() * 100
	local samples = {}

	for name, point in pairs({
		center = center,
		right = center + angles:Right() * 100,
		up = center + angles:Up() * 100
	}) do
		local screen = point:ToScreen()

		if sampleUV then
			screen.x = (screen.x / screenWidth - sampleUV[1]) / (sampleUV[3] - sampleUV[1]) * screenWidth
			screen.y = (screen.y / screenHeight - sampleUV[2]) / (sampleUV[4] - sampleUV[2]) * screenHeight
		end

		samples[name] = { x = screen.x, y = screen.y }
	end

	print("[VRMod2 projection probe] " .. phase .. " " .. util.TableToJSON(samples))
	results[phase] = samples
end)

hook.Add("RenderScene", "vrmod2.test_projection", function()
	hook.Remove("RenderScene", "vrmod2.test_projection")
	local ok, err = xpcall(function()
		render.PushRenderTarget(target)
		pushed = true

		for _, mode in ipairs({
			{ name = "symmetric" },
			{ name = "pixels_identity", offcenter = { left = 0, right = 512, top = 0, bottom = 512 } },
			{ name = "symmetric_atlas", x = 512 },
			{ name = "vrmod_window", fov = display.eyes[1].fov, aspect = display.eyes[1].aspect,
				uv = { uv[1] * 2, uv[2], uv[3] * 2, uv[4] } },
			{ name = "vrmod_window_atlas", x = 512, fov = display.eyes[1].fov, aspect = display.eyes[1].aspect,
				uv = { uv[1] * 2, uv[2], uv[3] * 2, uv[4] } }
		}) do
			phase, captured, sampleUV = mode.name, false, mode.uv
			render.Clear(0, 0, 0, 255, true, true)
			render.RenderView({
				origin = position, angles = angles,
				x = mode.x or 0, y = 0, w = 512, h = 512, fov = mode.fov or 90, aspect = mode.aspect or 1,
				drawhud = false, drawviewmodel = false, drawmonitors = false,
				dopostprocess = false, bloomtone = false, offcenter = mode.offcenter
			})
			if not captured then print("[VRMod2 projection probe] no opaque sample: " .. mode.name) end
		end

		local baseline, identity, shifted = results.symmetric, results.pixels_identity, results.vrmod_window
		assert(baseline and identity and shifted, "Incomplete engine projection samples")

		for _, name in ipairs({ "center", "right", "up" }) do
			assert(math.abs(baseline[name].x - identity[name].x) < .05, "Offcenter identity changed horizontal projection")
			assert(math.abs(baseline[name].y - identity[name].y) < .05, "Offcenter identity flipped vertical projection")
		end

		local halfX = baseline.right.x - baseline.center.x
		local halfY = baseline.center.y - baseline.up.y
		assert(math.abs(shifted.center.x - (baseline.center.x - .2 * halfX)) < .05, "Wrong horizontal offset sign")
		assert(math.abs(shifted.center.y - (baseline.center.y + .1 * halfY)) < .05, "Wrong vertical offset sign")
		assert(math.abs(shifted.up.y - (baseline.up.y + .1 * halfY)) < .05, "Vertical image was flipped")
		local atlasBase, atlasShift = results.symmetric_atlas, results.vrmod_window_atlas
		assert(atlasBase and atlasShift, "Missing right-eye viewport samples")

		for _, name in ipairs({ "center", "right", "up" }) do
			assert(math.abs((atlasShift[name].x - atlasBase[name].x) - (shifted[name].x - baseline[name].x)) < .05,
				"Right viewport changed horizontal optical projection")
			assert(math.abs((atlasShift[name].y - atlasBase[name].y) - (shifted[name].y - baseline[name].y)) < .05,
				"Right viewport changed vertical optical projection")
		end

		print("[VRMod2 projection probe] PASS: symmetric rendering plus UV crop matches OpenVR optical-axis shift")
		print("[VRMod2 projection probe] PASS: right atlas viewport preserves the same optical crop")
	end, debug.traceback)

	phase = nil
	if pushed then render.PopRenderTarget() end
	hook.Remove("PostDrawOpaqueRenderables", "vrmod2.test_projection")
	if not ok then ErrorNoHalt("[VRMod2 projection probe] " .. tostring(err) .. "\n") end
end)
