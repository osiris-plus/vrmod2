-- Explicit offscreen diagnostic: does not initialize VR or submit to the HMD.
assert(CLIENT and vrmod and not vrmod.IsActive(), "Stop VR before running this diagnostic")
local target = GetRenderTarget("vrmod2_stereo_isolation", 1024, 512)
local position = LocalPlayer():EyePos()
local angles = Angle(0, LocalPlayer():EyeAngles().y, 0)
local pushed = false
local postprocessCalls = 0

local function captureLeft()
	render.CapturePixels()
	local samples = {}

	for row = 1, 5 do
		for column = 1, 5 do
			local red, green, blue = render.ReadPixel(column * 80, row * 80)
			table.insert(samples, { red, green, blue })
		end
	end

	return samples
end

hook.Add("RenderScreenspaceEffects", "vrmod2.test_stereo_effects", function()
	if render.GetRenderTarget() == target then postprocessCalls = postprocessCalls + 1 end
end)

hook.Add("RenderScene", "vrmod2.test_stereo_isolation", function()
	hook.Remove("RenderScene", "vrmod2.test_stereo_isolation")
	local ok, err = xpcall(function()
		for _, mode in ipairs({
			{ name = "inherited", postprocess = nil, scissor = false },
			{ name = "no_postprocess", postprocess = false, scissor = false },
			{ name = "scissor", postprocess = nil, scissor = true },
			{ name = "scissor_no_postprocess", postprocess = false, scissor = true }
		}) do
			postprocessCalls = 0
			render.PushRenderTarget(target)
			pushed = true
			render.Clear(32, 16, 64, 255, true, true)

			local function drawEye(x)
				if mode.scissor then render.SetScissorRect(x, 0, x + 512, 512, true) end
				render.RenderView({
					origin = position,
					angles = angles,
					x = x, y = 0, w = 512, h = 512,
					fov = 90, aspect = 1,
					drawhud = false, drawviewmodel = false, drawmonitors = false,
					dopostprocess = mode.postprocess
				})
				if mode.scissor then render.SetScissorRect(0, 0, 0, 0, false) end
			end

			drawEye(0)
			local before = captureLeft()
			drawEye(512)
			local after = captureLeft()
			local changed, maxDelta = 0, 0

			for sampleId, sample in ipairs(before) do
				local delta = math.abs(sample[1] - after[sampleId][1])
					+ math.abs(sample[2] - after[sampleId][2]) + math.abs(sample[3] - after[sampleId][3])
				if delta > 0 then changed = changed + 1 end
				maxDelta = math.max(maxDelta, delta)
			end

			render.PopRenderTarget()
			pushed = false
			print("[VRMod2 isolation] " .. util.TableToJSON({
				mode = mode.name, leftSamplesChangedByRightEye = changed,
				maxDelta = maxDelta, postprocessCalls = postprocessCalls
			}))
		end
	end, debug.traceback)

	render.SetScissorRect(0, 0, 0, 0, false)
	if pushed then render.PopRenderTarget() end
	hook.Remove("RenderScreenspaceEffects", "vrmod2.test_stereo_effects")
	if not ok then ErrorNoHalt("[VRMod2 isolation] " .. tostring(err) .. "\n") end
end)
