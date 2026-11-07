-- OpenVR scale/eye mapping adapted from Catse (BSD-3-Clause). Render a symmetric
-- overscan view and select bounded UVs; see THIRD_PARTY_NOTICES.md.
local function finite(value)
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

return function(display, windows, resolution, limits)
	if type(display) ~= "table" or not finite(display.RecommendedWidth) or not finite(display.RecommendedHeight) then
		return false, { code = "display_invalid", message = "Missing recommended render dimensions" }
	end

	if display.RecommendedWidth < 1 or display.RecommendedHeight < 1 or not finite(resolution) or resolution <= 0 then
		return false, { code = "display_invalid", message = "Invalid render dimensions or resolution" }
	end

	limits = limits or { width = 16384, height = 8192, pixels = 32000000 }
	if not finite(limits.width) or not finite(limits.height) or not finite(limits.pixels)
		or limits.width < 32 or limits.height < 16 or limits.pixels < 512 then
		return false, { code = "display_invalid", message = "Invalid render target limits" }
	end

	local result = { eyes = {}, bounds = {}, recommendedWidth = display.RecommendedWidth,
		recommendedHeight = display.RecommendedHeight, resolution = resolution }
	local maxXExtent, maxYExtent = 1, 1

	for eyeIndex, name in ipairs({ "Left", "Right" }) do
		local matrix = display["Projection" .. name]
		local transform = display["Transform" .. name]
		if type(matrix) ~= "table" or type(transform) ~= "table" then
			return false, { code = "display_invalid", message = "Missing eye matrices: " .. name }
		end

		for row = 1, 3 do
			if type(matrix[row]) ~= "table" or type(transform[row]) ~= "table" then
				return false, { code = "display_invalid", message = "Incomplete eye matrices" }
			end

			for column = 1, 4 do
				if not finite(matrix[row][column]) or not finite(transform[row][column]) then
					return false, { code = "display_invalid", message = "Non-finite eye matrix" }
				end
			end
		end

		local xscale, xoffset = matrix[1][1], matrix[1][3]
		local yscale, yoffset = matrix[2][2], matrix[2][3]
		if xscale <= 0 or yscale <= 0 then return false, { code = "display_invalid", message = "Degenerate projection" } end
		if matrix[1][2] ~= 0 or matrix[2][1] ~= 0 or matrix[1][4] ~= 0 or matrix[2][4] ~= 0 then
			return false, { code = "display_invalid", message = "Skewed eye projection is not supported" }
		end

		-- Render the symmetric envelope without ViewData.offcenter, which rejects
		-- visible door entities in the tested engine even with a bounded window.
		local xExtent, yExtent = 1 + math.abs(xoffset), 1 + math.abs(yoffset)
		maxXExtent, maxYExtent = math.max(maxXExtent, xExtent), math.max(maxYExtent, yExtent)
		local horizontal, vertical = 2 * xExtent / xscale, 2 * yExtent / yscale
		if not finite(horizontal) or not finite(vertical) or horizontal <= 0 or vertical <= 0 then
			return false, { code = "display_invalid", message = "Unusable projection scale" }
		end

		local fov = math.deg(math.atan(horizontal * .5)) * 2
		local aspect = horizontal / vertical
		if not finite(aspect) or aspect <= 0 or fov <= 0 or fov >= 179 then
			return false, { code = "display_invalid", message = "Unsupported field of view or aspect" }
		end

		-- Tangent-space window, low to high on each axis. Image UV V runs downward,
		-- so its vertical endpoints must be inverted below.
		local window = {
			left = .5 + (xoffset - 1) / (2 * xExtent),
			right = .5 + (xoffset + 1) / (2 * xExtent),
			top = .5 + (yoffset - 1) / (2 * yExtent),
			bottom = .5 + (yoffset + 1) / (2 * yExtent)
		}
		if window.right <= window.left or window.bottom <= window.top then
			return false, { code = "display_invalid", message = "Unrepresentable eye projection offset" }
		end

		-- Keep all sampling inside the actual eye's atlas half. Unlike the old
		-- shifted-UV workaround, these rectangles cannot run outside the texture.
		local ustart = (eyeIndex - 1) * .5 + window.left * .5
		local uend = (eyeIndex - 1) * .5 + window.right * .5
		local vstart, vend = 1 - window.bottom, 1 - window.top
		result.eyes[eyeIndex] = {
			fov = fov,
			aspect = aspect,
			window = window,
			uv = { ustart, vstart, uend, vend },
			-- OpenVR eye-to-head translation mapped into Source forward/left/up.
			offset = { -transform[3][4], -transform[1][4], transform[2][4] }
		}
		table.insert(result.bounds, ustart)
		table.insert(result.bounds, windows and vstart or 1 - vstart)
		table.insert(result.bounds, uend)
		table.insert(result.bounds, windows and vend or 1 - vend)
	end

	-- The recommendation describes the submitted crop, not the wider envelope.
	-- Compensate overscan before applying hardware and explicit memory budgets.
	local wantedWidth = math.max(16, display.RecommendedWidth * resolution * maxXExtent)
	local wantedHeight = math.max(16, display.RecommendedHeight * resolution * maxYExtent)
	if not finite(wantedWidth) or not finite(wantedHeight) then
		return false, { code = "display_invalid", message = "Render dimensions overflow" }
	end

	local ratio = math.min(1, limits.width / 2 / wantedWidth, limits.height / wantedHeight,
		math.sqrt(limits.pixels / 2 / wantedWidth / wantedHeight))
	local height = math.max(16, math.min(math.ceil(wantedHeight * ratio),
		math.floor(limits.height), math.floor(limits.pixels / 32)))
	local width = math.max(16, math.min(math.ceil(wantedWidth * ratio),
		math.floor(limits.width / 2), math.floor(limits.pixels / 2 / height)))
	result.width, result.height = width * 2, height
	result.limited = ratio < 1
	for eyeIndex, eye in ipairs(result.eyes) do eye.x = (eyeIndex - 1) * width end
	return true, result
end
