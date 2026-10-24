if SERVER then
	AddCSLuaFile("autorun/vrmod2_init.lua")
	AddCSLuaFile("vrmod2/sh_bootstrap.lua")
	AddCSLuaFile("vrmod2/sh_manifest.lua")
end

include("vrmod2/sh_bootstrap.lua")()
