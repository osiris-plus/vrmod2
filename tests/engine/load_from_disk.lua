-- Explicit listen-server development fixture, not an autorun or production loader.
-- Run in each realm using CompileString(file.Read(
-- "addons/vrmod2/tests/engine/load_from_disk.lua", "MOD"), "vrmod2_dev_load")().
-- Mounted GMAs can leave include() using an older cached chunk despite file.Read
-- seeing the new file. This scoped include compiles current local source without
-- changing the global include function or restarting the map.
local root = "addons/vrmod2/lua/"
local environment

local function includeCurrent(path)
	assert(type(path) == "string" and not string.find(path, "..", 1, true), "Invalid fixture include path")
	local source = file.Read(root .. path, "MOD")
	assert(source, "Missing development source: " .. path)
	local chunk = CompileString(source, "@" .. path, false)
	assert(type(chunk) == "function", tostring(chunk))
	setfenv(chunk, environment)
	return chunk()
end

environment = setmetatable({ include = includeCurrent }, { __index = _G, __newindex = _G })
includeCurrent("autorun/vrmod2_init.lua")
assert(vrmod and type(vrmod.IsPlayerInVR) == "function", "Current facade was not loaded")
print("[VRMod2] Development disk load complete; no global include detour")
