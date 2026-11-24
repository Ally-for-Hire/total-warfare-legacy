-- pb_zone colour (shared.lua OwnerColor): drawn every frame per zone, so a neutral zone reuses one colour.
return function(check, root)
	local savedENT, savedColor = ENT, Color
	ENT, Color = {}, Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	dofile(root .. "lua/entities/pb_zone/shared.lua")
	local zone = setmetatable({ GetOwnerBase = function() return nil end }, { __index = ENT })
	local a, b = zone:OwnerColor(), zone:OwnerColor()
	check(a == b and a.r == 200, "zone colour: a neutral zone allocates no colour per frame")
	ENT, Color = savedENT, savedColor
end
