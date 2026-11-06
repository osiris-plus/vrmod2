-- OpenVR scale/eye mapping adapted from Catse (BSD-3-Clause). Asymmetry uses
-- GMod offcenter instead of shifted submission UVs; see THIRD_PARTY_NOTICES.md.
local function finite(value)
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

return function(display, windows, resolution)
	if type(display) ~= "table" or not finite(display.RecommendedWidth) or not finite(display.RecommendedHeight) then
		return false, { code = "display_invalid", message = "Missing recommended render dimensions" }
	end

	if display.RecommendedWidth < 1 or display.RecommendedHeight < 1 or not finite(resolution) or resolution <= 0 then
		return false, { code = "display_invalid", message = "Invalid render dimensions or resolution" }
	end

	local width = math.max(16, math.min(2048, math.floor(display.RecommendedWidth * resolution)))
	local height = math.max(16, math.min(2048, math.floor(display.RecommendedHeight * resolution)))
	local result = { width = width * 2, height = height, eyes = {}, bounds = {} }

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

		-- Keep the nominal symmetric frustum wide enough for every asymmetric
		-- eye ray. Source visibility/culling paths can use fov/aspect separately
		-- from the offcenter projection, so extending outside it drops geometry.
		local xExtent, yExtent = 1 + math.abs(xoffset), 1 + math.abs(yoffset)
		local horizontal, vertical = 2 * xExtent / xscale, 2 * yExtent / yscale
		if not finite(horizontal) or not finite(vertical) or horizontal <= 0 or vertical <= 0 then
			return false, { code = "display_invalid", message = "Unusable projection scale" }
		end

		local fov = math.deg(math.atan(horizontal * .5)) * 2
		local aspect = horizontal / vertical
		if not finite(aspect) or aspect <= 0 or fov <= 0 or fov >= 179 then
			return false, { code = "display_invalid", message = "Unsupported field of view or aspect" }
		end

		-- GMod's offcenter binding uses pixels with top=0, bottom=height. Keep
		-- these as fractions until the actual (possibly rounded) RT size is known.
		local window = {
			left = .5 + (xoffset - 1) / (2 * xExtent),
			right = .5 + (xoffset + 1) / (2 * xExtent),
			top = .5 + (yoffset - 1) / (2 * yExtent),
			bottom = .5 + (yoffset + 1) / (2 * yExtent)
		}
		if window.right <= window.left or window.bottom <= window.top then
			return false, { code = "display_invalid", message = "Unrepresentable eye projection offset" }
		end

		-- Submission always addresses the real eye rectangle, never out-of-range
		-- UVs. SteamVR's screenshot extraction can crash on shifted UV bounds.
		local ustart = (eyeIndex - 1) * .5
		local vstart, vend = windows and 0 or 1, windows and 1 or 0
		result.eyes[eyeIndex] = {
			x = (eyeIndex - 1) * width,
			fov = fov,
			aspect = aspect,
			window = window,
			-- OpenVR eye-to-head translation mapped into Source forward/left/up.
			offset = { -transform[3][4], -transform[1][4], transform[2][4] }
		}
		table.insert(result.bounds, ustart)
		table.insert(result.bounds, vstart)
		table.insert(result.bounds, ustart + .5)
		table.insert(result.bounds, vend)
	end

	return true, result
end
