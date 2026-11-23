return function()
	if SERVER then return {} end

	return {
		sharePoses = CreateClientConVar("vrmod2_share_poses", "1", true, false, "Share head and hand poses while in VR", 0, 1),
		remoteMarkers = CreateClientConVar("vrmod2_remote_markers", "0", true, false, "Draw tracking markers even when remote avatar IK is active", 0, 1),
		scale = CreateClientConVar("vrmod2_scale", "38.7", true, false, "Source units per runtime metre (next start)", 10, 100),
		resolution = CreateClientConVar("vrmod2_resolution", "1", true, false, "Submitted eye size / SteamVR recommendation; >1 supersamples (next start)", .25, 1.5),
		pixelBudget = CreateClientConVar("vrmod2_max_megapixels", "32", true, false, "Stereo atlas megapixel budget including overscan (next start; color and depth use additional VRAM)", 4, 128),
		nearZ = CreateClientConVar("vrmod2_nearz", "3", true, false, "VR near clipping distance", 1, 10),
		mirror = CreateClientConVar("vrmod2_mirror", "1", true, false, "Show left eye on desktop", 0, 1),
		markers = CreateClientConVar("vrmod2_markers", "1", true, false, "Show tracked controller markers", 0, 1),
		deadzone = CreateClientConVar("vrmod2_deadzone", ".15", true, false, "Locomotion stick deadzone", 0, .95),
		turnRate = CreateClientConVar("vrmod2_turn_rate", "90", true, false, "Smooth turning degrees per second", 0, 360)
	}
end
