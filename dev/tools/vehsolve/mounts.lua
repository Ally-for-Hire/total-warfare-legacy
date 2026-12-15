-- Roof weapons that are not turrets. add(name, paint, planes); the foot stands on a roof at height y.
local Mounts = {}
local Parts = dofile("dev/tools/vehsolve/parts.lua")

local Box, Bar = Parts.Box, Parts.Bar

--- A gun worked from inside: ring, cradle box with its sight, gun and ammunition.
function Mounts.Station(add, x, y, z)
	add("weapon station ring", "fitting", Bar({ x, y, z }, { x, y + 0.14, z }, 0.2, 10))
	add("weapon station", "fitting", Box(x - 0.18, x + 0.18, y + 0.14, y + 0.48, z - 0.2, z + 0.2))
	add("weapon station gun", "dark", Bar({ x - 0.1, y + 0.34, z + 0.18 }, { x - 0.1, y + 0.34, z + 1.15 }, 0.028, 8))
	add("weapon station sight", "glass", Box(x + 0.02, x + 0.14, y + 0.24, y + 0.4, z + 0.2, z + 0.215))
end

--- A heavy machine gun a person stands behind.
function Mounts.Pintle(add, x, y, z)
	add("gun pintle", "dark", Bar({ x, y, z }, { x, y + 0.34, z }, 0.035, 8))
	add("heavy machine gun", "dark", Box(x - 0.06, x + 0.06, y + 0.32, y + 0.44, z - 0.28, z + 0.28))
	add("machine gun barrel", "dark", Bar({ x, y + 0.39, z + 0.28 }, { x, y + 0.39, z + 1.0 }, 0.022, 8))
	add("ammunition box", "fitting", Box(x + 0.06, x + 0.24, y + 0.24, y + 0.4, z - 0.12, z + 0.14))
end

return Mounts
