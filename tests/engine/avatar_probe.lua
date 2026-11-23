-- Synthetic poses on a temporary model, not a multiplayer or hardware test.
local path = "addons/vrmod2/lua/vrmod2/avatar/cl_avatar.lua"
local avatar = CompileString(assert(file.Read(path, "MOD")), "vrmod2_avatar_probe", true)()
local pl = ClientsideModel("models/player/group01/female_03.mdl")
assert(IsValid(pl))
pl:SetNoDraw(true)
local cleanup

local ok, err = xpcall(function()
	pl:SetPos(LocalPlayer():GetPos())
	pl:ResetSequence(pl:LookupSequence("idle_all_01"))
	pl:SetupBones()
	local function bone(name)
		return assert(pl:GetBoneMatrix(assert(pl:LookupBone("ValveBiped.Bip01_" .. name))))
	end
	local function pos(name) return bone(name):GetTranslation() end
	local function length(a, b) return pos(a):Distance(pos(b)) end
	local upper, lower, hand = "L_UpperArm", "L_Forearm", "L_Hand"
	local a, b, neck = length(upper, lower), length(lower, hand), length("Neck1", "Head1")
	local target = pos(upper) + Vector(9, 5, -7)
	local eyes = assert(pl:GetAttachment(pl:LookupAttachment("eyes")))
	local _, eyesLocal = WorldToLocal(eyes.Pos, eyes.Ang, pos("Head1"), bone("Head1"):GetAngles())
	local desired = Angle(5, 30, 10)
	local unrelated = function() end
	local unrelatedID = pl:AddCallback("BuildBonePositions", unrelated)
	local sync, has = avatar({ defer = function(_, fn) cleanup = fn end }, function()
		return { { pos = eyes.Pos + Vector(2, 0, 0), ang = desired }, { pos = target, ang = Angle() } }
	end)
	local visible = { [pl] = true }
	sync(visible)
	pl:SetupBones()
	assert(has(pl), "Owned bone callback did not apply")
	local errorDistance = pos(hand):Distance(target)
	assert(errorDistance < .1, "Wrist targeting error: " .. errorDistance)
	assert(math.abs(length(upper, lower) - a) < .1 and math.abs(length(lower, hand) - b) < .1)
	assert(math.abs(length("Neck1", "Head1") - neck) < .1)
	local _, eyeAngle = LocalToWorld(Vector(), eyesLocal, pos("Head1"), bone("Head1"):GetAngles())
	assert(eyeAngle:Forward():Dot(desired:Forward()) > .999)
	assert(eyeAngle:Up():Dot(desired:Up()) > .999)
	sync({})
	assert(not has(pl))
	local callbacks = assert(pl:GetCallbacks("BuildBonePositions"))
	assert(callbacks[unrelatedID] == unrelated and table.Count(callbacks) == 1)
	sync(visible)
	target = pos(upper) + Vector(100, 0, 0)
	pl:SetupBones()
	assert(has(pl))
	assert(math.abs(length(upper, hand) - (a + b)) < .1)
	assert(math.abs(length(upper, lower) - a) < .1 and math.abs(length(lower, hand) - b) < .1)
	cleanup()
	assert(not has(pl) and table.Count(pl:GetCallbacks("BuildBonePositions")) == 1)
	print("[VRMod2 avatar probe] PASS: wrist error", errorDistance, "arm/neck lengths, head orientation, reattach and owned cleanup")
end, debug.traceback)

if cleanup then cleanup() end
pl:Remove()
assert(ok, err)
