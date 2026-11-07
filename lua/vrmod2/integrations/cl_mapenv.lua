-- NxRP streams ordinary client models from a RenderScene observer. The owned
-- stereo scene may short-circuit that observer, so update it before both eyes.
return function(pos, angles, fov)
	if not mapenv then return end
	local callbacks = hook.GetTable().RenderScene
	local update = callbacks and callbacks.csprops
	if type(update) == "function" then update(pos, angles, fov) end
end
