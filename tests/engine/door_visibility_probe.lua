-- Temporary draw-list observation only. Never draws a door outside the engine's
-- own RenderOverride callback, never changes NoDraw, and restores owned overrides.
return function(ids, label, duration)
	assert(CLIENT and vrmod and vrmod.IsActive(), "VR must be running for this diagnostic")
	local scopeChunk = CompileString(file.Read("addons/vrmod2/lua/vrmod2/core/sh_scope.lua", "MOD"), "vrmod2_door_probe_scope", false)
	assert(type(scopeChunk) == "function", tostring(scopeChunk))
	local scope = scopeChunk()()
	local frames, targets = {}, {}
	local screenWidth, screenHeight = ScrW(), ScrH()
	local finished = false

	local function record()
		local target = render.GetRenderTarget()
		if not target or not string.find(target:GetName(), "vrmod2_stereo_", 1, true) then return end
		local view = render.GetViewSetup(true)
		if view.width ~= target:Width() / 2 or view.height ~= target:Height() then return end
		if view.x ~= 0 and view.x ~= view.width then return end
		local key = FrameNumber() .. ":" .. view.x
		if frames[key] then return frames[key] end
		local frame = { x = view.x, yaw = view.angles.y, draws = {}, eligible = {}, mainYaw = render.GetViewSetup().angles.y }
		frames[key] = frame

		for _, ent in ipairs(targets) do
			if IsValid(ent) then
				local center = ent:WorldSpaceCenter()
				local screen = center:ToScreen()
				local tr = util.TraceLine({ start = view.origin, endpos = center, filter = LocalPlayer(), mask = MASK_VISIBLE })
				frame.eligible[ent:EntIndex()] = screen.visible and screen.x >= 0 and screen.x <= screenWidth
					and screen.y >= 0 and screen.y <= screenHeight and (not tr.Hit or tr.Entity == ent)
			end
		end

		return frame
	end

	local function finish()
		if finished then return end
		finished = true
		scope.close()
		local totals = {}

		for _, frame in pairs(frames) do
			for _, id in ipairs(ids) do
				if frame.eligible[id] then
					local key = id .. ":" .. (frame.x == 0 and "left" or "right")
					local item = totals[key] or { eligible = 0, drawn = 0, maxMainYawDifference = 0 }
					totals[key] = item
					item.eligible = item.eligible + 1
					if frame.draws[id] then item.drawn = item.drawn + 1 end
					item.maxMainYawDifference = math.max(item.maxMainYawDifference, math.abs(math.AngleDifference(frame.yaw, frame.mainYaw)))
				end
			end
		end

		print("[VRMod2 door probe] " .. tostring(label) .. " " .. util.TableToJSON(totals))
	end

	-- Install the watchdog before touching entities so partial setup also cleans up.
	timer.Simple(duration or 3, finish)

	for _, id in ipairs(ids) do
		local ent = Entity(id)
		assert(IsValid(ent), "Missing door: " .. tostring(id))
		table.insert(targets, ent)
		local previous = ent.RenderOverride
		local function override(self, flags)
			local frame = record()
			if frame then frame.draws[self:EntIndex()] = true end
			if previous then return previous(self, flags) end
			self:DrawModel(flags)
		end

		scope.defer("door override " .. id, function()
			if IsValid(ent) and ent.RenderOverride == override then ent.RenderOverride = previous end
		end)
		ent.RenderOverride = override
	end

	scope.defer("opaque observer", function() hook.Remove("PreDrawOpaqueRenderables", "vrmod2.door_probe") end)
	hook.Add("PreDrawOpaqueRenderables", "vrmod2.door_probe", function(_, sky, sky3D)
		if not sky and not sky3D then record() end
	end)
	return finish
end
