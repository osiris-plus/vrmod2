return {
	{ id = "version", path = "core/sh_version.lua", realm = "shared" },
	{ id = "config", path = "core/sh_config.lua", realm = "shared" },
	{ id = "scope", path = "core/sh_scope.lua", realm = "shared" },
	{ id = "api", path = "sh_api.lua", realm = "shared" },
	{ id = "poseWire", path = "network/sh_pose_wire.lua", realm = "shared" },
	{ id = "serverPresence", path = "network/sv_presence.lua", realm = "server" },
	{ id = "clientPresence", path = "network/cl_presence.lua", realm = "client" },
	{ id = "session", path = "core/cl_session.lua", realm = "client" },
	{ id = "backend", path = "backend/cl_openvr.lua", realm = "client" },
	{ id = "projection", path = "render/sh_projection.lua", realm = "client" },
	{ id = "origin", path = "tracking/cl_origin.lua", realm = "client" },
	{ id = "tracking", path = "tracking/cl_tracking.lua", realm = "client" },
	{ id = "bindings", path = "input/cl_bindings.lua", realm = "client" },
	{ id = "actions", path = "input/cl_actions.lua", realm = "client" },
	{ id = "locomotion", path = "locomotion/cl_locomotion.lua", realm = "client" },
	{ id = "renderer", path = "render/cl_renderer.lua", realm = "client" },
	{ id = "mapenv", path = "integrations/cl_mapenv.lua", realm = "client" }
}
