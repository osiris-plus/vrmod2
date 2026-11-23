local prefix = "ValveBiped.Bip01_"
local callbackName = "BuildBonePositions"

local function inspect(pl, count)
	local function bone(name)
		local id = pl:LookupBone(prefix .. name)
		if id and id >= 0 and id < count and pl:GetBoneName(id) == prefix .. name then return id end
	end

	local neck, head = bone("Neck1"), bone("Head1")
	if not neck or not head or pl:GetBoneParent(head) ~= neck then return false end
	local roots = { [neck] = true, [head] = true }
	local arms = {}
	for index, side in ipairs({ "L_", "R_" }) do
		local upper, lower, hand = bone(side .. "UpperArm"), bone(side .. "Forearm"), bone(side .. "Hand")
		if not upper or not lower or not hand or pl:GetBoneParent(lower) ~= upper
			or pl:GetBoneParent(hand) ~= lower then return false end
		arms[index] = { upper, lower, hand }
		roots[upper], roots[lower] = true, true
	end

	local affected = {}
	for id = 0, count - 1 do
		if pl:GetBoneName(id) ~= "__INVALIDBONE__" then
			local parent = id
			for _ = 1, count do
				if roots[parent] then affected[id] = parent break end
				if parent < 0 or parent >= count then break end
				parent = pl:GetBoneParent(parent)
			end
		end
	end
	return { neck = neck, head = head, arms = arms, affected = affected }
end

local function rotation(from, to)
	local axis = from:Cross(to)
	local dot = from:Dot(to)
	if axis:LengthSqr() < 1e-8 then
		if dot >= 0 then return Angle() end
		axis = from:Cross(math.abs(from.z) < .9 and Vector(0, 0, 1) or Vector(0, 1, 0))
	end

	local angle = Angle()
	angle:RotateAroundAxis(axis:GetNormalized(), math.deg(math.acos(math.Clamp(dot, -1, 1))))
	return angle
end

local function rigid(pos, angles)
	local matrix = Matrix()
	matrix:SetAngles(angles)
	matrix:SetTranslation(pos)
	return matrix
end

local function swing(from, to, oldPivot, newPivot)
	local delta = rotation(from:GetNormalized(), to:GetNormalized())
	local negative = -oldPivot
	negative:Rotate(delta)
	return rigid(newPivot + negative, delta)
end

local function solveArm(shoulder, oldElbow, oldWrist, target, pole)
	local first, second = oldElbow - shoulder, oldWrist - oldElbow
	local a, b = first:Length(), second:Length()
	local toward = target - shoulder
	local distance = toward:Length()
	if a < .05 or b < .05 then return end
	local direction = (distance > .001 and toward or first):GetNormalized()
	local reach = math.Clamp(distance, math.abs(a - b) + .001, a + b - .001)
	local bend = pole - direction * pole:Dot(direction)
	if bend:LengthSqr() < .001 then bend = first - direction * first:Dot(direction) end
	if bend:LengthSqr() < .001 then
		bend = direction:Cross(math.abs(direction.z) < .9 and Vector(0, 0, 1) or Vector(0, 1, 0))
	end

	local along = (a * a - b * b + reach * reach) / (2 * reach)
	local height = math.sqrt(math.max(0, a * a - along * along))
	return shoulder + direction * along + bend:GetNormalized() * height, shoulder + direction * reach
end

local function deform(pl, rig, eyesInverse, frame, count)
	local matrices, deltas = {}, {}
	local function read(id)
		if id >= count then return end
		matrices[id] = matrices[id] or pl:GetBoneMatrix(id)
		return matrices[id]
	end

	local neck, head = read(rig.neck), read(rig.head)
	if not neck or not head then return end
	local headPos, neckPos = head:GetTranslation(), neck:GetTranslation()
	local neckDir = headPos - neckPos
	if neckDir:LengthSqr() < .01 then return end
	local desired = rigid(frame[1].pos, frame[1].ang) * eyesInverse
	local lean = desired:GetTranslation() - headPos
	local length = neckDir:Length()
	if lean:LengthSqr() > (.8 * length) ^ 2 then lean = lean:GetNormalized() * (.8 * length) end
	local aim = (neckDir + lean):GetNormalized() * length
	deltas[rig.neck] = swing(neckDir, aim, neckPos, neckPos)
	desired:SetTranslation(neckPos + aim)
	local headInverse = rigid(headPos, head:GetAngles()):GetInverse()
	if not headInverse then return end
	deltas[rig.head] = desired * headInverse

	local renderAngles = pl:GetRenderAngles() or pl:GetAngles()
	local right = Angle(0, renderAngles.y, 0):Right()
	for index, arm in ipairs(rig.arms) do
		local target = frame[index + 1]
		if target then
			local upper, lower, hand = read(arm[1]), read(arm[2]), read(arm[3])
			if upper and lower and hand then
				local shoulder, oldElbow, oldWrist = upper:GetTranslation(), lower:GetTranslation(), hand:GetTranslation()
				local pole = right * (index == 1 and -.65 or .65) + Vector(0, 0, -1)
				local elbow, wrist = solveArm(shoulder, oldElbow, oldWrist, target.pos, pole)
				if elbow then
					deltas[arm[1]] = swing(oldElbow - shoulder, elbow - shoulder, shoulder, shoulder)
					deltas[arm[2]] = swing(oldWrist - oldElbow, wrist - elbow, oldElbow, elbow)
				end
			end
		end
	end

	-- Work from unmodified world matrices; fingers and other children follow their nearest edited ancestor.
	for id, root in pairs(rig.affected) do if deltas[root] then read(id) end end
	for id, matrix in pairs(matrices) do
		local delta = deltas[rig.affected[id]]
		if delta and pl:GetBoneName(id) ~= "__INVALIDBONE__" then pl:SetBoneMatrix(id, delta * matrix) end
	end
	return true
end

local function install(scope, sample)
	local states = {}
	local function detach(pl, state)
		if state.id and IsValid(pl) then
			local callbacks = pl:GetCallbacks(callbackName)
			if callbacks and callbacks[state.id] == state.callback then
				pl:RemoveCallback(callbackName, state.id)
				pl:InvalidateBoneCache()
			end
		end
		states[pl] = nil
	end

	scope.defer("remote avatar callbacks", function()
		for pl, state in pairs(states) do detach(pl, state) end
	end)

	local function sync(visible)
		for pl, state in pairs(states) do
			if not visible[pl] or pl:GetModel() ~= state.model or pl:GetBoneCount() ~= state.count then detach(pl, state) end
		end

		for pl in pairs(visible) do
			local state = states[pl]
			if not state then
				local count = pl:GetBoneCount()
				if count > 0 then
					state = { model = pl:GetModel(), count = count, rig = inspect(pl, count) }
					states[pl] = state
				end
			end

			if state and state.rig then
				if not state.eyesInverse then
					local attachment = pl:LookupAttachment("eyes")
					local eyes = attachment > 0 and pl:GetAttachment(attachment)
					local head = pl:GetBoneMatrix(state.rig.head)
					if eyes and head then
						local pos, angles = WorldToLocal(eyes.Pos, eyes.Ang, head:GetTranslation(), head:GetAngles())
						if pos:LengthSqr() <= 16 ^ 2 then state.eyesInverse = rigid(pos, angles):GetInverse() end
					end
				end

				if state.eyesInverse then
					local callbacks = pl:GetCallbacks(callbackName)
					if not state.id or not callbacks or callbacks[state.id] ~= state.callback then
						state.applied = false
						state.callback = function(ent, boneCount)
							if ent:GetModel() ~= state.model or ent:GetBoneCount() ~= state.count then return end
							local frame = sample(ent, SysTime())
							state.applied = frame and deform(ent, state.rig, state.eyesInverse, frame, boneCount) or false
						end
						state.id = pl:AddCallback(callbackName, state.callback)
						if state.id then pl:InvalidateBoneCache() end
					end
				end
			end
		end
	end

	return sync, function(pl)
		local state = states[pl]
		return state and state.applied == true
	end
end

return install
