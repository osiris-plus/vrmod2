return function(backend, project, config, tracking, updateFrame, onFault, isCurrent, updateScene)
	local renderer = {}
	local registry = debug.getregistry()
	local ledger = rawget(registry, "vrmod2.textures") or { used = 0, poisoned = false }
	rawset(registry, "vrmod2.textures", ledger)
	-- One namespace per client Lua lifetime; reloads retain it. A new realm must
	-- not accidentally look up an older engine-cached RT with a reused name.
	ledger.namespace = ledger.namespace or string.gsub(tostring(SysTime()), "[^%w]", "_")
	local target, material, display
	local rendering, inside, pushed = false, false, false
	local frames, eyePasses, lastFrameMs = 0, 0, 0
	local lastEngineFrame = -1
	local missingSince
	local scale
	local multicore, multicorePending, multicoreDeadline
	local mirror2D = false

	function renderer.preflight()
		if ledger.poisoned then
			return false, { code = "native_restart_required", message = "Texture interception failed; restart Garry's Mod before retrying" }
		end

		if ledger.used >= 4 then
			return false, { code = "texture_budget_exhausted", message = "Legacy module used all 4 fresh render targets; restart Garry's Mod" }
		end

		return true
	end

	function renderer.prepare(scope)
		-- Nested stereo RenderView is not safe with GMod's experimental threaded
		-- renderer (Catse disables this too). Commands may apply on a later frame.
		multicore = GetConVar("gmod_mcore_test")
		multicorePending = multicore and multicore:GetBool() or false

		if multicorePending then
			local original = multicore:GetString()
			scope.defer("threaded renderer setting", function()
				local current = multicore:GetString()

				if current == "0" or (multicorePending and current == original) then
					RunConsoleCommand("gmod_mcore_test", original)
				end
			end)
			RunConsoleCommand("gmod_mcore_test", "0")
		end

		local ok, info = backend.getDisplay()
		if not ok then return false, info end
		local limits = {
			width = math.min(16384, render.MaxTextureWidth()),
			height = math.min(8192, render.MaxTextureHeight()),
			pixels = config.pixelBudget:GetFloat() * 1000000
		}
		ok, display = project(info, system.IsWindows(), config.resolution:GetFloat(), limits)
		if not ok then return false, display end

		ok, info = renderer.preflight()
		if not ok then return false, info end
		scale = config.scale:GetFloat()
		ledger.used = ledger.used + 1
		local name = "vrmod2_stereo_" .. ledger.namespace .. "_" .. ledger.used
		-- Mark unsafe until Finish succeeds: legacy Shutdown cannot cancel an armed hook.
		ledger.poisoned = true
		ok, target = backend.shareTexture(function()
			-- Match GetRenderTarget's format/flags without power-of-two resizing.
			return GetRenderTargetEx(name, display.width, display.height, RT_SIZE_LITERAL,
				MATERIAL_RT_DEPTH_SEPARATE, 258, 0, IMAGE_FORMAT_BGRA8888)
		end)
		if not ok then return false, target end
		ledger.poisoned = false
		scope.defer("renderer resources", function()
			target, material, display = nil, nil, nil
			-- An active frame owns its RT stack until it unwinds after Stop.
			rendering = false
		end)

		-- Source may round RT dimensions; viewports must match the actual allocation.
		display.width, display.height = target:Width(), target:Height()
		if display.width % 2 ~= 0 then return false, { code = "texture_size_invalid", message = "Stereo atlas width must be even" } end
		if display.width > limits.width or display.height > limits.height or display.width * display.height > limits.pixels then
			return false, { code = "texture_size_invalid", message = "Allocated stereo atlas exceeds its render budget" }
		end
		display.eyes[2].x = display.width / 2

		for _, eye in ipairs(display.eyes) do
			if (eye.uv[3] - eye.uv[1]) * display.width < 1 or (eye.uv[4] - eye.uv[2]) * display.height < 1 then
				return false, { code = "texture_crop_invalid", message = "Eye crop must contain at least one pixel per axis" }
			end
		end

		ok, info = backend.setBounds(display.bounds)
		if not ok then return false, info end
		material = CreateMaterial(name .. "_mirror", "UnlitGeneric", {
			["$basetexture"] = target:GetName(),
			["$ignorez"] = "1",
			["$nofog"] = "1"
		})
		render.PushRenderTarget(target)
		render.Clear(0, 0, 0, 255, true, true)
		render.PopRenderTarget()
		frames, eyePasses, lastEngineFrame, missingSince = 0, 0, -1, nil
		return true
	end

	local function drawStereo(generation)
		if not isCurrent(generation) then return end
		local hmd = tracking.peek("hmd")

		if hmd and updateScene then
			updateScene(hmd.pos, hmd.ang, display.eyes[1].fov)
			if not isCurrent(generation) then return end
		end

		render.PushRenderTarget(target)
		pushed = true
		render.Clear(0, 0, 0, 255, true, true)

		-- Window focus gates input, not the headset display. Otherwise switching to
		-- SteamVR/the editor blanks both eyes despite valid tracking.
		if hmd then
			rendering = true

			for _, eye in ipairs(display.eyes) do
				if not isCurrent(generation) then break end
				local offset = Vector(eye.offset[1], eye.offset[2], eye.offset[3]) * scale
				local pos = LocalToWorld(offset, Angle(), hmd.pos, hmd.ang)
				render.RenderView({
					origin = pos,
					angles = hmd.ang,
					x = eye.x,
					y = 0,
					w = display.width / 2,
					h = display.height,
					fov = eye.fov,
					aspect = eye.aspect,
					znear = config.nearZ:GetFloat(),
					zfar = 32768,
					drawhud = false,
					drawviewmodel = false,
					drawmonitors = false,
					dopostprocess = false,
					bloomtone = false
				})
				eyePasses = eyePasses + 1
			end

			rendering = false
		end

		render.PopRenderTarget()
		pushed = false
	end

	local function drawDesktop()
		render.Clear(0, 0, 0, 255, true, true)
		if not material or not config.mirror:GetBool() then return end

		cam.Start2D()
		mirror2D = true
		surface.SetDrawColor(255, 255, 255, 255)
		surface.SetMaterial(material)
		local uv = display.eyes[1].uv
		surface.DrawTexturedRectUV(0, 0, ScrW(), ScrH(), uv[1], uv[2], uv[3], uv[4])
		cam.End2D()
		mirror2D = false
	end

	local function drawMarkers(_, skybox, skybox3D)
		if not rendering or skybox or skybox3D or not config.markers:GetBool() then return end

		for _, name in ipairs({ "pose_lefthand", "pose_righthand" }) do
			local pose = tracking.peek(name)

			if pose then
				render.DrawWireframeSphere(pose.pos, 1.5, 6, 6, Color(70, 220, 240), true)
				render.DrawLine(pose.pos, pose.pos + pose.ang:Forward() * 8, Color(240, 200, 90), true)
			end
		end
	end

	function renderer.install(scope, generation)
		multicoreDeadline = SysTime() + 2
		scope.defer("render hooks", function()
			hook.Remove("RenderScene", "vrmod2.stereo")
			hook.Remove("PostDrawTranslucentRenderables", "vrmod2.controllers")
		end)
		hook.Add("PostDrawTranslucentRenderables", "vrmod2.controllers", drawMarkers)
		hook.Add("RenderScene", "vrmod2.stereo", function()
			if inside or not isCurrent(generation) then return end
			if render.GetRenderTarget() ~= nil then return end
			local engineFrame = FrameNumber()
			if engineFrame == lastEngineFrame then return true end
			lastEngineFrame = engineFrame
			inside = true
			local began = SysTime()
			local ok, err = xpcall(function()
				if multicore and multicore:GetBool() then
					if SysTime() > multicoreDeadline then error("gmod_mcore_test must be 0 during stereo rendering") end
					drawDesktop()
					return
				end

				multicorePending = false
				-- Keep the legacy compositor cadence: submit previous frame, wait, render.
				local submitted, submitError = backend.submit()
				if not submitted then error(submitError.message) end
				local updated, updateError = updateFrame()
				if not updated then error(updateError.message) end
				if not isCurrent(generation) then return end

				if tracking.peek("hmd") then
					missingSince = nil
				else
					missingSince = missingSince or SysTime()
					if SysTime() - missingSince > 5 then error("Head tracking unavailable for 5 seconds") end
				end

				drawStereo(generation)
				if isCurrent(generation) then drawDesktop() end
			end, debug.traceback)

			if mirror2D then
				cam.End2D()
				mirror2D = false
			end

			if pushed then
				render.PopRenderTarget()
				pushed = false
			end

			rendering, inside = false, false

			if not ok then
				if isCurrent(generation) then onFault({ code = "frame_failed", message = tostring(err) }) end
				return
			end

			if not isCurrent(generation) then return end
			frames = frames + 1
			lastFrameMs = (SysTime() - began) * 1000
			-- Own the outer scene: do not render a third desktop world view after VR.
			return true
		end)
		return true
	end

	function renderer.isBusy()
		return inside
	end

	function renderer.status()
		local bounds
		local eyeSamples

		if display then
			bounds = {}
			for index, value in ipairs(display.bounds) do bounds[index] = value end
			eyeSamples = {}

			for _, eye in ipairs(display.eyes) do
				table.insert(eyeSamples, {
					width = math.floor((eye.uv[3] - eye.uv[1]) * display.width),
					height = math.floor((eye.uv[4] - eye.uv[2]) * display.height)
				})
			end
		end

		return {
			frames = frames,
			eyePasses = eyePasses,
			lastFrameMs = lastFrameMs,
			textureAttempts = ledger.used,
			textureLimit = 4,
			restartRequired = ledger.poisoned,
			threadedRendering = multicore and multicore:GetBool() or false,
			projection = "symmetric-crop",
			resolution = display and display.resolution,
			resolutionLimited = display and display.limited,
			colorMiB = display and display.width * display.height * 4 / 1048576,
			recommendedWidth = display and display.recommendedWidth,
			recommendedHeight = display and display.recommendedHeight,
			eyeSamples = eyeSamples,
			submitBounds = bounds,
			width = display and display.width,
			height = display and display.height
		}
	end

	return renderer
end
