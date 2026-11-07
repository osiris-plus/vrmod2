-- Mocked render-stack/lifecycle checks, not GPU or headset validation.
local createRenderer = dofile("lua/vrmod2/render/cl_renderer.lua")
local createScope = dofile("lua/vrmod2/core/sh_scope.lua")
local passed = 0

local function setup(onUpdate, onView, options)
	options = options or {}
	local registry, callbacks = {}, {}
	local active, stack, views, faults, frame = true, 0, 0, 0, 1
	local currentTarget
	local submitted, mirrorDraws, cameraStack = 0, 0, 0
	local commands, queued = {}, {}
	local viewsData = {}
	local mirrorUV
	local multicore = { value = options.multicore or "0" }
	function multicore:GetString() return self.value end
	function multicore:GetBool() return self.value ~= "0" end
	GetConVar = function(name) assert(name == "gmod_mcore_test") return multicore end
	RunConsoleCommand = function(name, value)
		assert(name == "gmod_mcore_test")
		table.insert(commands, value)
		if options.delayed then table.insert(queued, value) else multicore.value = value end
	end
	local time = 0
	local scope = createScope()
	local renderer
	local fixture = {}
	local hmd = { pos = {}, ang = {} }
	debug = setmetatable({ getregistry = function() return registry end }, { __index = debug })
	SysTime = function() time = time + .001 return time end
	FrameNumber = function() return frame end
	system = { IsWindows = function() return true end }
	Vector = function()
		return setmetatable({}, { __mul = function(vector) return vector end })
	end
	Angle = function() return {} end
	LocalToWorld = function() return {} end
	hook = {
		Add = function(event, name, callback) callbacks[event .. name] = callback end,
		Remove = function(event, name) callbacks[event .. name] = nil end
	}
	local texture = { Width = function() return options.width or 200 end, Height = function() return options.height or 100 end, GetName = function() return "test" end }
	RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_SEPARATE, IMAGE_FORMAT_BGRA8888 = 8, 1, 12
	GetRenderTargetEx = function(_, _, _, sizeMode, depthMode, flags, rtFlags, format)
		assert(sizeMode == 8 and depthMode == 1 and flags == 258 and rtFlags == 0 and format == 12)
		return texture
	end
	CreateMaterial = function() return {} end
	render = {
		MaxTextureWidth = function() return 16384 end,
		MaxTextureHeight = function() return 16384 end,
		PushRenderTarget = function(target) assert(target, "nil render target") stack = stack + 1 currentTarget = target end,
		PopRenderTarget = function() stack = stack - 1 assert(stack >= 0) currentTarget = nil end,
		GetRenderTarget = function() return currentTarget end,
		Clear = function() end,
		RenderView = function(view)
			assert(view.dopostprocess == false and view.bloomtone == false, "eye postprocess must be explicitly disabled")
			assert(view.aspect == 1, "optical aspect must use the current ViewData field")
			assert(view.offcenter == nil, "eye views must not use the broken offcenter entity-culling path")
			table.insert(viewsData, view)
			views = views + 1
			if onView then onView(fixture) end
		end
	}
	cam = {
		Start2D = function() cameraStack = cameraStack + 1 end,
		End2D = function() cameraStack = cameraStack - 1 assert(cameraStack >= 0) end
	}
	ScrW, ScrH = function() return 800 end, function() return 600 end
	surface = {
		SetDrawColor = function() end,
		SetMaterial = function() end,
		DrawTexturedRectUV = function(_, _, _, _, umin, vmin, umax, vmax)
			assert(currentTarget == nil and cameraStack == 1 and views == 2, "mirror must draw after eyes on desktop")
			if options.mirrorError then error("mirror failed") end
			mirrorUV = { umin, vmin, umax, vmax }
			mirrorDraws = mirrorDraws + 1
		end
	}
	local boolean = { GetBool = function() return false end }
	local mirror = { GetBool = function() return options.mirror == true end }
	local number = { GetFloat = function() return 1 end }
	local backend = {
		getDisplay = function() return true, {} end,
		shareTexture = function(allocate) return true, allocate() end,
		setBounds = function() return true end,
		submit = function() submitted = submitted + 1 return true end
	}
	local function projection()
		return true, { width = 200, height = 100, bounds = {}, eyes = {
			{ x = 0, offset = { 0, 0, 0 }, fov = 90, aspect = 1,
				uv = options.leftUV or { 0, 0, .5, 1 } },
			{ x = 100, offset = { 0, 0, 0 }, fov = 90, aspect = 1,
				uv = options.rightUV or { .5, 0, 1, 1 } }
		} }
	end

	function fixture.stop()
		assert(renderer.isBusy(), "cleanup must not make an in-flight callback appear idle")
		active = false
		assert(#scope.close() == 0)
		assert(renderer.isBusy(), "renderer stays busy until its callback unwinds")
	end

	renderer = createRenderer(backend, projection,
		{ resolution = number, pixelBudget = number, scale = number, nearZ = number, mirror = mirror, markers = boolean },
		{ peek = function() if not options.missingHmd then return hmd end end },
		function()
			if onUpdate then onUpdate(fixture) end
			return true
		end,
		function() faults = faults + 1 active = false scope.close() end,
		function(generation) return active and generation == 1 end,
		options.updateScene and function(pos, angles, fov)
			assert(pos == hmd.pos and angles == hmd.ang and fov == 90)
			assert(currentTarget == nil and views % 2 == 0, "scene update must precede both eyes")
			options.updateScene(fixture)
		end)
	local prepared, prepareError = renderer.prepare(scope)

	if options.invalidCrop or options.invalidSize then
		assert(not prepared and prepareError.code == (options.invalidSize and "texture_size_invalid" or "texture_crop_invalid"))
		assert(#scope.close() == 0)
		return { error = prepareError }
	end

	assert(prepared)
	assert(renderer.install(scope, 1))
	local callback = callbacks["RenderScenevrmod2.stereo"]

	function fixture.run() return callback() end
	function fixture.nextFrame() frame = frame + 1 end
	function fixture.close() active = false return scope.close() end
	function fixture.bindOther(enabled) currentTarget = enabled and {} or nil end
	function fixture.flushCommands()
		for _, value in ipairs(queued) do multicore.value = value end
		queued = {}
	end
	function fixture.views() return views end
	function fixture.faults() return faults end
	function fixture.stack() return stack end
	function fixture.submitted() return submitted end
	function fixture.mirrorDraws() return mirrorDraws end
	function fixture.cameraStack() return cameraStack end
	function fixture.mirrorUV() return mirrorUV end
	fixture.multicore = multicore
	fixture.commands = commands
	fixture.viewsData = viewsData
	fixture.renderer = renderer
	return fixture
end

local function test(name, callback)
	callback()
	passed = passed + 1
	print("PASS " .. name)
end

test("normal frame renders two eyes and balances RT stack", function()
	local fixture = setup()
	assert(fixture.run() == true, "successful VR frame must suppress default desktop world pass")
	assert(fixture.views() == 2 and fixture.stack() == 0 and fixture.faults() == 0)
	assert(fixture.renderer.status().eyePasses == 2 and not fixture.renderer.isBusy())
end)

test("duplicate outer scene remains owned without extra submit or world passes", function()
	local fixture = setup()
	assert(fixture.run() == true and fixture.run() == true)
	assert(fixture.views() == 2 and fixture.submitted() == 1)
end)

test("subpixel eye crops are rejected before submitting or installing render hooks", function()
	local horizontal = setup(nil, nil, { invalidCrop = true, leftUV = { 0, 0, .0001, 1 } })
	assert(horizontal.error.code == "texture_crop_invalid")
	local vertical = setup(nil, nil, { invalidCrop = true, leftUV = { 0, 0, .5, .0001 } })
	assert(vertical.error.code == "texture_crop_invalid")
end)

test("actual allocations exceeding the hardware or pixel budget are rejected", function()
	local fixture = setup(nil, nil, { invalidSize = true, width = 2000, height = 1000 })
	assert(fixture.error.code == "texture_size_invalid")
end)

test("scene streaming updates once before both eyes, not on duplicate outer calls", function()
	local calls = 0
	local fixture = setup(nil, nil, { updateScene = function() calls = calls + 1 end })
	assert(fixture.run() == true and fixture.run() == true)
	assert(calls == 1 and fixture.views() == 2)
	fixture.nextFrame()
	assert(fixture.run() == true and calls == 2 and fixture.views() == 4)
end)

test("scene update stop cannot render a disposed target", function()
	local fixture = setup(nil, nil, { updateScene = function(current) current.stop() end })
	fixture.run()
	assert(fixture.views() == 0 and fixture.stack() == 0 and fixture.faults() == 0)
end)

test("scene update errors unwind and fault the current session", function()
	local fixture = setup(nil, nil, { updateScene = function() error("stream failed") end })
	fixture.run()
	assert(fixture.views() == 0 and fixture.stack() == 0 and fixture.faults() == 1)
end)

test("missing head tracking does not stream from a stale camera", function()
	local fixture = setup(nil, nil, {
		missingHmd = true,
		updateScene = function() error("unexpected update") end
	})
	assert(fixture.run() == true and fixture.views() == 0 and fixture.faults() == 0)
end)

test("mapenv adapter is optional and resolves the current observer without replaying hooks", function()
	local update = dofile("lua/vrmod2/integrations/cl_mapenv.lua")
	mapenv = nil
	update()
	mapenv = {}
	local calls = 0
	local callbacks = {}
	hook = { GetTable = function() return { RenderScene = callbacks } end }
	update()
	callbacks.other = function() error("must not replay RenderScene") end
	local pos, angles = {}, {}
	callbacks.csprops = function(actualPos, actualAngles, fov)
		assert(actualPos == pos and actualAngles == angles and fov == 108)
		calls = calls + 1
	end
	update(pos, angles, 108)
	callbacks.csprops = function() calls = calls + 2 end
	update(pos, angles, 108)
	assert(calls == 3)
	mapenv = nil
end)

test("symmetric eye views retain full actual viewport and mirror samples the optical crop", function()
	local fixture = setup(nil, nil, {
		width = 400, height = 200,
		mirror = true,
		leftUV = { .1, .05, .4, .9 },
		rightUV = { .6, .1, 1, .95 }
	})
	assert(fixture.run() == true)
	local left, right = fixture.viewsData[1], fixture.viewsData[2]
	assert(left.x == 0 and right.x == 200 and left.w == 200 and right.h == 200)
	assert(left.offcenter == nil and right.offcenter == nil)
	local uv = fixture.mirrorUV()
	assert(uv[1] == .1 and uv[2] == .05 and uv[3] == .4 and uv[4] == .9)
	local samples = fixture.renderer.status().eyeSamples
	assert(samples[1].width == 120 and samples[1].height == 170)
	assert(samples[2].width == 160 and samples[2].height == 170)
end)

test("secondary render targets are not hijacked and do not consume the frame", function()
	local fixture = setup()
	fixture.bindOther(true)
	assert(fixture.run() == nil and fixture.views() == 0)
	fixture.bindOther(false)
	assert(fixture.run() == true and fixture.views() == 2)
end)

test("desktop mirror is composed within the owned scene after both eyes", function()
	local fixture = setup(nil, nil, { mirror = true })
	assert(fixture.run() == true)
	assert(fixture.mirrorDraws() == 1 and fixture.cameraStack() == 0)
end)

test("nested eye scenes are not overridden by the outer VR handler", function()
	local fixture = setup(nil, function(current) assert(current.run() == nil) end)
	assert(fixture.run() == true and fixture.views() == 2 and fixture.submitted() == 1)
end)

test("desktop mirror errors unwind 2D camera before reporting fault", function()
	local fixture = setup(nil, nil, { mirror = true, mirrorError = true })
	assert(fixture.run() == nil)
	assert(fixture.cameraStack() == 0 and fixture.stack() == 0 and fixture.faults() == 1)
end)

test("threaded rendering is disabled only for the session and restored", function()
	local fixture = setup(nil, nil, { multicore = "1" })
	assert(fixture.multicore.value == "0")
	assert(fixture.run() == true and fixture.views() == 2)
	assert(#fixture.close() == 0 and fixture.multicore.value == "1")
end)

test("pending threading command blocks native submit and both eyes", function()
	local fixture = setup(nil, nil, { multicore = "1", delayed = true })
	assert(fixture.run() == true and fixture.views() == 0 and fixture.submitted() == 0)
	fixture.flushCommands()
	fixture.nextFrame()
	assert(fixture.run() == true and fixture.views() == 2 and fixture.submitted() == 1)
	fixture.close()
	fixture.flushCommands()
	assert(fixture.multicore.value == "1")
end)

test("stop before queued override applies also queues restoration", function()
	local fixture = setup(nil, nil, { multicore = "1", delayed = true })
	assert(#fixture.close() == 0)
	fixture.flushCommands()
	assert(fixture.multicore.value == "1")
	assert(#fixture.commands == 2 and fixture.commands[1] == "0" and fixture.commands[2] == "1")
end)

test("cleanup preserves a later non-owned threading setting", function()
	local fixture = setup(nil, nil, { multicore = "1" })
	fixture.run()
	fixture.multicore.value = "2"
	fixture.close()
	assert(fixture.multicore.value == "2")
end)

test("synchronous stop during input never draws a disposed target", function()
	local fixture = setup(function(current) current.stop() end)
	fixture.run()
	assert(fixture.views() == 0 and fixture.stack() == 0 and fixture.faults() == 0)
	assert(not fixture.renderer.isBusy())
end)

test("synchronous stop in first eye skips second eye and unwinds target", function()
	local fixture = setup(nil, function(current) current.stop() end)
	fixture.run()
	assert(fixture.views() == 1 and fixture.stack() == 0 and fixture.faults() == 0)
	assert(not fixture.renderer.isBusy())
end)

test("error after stop does not fault a replacement generation", function()
	local fixture = setup(nil, function(current) current.stop() error("stale eye callback") end)
	fixture.run()
	assert(fixture.views() == 1 and fixture.stack() == 0 and fixture.faults() == 0)
end)

test("live render error unwinds stack before reporting fault", function()
	local fixture = setup(nil, function() error("eye failed") end)
	fixture.run()
	assert(fixture.stack() == 0 and fixture.faults() == 1 and not fixture.renderer.isBusy())
end)

print("Passed " .. passed .. " renderer tests")
