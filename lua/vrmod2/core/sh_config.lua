return function()
	if SERVER then return {} end

	return {
		scale = CreateClientConVar("vrmod2_scale", "38.7", true, false, "Source units per runtime metre (next start)", 10, 100),
		resolution = CreateClientConVar("vrmod2_resolution", "1", true, false, "Recommended render size multiplier (next start)", .25, 1.5),
		nearZ = CreateClientConVar("vrmod2_nearz", "3", true, false, "VR near clipping distance", 1, 10),
		mirror = CreateClientConVar("vrmod2_mirror", "1", true, false, "Show left eye on desktop", 0, 1),
		markers = CreateClientConVar("vrmod2_markers", "1", true, false, "Show tracked controller markers", 0, 1)
	}
end
