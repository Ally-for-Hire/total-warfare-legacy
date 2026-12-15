-- Situations, not vehicles: a country, its enemy, its ground and the job. tank.lua's Needs() turns each into requirements.
--   luajit dev/tools/tank/tank.lua out.json dev/tools/tank/situations.lua
-- Numbers are rough, from memory (unverified): what matters is how they differ.
local function S(name, fights, job, enemy, ground, nation, extra)
	local s = { name = name, fights = fights, job = job, enemy = enemy, ground = ground, nation = nation }
	for k, v in pairs(extra or {}) do s[k] = v end
	return s
end
local TANKS = { pen = 0.6, rod = 1, light = 0.03, armour = 0.55, artillery = 0.6 }
local PLAIN = { soil = 90, close = 0.2, hills = 0.2, roads = 0.4 }
return {
	S("Rich power, far from home", "a rich, industrial power sends a few crews far from home against tank armies", "fight",
		{ pen = 0.6, rod = 1, light = 0.03, armour = 0.65, artillery = 0.5 }, { soil = 100, close = 0.1, hills = 0.3, roads = 0.3 },
		{ wealth = 1, industry = 0.9, crews = 0.2, people = 0.9, many = 0.3, width = 3.7, reach = 450 }),
	S("Conscript giant, by rail", "a vast conscript army needs thousands, moved by rail across a continent", "fight",
		{ pen = 0.5, rod = 0.5, light = 0.02, armour = 0.6, artillery = 0.6 }, { soil = 100, close = 0.1, hills = 0.2, roads = 0.2 },
		{ wealth = 0.3, industry = 0.3, crews = 0.05, people = 0.3, many = 1, width = 3.4, reach = 500 }),
	S("Plain to hold", "a wealthy neighbour must hold an open plain against massed tanks", "fight", TANKS, PLAIN,
		{ wealth = 0.9, industry = 0.9, crews = 0.3, people = 0.8, many = 0.5, width = 3.75, reach = 450 }),
	S("Small nation, rocky hills", "a small nation in rocky hills and towns, where every trained crew is irreplaceable", "fight",
		{ pen = 0.6, rod = 0.6, light = 0.03, armour = 0.5, artillery = 0.4 }, { soil = 110, close = 0.5, hills = 0.8, roads = 0.2 },
		{ wealth = 0.8, industry = 0.6, crews = 1, people = 1, many = 0.3, width = 3.72, reach = 500 }),
	S("Squad beside the tanks", "the plain's infantry must keep up with its tanks and get out under fire", "carry", TANKS, PLAIN,
		{ wealth = 0.9, industry = 0.7, crews = 0.3, people = 0.7, many = 0.6, width = 3.3, reach = 480 }, { squad = 6 }),
	S("Long roads, rifle fire", "infantry moved far along roads, shot at by rifles and the odd rocket", "carry",
		{ pen = 0.3, rod = 0, light = 0.008, armour = 0.1, artillery = 0.2 }, { soil = 450, close = 0.3, hills = 0.3, roads = 0.9 },
		{ wealth = 0.6, industry = 0.5, crews = 0.3, people = 0.6, many = 0.6, width = 2.9, reach = 800 }, { squad = 8 }),
	S("Supplies behind the line", "tonnes of supplies along roads where nobody is shooting", "goods",
		{ pen = 0.3, rod = 0, light = 0.008, armour = 0.1, artillery = 0.2 }, { soil = 450, close = 0, hills = 0.2, roads = 0.9 },
		{ wealth = 0.3, industry = 0.5, crews = 0.1, people = 0.5, many = 1, width = 2.5, reach = 600 }, { tonnes = 5 }),
	S("Poor militia, open desert", "a poor militia moves a few men and a tonne of kit where it is always contested", "goods",
		{ pen = 0.3, rod = 0, light = 0.008, armour = 0, artillery = 0 }, { soil = 400, close = 0.5, hills = 0.1, roads = 0.7 },
		{ wealth = 0.1, industry = 0.1, crews = 0.1, people = 0.3, many = 0.8, width = 2.2, reach = 500 }, { tonnes = 1 }),
}
