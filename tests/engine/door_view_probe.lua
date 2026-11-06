-- Controlled offscreen door-list comparison. No native calls, player movement,
-- NoDraw changes or forced draws outside the engine's RenderOverride callback.
return function(info, hmd, scale, ids)
	assert(CLIENT and vrmod and not vrmod.IsActive(), "Stop VR before this diagnostic")
	assert(GetConVar("gmod_mcore_test"):GetInt() == 0, "Threaded rendering must be disabled")
	local function definition(path)
		local chunk = CompileString(assert(file.Read("addons/vrmod2/lua/" .. path, "MOD")), path, false)
		assert(type(chunk) == "function", tostring(chunk))
		return chunk()
	end

	local scope = definition("vrmod2/core/sh_scope.lua")()
	local ok, display = definition("vrmod2/render/sh_projection.lua")(info, true, 1)
	assert(ok, display and display.message)
	local target = GetRenderTarget("vrmod2_door_view_probe", 512, 512)
	local center = Vector()
	local current, camera, pushed, anyCallbacks

	timer.Simple(5, function() scope.close() end)

	for _, id in ipairs(ids) do
		local ent = Entity(id)
		assert(IsValid(ent), "Missing door: " .. tostring(id))
		center = center + ent:WorldSpaceCenter() / #ids
		local previous = ent.RenderOverride
		local function override(self, flags)
			if current then anyCallbacks[self:EntIndex()] = (anyCallbacks[self:EntIndex()] or 0) + 1 end
			local activeTarget = render.GetRenderTarget()
			if current and activeTarget and activeTarget:GetName() == target:GetName()
				and render.GetViewSetup(true).origin:DistToSqr(camera) < .01 then
				current[self:EntIndex()] = (current[self:EntIndex()] or 0) + 1
			end

			if previous then return previous(self, flags) end
			self:DrawModel(flags)
		end

		scope.defer("door " .. id, function()
			if IsValid(ent) and ent.RenderOverride == override then ent.RenderOverride = previous end
		end)
		ent.RenderOverride = override
	end

	local direction = (center - hmd.pos):Angle()
	scope.defer("hook", function() hook.Remove("RenderScene", "vrmod2.door_view_probe") end)
	hook.Add("RenderScene", "vrmod2.door_view_probe", function()
		hook.Remove("RenderScene", "vrmod2.door_view_probe")
		local success, err = xpcall(function()
			render.PushRenderTarget(target)
			pushed = true

			for eyeIndex, eye in ipairs(display.eyes) do
				for _, yaw in ipairs({ -15, 0, 15 }) do
					local angles = Angle(direction.p, direction.y + yaw, 0)
					camera = LocalToWorld(Vector(eye.offset[1], eye.offset[2], eye.offset[3]) * scale, Angle(), hmd.pos, angles)

					for _, mode in ipairs({
						{ name = "offcenter", crop = true, id = VIEW_MAIN },
						{ name = "symmetric", crop = false, id = VIEW_MAIN },
						{ name = "offcenter_monitor", crop = true, id = VIEW_MONITOR },
						{ name = "symmetric_monitor", crop = false, id = VIEW_MONITOR }
					}) do
						current = {}
						anyCallbacks = {}
						render.Clear(0, 0, 0, 255, true, true)
						render.RenderView({
							origin = camera, angles = angles, fov = eye.fov, aspect = eye.aspect,
							x = 0, y = 0, w = 512, h = 512, znear = 3, zfar = 32768,
							viewid = mode.id, drawhud = false, drawviewmodel = false,
							drawmonitors = false, dopostprocess = false, bloomtone = false,
							offcenter = mode.crop and {
								left = eye.window.left * 512, right = eye.window.right * 512,
								top = eye.window.top * 512, bottom = eye.window.bottom * 512
							} or nil
						})
						print("[VRMod2 door view] " .. util.TableToJSON({ eye = eyeIndex, yaw = yaw, mode = mode.name, draws = current, callbacks = anyCallbacks }))
					end
				end
			end
		end, debug.traceback)

		current = nil
		if pushed then render.PopRenderTarget() end
		scope.close()
		if not success then ErrorNoHalt("[VRMod2 door view] " .. tostring(err) .. "\n") end
	end)
end
