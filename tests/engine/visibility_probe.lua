-- Explicit offscreen A/B/A diagnostic; no native VR calls or cvar changes.
-- Compares historical unbounded/bounded offcenter paths, not production 0.2.2.
-- Caller supplies a captured display, HMD pose and scale, and must stop VR and
-- apply gmod_mcore_test=0 before invoking. No player transforms are changed.
return function(info, hmd, scale, captureImages)
	assert(CLIENT and vrmod and not vrmod.IsActive(), "Stop VR before testing visibility")
	assert(GetConVar("gmod_mcore_test"):GetInt() == 0, "Disable threaded rendering for this diagnostic")
	local source = assert(file.Read("addons/vrmod2/lua/vrmod2/render/sh_projection.lua", "MOD"))
	local chunk = CompileString(source, "vrmod2_visibility_projection", false)
	assert(type(chunk) == "function", tostring(chunk))
	local ok, display = chunk()(info, system.IsWindows(), 1)
	assert(ok, display and display.message)
	local target = GetRenderTarget("vrmod2_visibility_probe", 512, 512)
	local pushed = false
	local imagePrefix = "vrmod2_visibility_" .. string.gsub(tostring(SysTime()), "[^%w]", "_")

	local function saveImage(suffix)
		local data = render.Capture({ format = "png", x = 0, y = 0, w = 512, h = 512, alpha = false })
		assert(data, "Offscreen capture unavailable")
		file.Write(imagePrefix .. suffix .. ".png", data)
		print("[VRMod2 visibility probe] image: data/" .. imagePrefix .. suffix .. ".png")
	end

	local function capture(view)
		render.Clear(0, 0, 0, 255, true, true)
		render.RenderView(view)
		render.CapturePixels()
		local samples = {}

		for row = 0, 31 do
			for column = 0, 31 do
				local red, green, blue = render.ReadPixel(column * 16 + 8, row * 16 + 8)
				table.insert(samples, red * 65536 + green * 256 + blue)
			end
		end

		return samples
	end

	local function differences(left, right)
		local count = 0

		for index, value in ipairs(left) do
			local other = right[index]
			local delta = math.abs(math.floor(value / 65536) - math.floor(other / 65536))
				+ math.abs(math.floor(value / 256) % 256 - math.floor(other / 256) % 256)
				+ math.abs(value % 256 - other % 256)
			if delta > 12 then count = count + 1 end
		end

		return count
	end

	hook.Add("RenderScene", "vrmod2.test_visibility", function()
		hook.Remove("RenderScene", "vrmod2.test_visibility")
		local success, err = xpcall(function()
			render.PushRenderTarget(target)
			pushed = true

			for eyeIndex, name in ipairs({ "Left", "Right" }) do
				local eye = display.eyes[eyeIndex]
				local matrix = info["Projection" .. name]

				for _, yaw in ipairs({ -30, 0, 30 }) do
					local angles = Angle(hmd.ang.p, hmd.ang.y + yaw, hmd.ang.r)
					local origin = LocalToWorld(Vector(eye.offset[1], eye.offset[2], eye.offset[3]) * scale,
						Angle(), hmd.pos, angles)
					local view = {
						origin = origin, angles = angles, x = 0, y = 0, w = 512, h = 512,
						znear = GetConVar("vrmod2_nearz"):GetFloat(), zfar = 32768,
						drawhud = false, drawviewmodel = false, drawmonitors = false,
						dopostprocess = false, bloomtone = false
					}
					local function oldProjection()
						view.fov = math.deg(2 * math.atan(1 / matrix[1][1]))
						view.aspect = matrix[2][2] / matrix[1][1]
						view.offcenter = {
							left = matrix[1][3] * 256, right = (1 + matrix[1][3] * .5) * 512,
							top = matrix[2][3] * 256, bottom = (1 + matrix[2][3] * .5) * 512
						}
						return capture(view)
					end

					local before = oldProjection()
					if captureImages and eyeIndex == 2 and yaw == -30 then saveImage("_old") end
					view.fov, view.aspect = eye.fov, eye.aspect
					view.offcenter = {
						left = eye.window.left * 512, right = eye.window.right * 512,
						top = eye.window.top * 512, bottom = eye.window.bottom * 512
					}
					local envelope = capture(view)
					if captureImages and eyeIndex == 2 and yaw == -30 then saveImage("_envelope") end
					local after = oldProjection()
					print("[VRMod2 visibility probe] " .. util.TableToJSON({
						eye = name, yaw = yaw, samples = #before,
						oldVsEnvelope = differences(before, envelope), oldVsOld = differences(before, after)
					}))
				end
			end
		end, debug.traceback)

		if pushed then render.PopRenderTarget() end
		if not success then ErrorNoHalt("[VRMod2 visibility probe] " .. tostring(err) .. "\n") end
	end)
end
