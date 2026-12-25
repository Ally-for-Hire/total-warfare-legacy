-- Generated field builds: real war-zone structures that start as a field camp and grow permanent. A building is composed, per seed, from modules: small
-- groups of stock props a soldier really puts up together (a tin lean-to on posts, a burn barrel with benches, a supply
-- dump of pallets and crates, a line of junk barricades, a container with an awning, a vehicle park). A solver drops
-- each module of the kind's recipe into the kit's footprint where it scores best for its place (back, edge, front, any)
-- plus seeded noise, turned to any right angle, never overlapping what stands, never in the door lane. The seed carries
-- the tier in its top bits (K.SeedFor): 0 camp, 1 outpost, 2 base. The base tier is the side's hand layout
-- (sv_kits_field.lua) with modules added round it. Output is the same as K.Field's (parts plus decor), so pieces,
-- slots, physics and damage are unchanged. Shared and pure; results are cached per (style, kind, seed).
TW = TW or {}
local K = TW.Kits or {}
TW.Kits = K
local SIZE = K.FIELD_SIZE or {}
K.FIELD_SIZE = SIZE

-- Measured extents x, y, z (tw_live model bounds) of the models the modules add as parts.
for name, s in pairs({
	["props_debris/barricade_short02a"] = { 66, 97, 56 }, ["props_debris/barricade_short04a"] = { 94, 182, 58 },
	["props_debris/barricade_tall04a"] = { 59, 191, 108 }, ["props_wasteland/barricade002a"] = { 64, 34, 64 },
	["props_junk/wood_pallet001a"] = { 66, 76, 9 }, ["props_citizen_tech/firetrap_propanecanister01a"] = { 36, 54, 65 },
	["props_wasteland/controlroom_desk001a"] = { 42, 136, 34 }, ["props_junk/trashdumpster01a"] = { 52, 74, 54 },
	["props_combine/combine_barricade_short02a"] = { 51, 68, 48 }, ["props_combine/combine_dispenser"] = { 39, 67, 83 },
	["props_combine/combine_fence01a"] = { 27, 62, 192 }, ["props_wasteland/exterior_fence_notbarbed002c"] = { 13, 130, 132 }, ["props_debris/metal_panel01a"] = { 5, 48, 132 },
}) do SIZE[name] = s end

K.TIERS = { "camp", "outpost", "base" }
-- A camp pours no concrete: its slab is drawn as trodden ground (first existing texture wins, sv_kits.lua K.Tex).
K.CAMP_GROUND = { "nature/dirtfloor006a", "nature/dirtfloor005c", "nature/gravelfloor002a", "concrete/concretefloor001a" }
K.TIER_SPAN = 16384 -- seeds 0-65535: the tier is seed / TIER_SPAN, the rest varies the build

--- The tier (0 camp, 1 outpost, 2 base) a seed carries.
function K.TierOf(seed)
	return math.min(#K.TIERS - 1, math.floor((tonumber(seed) or 0) / K.TIER_SPAN))
end

--- A seed of Tier (clamped to 0-2) varied by N.
function K.SeedFor(tier, n)
	tier = math.min(#K.TIERS - 1, math.max(0, math.floor(tonumber(tier) or 0)))
	return tier * K.TIER_SPAN + math.floor(math.abs(tonumber(n) or 0)) % K.TIER_SPAN
end

local DRUM, CRATE, CRATE2 = { "props_c17/oildrum001" }, { "props_junk/wood_crate001a" }, { "props_junk/wood_crate002a" }
local CAR = { "props_vehicles/car002a", "props_vehicles/car003a" }
local CONTAINER = { "props_wasteland/cargo_container01", "props_wasteland/cargo_container01b" }

-- Modules, in their own frame (front +x). Parts as in K.FIELD (M or Box, X, Y, Z base, Yaw, Stage, Role); Decor as in
-- K.FIELD's Decor plus W (its width when it is not square, for the overlap test).
local MOD = {
	lean = { Parts = { -- a tin sheet on four posts over a plank windbreak at the back (planks 137 tall): cots underneath
		{ Box = { 8, 8, 140 }, X = -60, Y = 52, Stage = 3, Role = "post" }, { Box = { 8, 8, 140 }, X = -60, Y = -52, Stage = 3, Role = "post" },
		{ Box = { 8, 8, 140 }, X = 60, Y = 52, Stage = 3, Role = "post" }, { Box = { 8, 8, 140 }, X = 60, Y = -52, Stage = 3, Role = "post" },
		{ M = "props_wasteland/wood_fence02a", X = -66, Y = 33, Yaw = 90, Stage = 4 }, { M = "props_wasteland/wood_fence02a", X = -66, Y = -33, Yaw = 90, Stage = 4 },
		{ Box = { 136, 116, 4 }, X = 0, Y = 0, Z = 140, Stage = 5, Role = "roof" } },
		Decor = { { M = { "props_c17/furnituremattress001a" }, X = 8, Y = 24, Size = 76, W = 38, Stage = 4 },
			{ M = { "props_wasteland/prison_bedframe001a", "props_c17/furnituremattress001a" }, X = 8, Y = -24, Size = 90, W = 40, Stage = 5 } } },
	shed = { Parts = { -- a tin shed: sheet-metal panels nailed to posts, a sheet for a roof, a mattress inside
		{ Box = { 8, 8, 140 }, X = -44, Y = 40, Stage = 3, Role = "post" }, { Box = { 8, 8, 140 }, X = -44, Y = -40, Stage = 3, Role = "post" },
		{ Box = { 8, 8, 140 }, X = 44, Y = 40, Stage = 3, Role = "post" }, { Box = { 8, 8, 140 }, X = 44, Y = -40, Stage = 3, Role = "post" },
		{ M = "props_debris/metal_panel01a", X = -53, Y = 25, Stage = 4 }, { M = "props_debris/metal_panel01a", X = -53, Y = -25, Stage = 4 },
		{ M = "props_debris/metal_panel01a", X = -2, Y = 47, Yaw = 90, Stage = 4 }, { M = "props_debris/metal_panel01a", X = -2, Y = -47, Yaw = 90, Stage = 4 },
		{ Box = { 112, 104, 4 }, X = -2, Y = 0, Z = 140, Stage = 5, Role = "roof" } },
		Decor = { { M = { "props_c17/furnituremattress001a" }, X = -10, Y = 0, Size = 76, W = 38, Stage = 5, Yaw = 90 } } },
	tarp = { Parts = { -- a low sheet over the stores: two pallets of crates kept off the mud
		{ Box = { 6, 6, 84 }, X = -70, Y = 46, Stage = 3, Role = "post" }, { Box = { 6, 6, 84 }, X = -70, Y = -46, Stage = 3, Role = "post" },
		{ Box = { 6, 6, 84 }, X = 70, Y = 46, Stage = 3, Role = "post" }, { Box = { 6, 6, 84 }, X = 70, Y = -46, Stage = 3, Role = "post" },
		{ M = "props_junk/wood_pallet001a", X = -40, Y = 0, Yaw = 90, Stage = 4 }, { M = "props_junk/wood_pallet001a", X = 40, Y = 0, Yaw = 90, Stage = 4 },
		{ Box = { 148, 100, 3 }, X = 0, Y = 0, Z = 84, Stage = 5, Role = "roof" } },
		Decor = { { M = CRATE2, X = -40, Y = 0, Z = 9, Size = 68, W = 40, Stage = 4, Yaw = 90 }, { M = CRATE, X = 40, Y = 10, Z = 9, Size = 40, Stage = 4 },
			{ M = CRATE, X = 38, Y = 8, Z = 49, Size = 36, Stage = 5, Yaw = 20 } } },
	burn = { Parts = {}, -- a burn barrel and somewhere to sit
		Decor = { { M = DRUM, X = 0, Y = 0, Size = 45, W = 29, Stage = 3 }, { M = { "props_c17/bench01a" }, X = 0, Y = 44, Size = 76, W = 24, Stage = 4, Yaw = 90 },
			{ M = CRATE, X = 40, Y = -8, Size = 34, Stage = 4, Yaw = 30 } } },
	dump = { Parts = { -- the stores in the open: drums, gas and crates on pallets
		{ M = "props_junk/wood_pallet001a", X = 0, Y = 0, Stage = 3 },
		{ M = "props_citizen_tech/firetrap_propanecanister01a", X = 0, Y = 72, Stage = 4 } },
		Decor = { { M = CRATE2, X = 0, Y = 0, Z = 9, Size = 68, W = 40, Stage = 4, Yaw = 90 }, { M = DRUM, X = 50, Y = -24, Size = 45, W = 29, Stage = 4 },
			{ M = DRUM, X = 50, Y = 8, Size = 45, W = 29, Stage = 5 } } },
	junk = { Parts = { { M = "props_debris/barricade_short04a", X = 0, Y = 0, Stage = 3 } } }, -- scrap piled into a wall
	saw = { Parts = { { M = "props_wasteland/barricade002a", X = 0, Y = -34, Stage = 3 }, { M = "props_wasteland/barricade002a", X = 0, Y = 34, Stage = 3 } } },
	scrap = { Parts = { { M = "props_debris/barricade_tall04a", X = 0, Y = 0, Stage = 3 } } }, -- a chest-high junk wall
	jersey = { Parts = { { M = "props_c17/concrete_barrier001a", X = 0, Y = -57, Stage = 3 }, { M = "props_c17/concrete_barrier001a", X = 0, Y = 57, Stage = 3 } } },
	box = { Parts = { -- a container with a tin awning off its long side: the outpost's store or barracks
		{ M = CONTAINER, X = 0, Y = 0, Stage = 4 },
		{ Box = { 8, 8, 112 }, X = 150, Y = 92, Stage = 3, Role = "post" }, { Box = { 8, 8, 112 }, X = 150, Y = -92, Stage = 3, Role = "post" },
		{ Box = { 88, 196, 4 }, X = 110, Y = 0, Z = 112, Stage = 5, Role = "roof" } },
		Decor = { { M = { "props_wasteland/cafeteria_table001a" }, X = 106, Y = 0, Size = 130, W = 38, Stage = 5 } } },
	can = { Parts = { -- a container on two timber sleepers, dropped where it is needed: a narrow kit's store
		{ Box = { 132, 14, 8 }, X = 0, Y = 150, Stage = 3, Role = "post" }, { Box = { 132, 14, 8 }, X = 0, Y = -150, Stage = 3, Role = "post" },
		{ M = CONTAINER, X = 0, Y = 0, Z = 8, Stage = 4 } },
		Decor = { { M = DRUM, X = 40, Y = 215, Size = 45, W = 29, Stage = 5 } } },
	park = { Parts = { { M = "props_wasteland/controlroom_desk001a", X = -70, Y = 0, Stage = 4 } }, -- a car up on blocks by a workbench
		Decor = { { M = CAR, X = 40, Y = 0, Size = 190, W = 90, Stage = 5, Yaw = 90 }, { M = { "props_vehicles/carparts_tire01a" }, X = -20, Y = 70, Size = 40, Stage = 4 },
			{ M = { "props_vehicles/carparts_tire01a" }, X = -20, Y = -70, Size = 40, Stage = 4, Yaw = 50 } } },
	bins = { Parts = { { M = "props_junk/trashdumpster01a", X = 0, Y = 0, Stage = 4 } }, Decor = { { M = DRUM, X = 0, Y = 52, Size = 45, W = 29, Stage = 5 } } },
	cline = { Parts = { { M = "props_combine/combine_barricade_short02a", X = 0, Y = -70, Stage = 3 }, -- an ordered line of Combine plates
		{ M = "props_combine/combine_barricade_short02a", X = 0, Y = 0, Stage = 3 }, { M = "props_combine/combine_barricade_short02a", X = 0, Y = 70, Stage = 3 } } },
	cmed = { Parts = { { M = "props_combine/combine_barricade_med01a", X = 0, Y = 0, Stage = 3 } } },
	cgen = { Parts = { { M = "props_combine/combine_generator01", X = 0, Y = 0, Stage = 4 } },
		Decor = { { M = { "props_combine/combine_light002a" }, X = 44, Y = 0, Size = 44, W = 21, Stage = 5 } } },
	cbooth = { Parts = { { M = "props_combine/combine_booth_med01a", X = 0, Y = 0, S = 0.95, Stage = 4 } } },
	cpost = { Parts = { { M = "props_combine/combine_dispenser", X = 0, Y = 0, Stage = 4 }, { M = "props_combine/combine_fence01a", X = -40, Y = 0, Stage = 3 } } },
	chain = { Parts = { { M = "props_wasteland/exterior_fence_notbarbed002c", X = 0, Y = 0, Stage = 3 } } },
	-- A pillbox, hollow and 128 across: four corner blocks 80 high (a door gap 56 wide between the two on the front, +x), a sill
	-- 52 high in each other side with a firing slit 56 wide and 28 high above it, a roof slab 28 thick over all. It is boxes
	-- with gaps between them, so a man, a bullet and an eye pass the slit in either direction and the door as they would
	-- in the engine (the structure's physics is one convex per piece). The slit holds a standing man's eye (60) and the
	-- sill covers a crouching one; the interior is 80 clear.
	pill = { Parts = {
		{ Box = { 36, 36, 80 }, X = 46, Y = 46, Stage = 3, Role = "post" }, { Box = { 36, 36, 80 }, X = 46, Y = -46, Stage = 3, Role = "post" },
		{ Box = { 36, 36, 80 }, X = -46, Y = 46, Stage = 3, Role = "post" }, { Box = { 36, 36, 80 }, X = -46, Y = -46, Stage = 3, Role = "post" },
		{ Box = { 8, 56, 52 }, X = -60, Y = 0, Stage = 4, Role = "wall" }, { Box = { 56, 8, 52 }, X = 0, Y = 60, Stage = 4, Role = "wall" },
		{ Box = { 56, 8, 52 }, X = 0, Y = -60, Stage = 4, Role = "wall" },
		{ Box = { 6, 24, 108 }, X = -71, Y = 40, Stage = 4, Role = "ladder" }, -- up the back wall to the roof, which is above a man's mantle
		{ Box = { 136, 136, 28 }, X = 0, Y = 0, Z = 80, Stage = 5, Role = "roof" } },
		Doors = { { X = 46, Y = 0, Z = 0, W = 56, H = 80, Yaw = 0 } }, -- the gap between the front blocks, filled by a door when it is done
		Keep = { { X = 96, Y = 0, SX = 56, SY = 56 } } }, -- the way to the door stays open: nothing else is placed there
}
for name, mod in pairs(K.FIELD_SIDES and K.FIELD_SIDES.Modules or {}) do MOD[name] = mod end -- sv_kits_field.lua
K.FIELD_MODULES = MOD

-- Recipes: per style and tier (0 camp, 1 outpost; 2 adds to the hand layout), per kind, the modules in placing order,
-- each { Where, candidate module names }. A module that finds no place is left out.
local function R(where, ...) return { Where = where, Pick = { ... } } end
K.FIELD_RECIPES = {
	rebels = {
		[0] = { hq = { R("back", "lean", "shed"), R("edge", "junk", "saw"), R("edge", "junk", "saw"), R("any", "burn"), R("any", "dump"), R("front", "saw") },
			house = { R("back", "lean", "shed"), R("edge", "saw", "junk"), R("any", "burn") },
			depot = { R("back", "tarp"), R("any", "dump"), R("edge", "saw", "junk"), R("any", "burn") },
			workshop = { R("any", "park"), R("back", "lean", "tarp"), R("edge", "junk", "scrap"), R("any", "burn", "bins") } },
		[1] = { hq = { R("back", "box"), R("any", "lean"), R("edge", "pill"), R("edge", "scrap", "jersey"), R("edge", "scrap", "jersey"), R("any", "burn"), R("any", "dump") },
			house = { R("back", "lean"), R("edge", "scrap", "jersey"), R("any", "dump", "burn"), R("any", "bins") },
			depot = { R("back", "can"), R("any", "dump"), R("edge", "jersey", "scrap") },
			workshop = { R("back", "box"), R("any", "park"), R("edge", "scrap", "chain"), R("any", "bins", "burn") } },
		[2] = { hq = { R("any", "burn"), R("any", "dump") }, house = { R("any", "burn", "bins") }, depot = { R("any", "dump") }, workshop = { R("any", "bins", "burn") } },
	},
	police = {
		[0] = { hq = { R("back", "cbooth"), R("edge", "jersey", "saw"), R("edge", "jersey", "saw"), R("any", "dump") },
			house = { R("back", "tarp"), R("edge", "saw", "jersey") }, depot = { R("back", "tarp"), R("any", "dump"), R("edge", "jersey") },
			workshop = { R("any", "park"), R("back", "tarp"), R("edge", "jersey", "chain") } },
		[1] = { hq = { R("back", "cbooth"), R("any", "box"), R("edge", "pill"), R("edge", "jersey"), R("edge", "chain") },
			house = { R("back", "tarp"), R("edge", "jersey"), R("any", "dump") }, depot = { R("back", "can"), R("edge", "jersey"), R("any", "dump") },
			workshop = { R("back", "box"), R("any", "park"), R("edge", "chain") } },
		[2] = { hq = { R("any", "dump") }, depot = { R("any", "dump") }, workshop = { R("any", "bins") } },
	},
	combine = {
		[0] = { hq = { R("back", "cbooth"), R("front", "cline"), R("edge", "cmed"), R("any", "cgen") },
			house = { R("back", "cpost"), R("edge", "cline", "cmed") }, depot = { R("back", "can"), R("edge", "cline"), R("any", "cgen") },
			workshop = { R("back", "cgen"), R("edge", "cline", "cmed"), R("any", "cpost") } },
		[1] = { hq = { R("back", "cbooth"), R("edge", "cmed"), R("edge", "cmed"), R("front", "cline"), R("any", "cgen"), R("any", "cpost") },
			house = { R("back", "cpost"), R("any", "cgen"), R("edge", "cline", "cmed") }, depot = { R("back", "can"), R("edge", "cmed"), R("any", "cgen") },
			workshop = { R("back", "cgen"), R("any", "cpost"), R("edge", "cmed"), R("edge", "cline") } },
		[2] = { hq = { R("any", "cpost") }, workshop = { R("any", "cpost") } },
	},
}
for style, tiers in pairs(K.FIELD_SIDES and K.FIELD_SIDES.Recipes or {}) do K.FIELD_RECIPES[style] = tiers end -- sv_kits_field.lua

local GAP, STEP, LANE, BUDGET = 6, 16, 60, 30 -- gap between items, anchor grid, half width of the door lane, parts + decor
local floor, abs, min, max = math.floor, math.abs, math.min, math.max

-- A number in [0, 1) from Seed and I. K.Roll is linear in the seed, so evenly spaced seeds alternate between two
-- answers; three MINSTD steps mix it. Every product stays under 2^53, so it is exact and the same on every machine.
local function Hash(seed, i)
	local h = (seed * 65536 + i) % 2147483646 + 1
	for _ = 1, 3 do h = h * 48271 % 2147483647 end
	return h / 2147483647
end
K.GenHash = Hash

-- An item's box in the building frame: centre x, y and half extents for yaw Yaw (rounded to a right angle).
local function Box(x, y, lx, ly, yaw)
	if floor(yaw / 90 + 0.5) % 2 == 1 then lx, ly = ly, lx end
	return { x = x, y = y, hx = lx / 2, hy = ly / 2 }
end

-- A module resolved once per seed and pick: parts (K.Field form) and decor in its own frame, with item boxes.
local function Resolve(name, pick)
	local mod, parts, decor = MOD[name], {}, {}
	for _, p in ipairs(mod.Parts) do
		local m, size = p.M, p.Box
		if type(m) == "table" then m = m[1 + floor(pick * #m)] end
		if m then size = SIZE[m] end
		local s = p.S or 1
		parts[#parts + 1] = { M = m, SX = size[1] * s, SY = size[2] * s, SZ = size[3] * s, Yaw = p.Yaw or 0, X = p.X, Y = p.Y, Z = p.Z or 0,
			Stage = p.Stage, Role = p.Role or "field" }
	end
	for _, e in ipairs(mod.Decor or {}) do
		decor[#decor + 1] = { M = e.M, X = e.X, Y = e.Y, Z = e.Z or 0, Size = e.Size, W = e.W or e.Size, Stage = e.Stage, Yaw = e.Yaw or 0 }
	end
	return parts, decor, mod.Doors or {}, mod.Keep or {}
end

-- (X, Y) turned by R right angles.
local function Turn(x, y, r)
	if r == 1 then return -y, x elseif r == 2 then return -x, -y elseif r == 3 then return y, -x end
	return x, y
end

-- The boxes of a module's items placed at (AX, AY) turned R right angles, and their union.
local function Place(parts, decor, ax, ay, r, keep)
	local boxes, ux0, uy0, ux1, uy1 = {}, math.huge, math.huge, -math.huge, -math.huge
	local function Add(b)
		boxes[#boxes + 1] = b
		ux0, uy0, ux1, uy1 = min(ux0, b.x - b.hx), min(uy0, b.y - b.hy), max(ux1, b.x + b.hx), max(uy1, b.y + b.hy)
	end
	for _, p in ipairs(parts) do
		local x, y = Turn(p.X, p.Y, r)
		Add(Box(ax + x, ay + y, p.SX, p.SY, p.Yaw + 90 * r))
	end
	for _, e in ipairs(decor) do
		local x, y = Turn(e.X, e.Y, r)
		Add(Box(ax + x, ay + y, e.Size, e.W, e.Yaw + 90 * r))
	end
	for _, e in ipairs(keep or {}) do
		local x, y = Turn(e.X, e.Y, r)
		Add(Box(ax + x, ay + y, e.SX, e.SY, 90 * r))
	end
	return boxes, ux0, uy0, ux1, uy1
end

local function Hit(a, b) return abs(a.x - b.x) < a.hx + b.hx + GAP and abs(a.y - b.y) < a.hy + b.hy + GAP end

-- How well a module's union box suits its Where in a W x D footprint (half sizes hx, hy): higher is better.
local function Suit(where, x0, y0, x1, y1, hx, hy)
	local long = (x1 - x0) >= (y1 - y0) -- runs along x
	local gapBack, gapFront, gapSide = x0 + hx, hx - x1, min(y0 + hy, hy - y1)
	if where == "back" then return -gapBack / 64 - abs((y0 + y1) / 2) / hy end
	if where == "front" then return -gapFront / 64 + (long and 0 or 0.5) end
	if where == "edge" then
		if gapSide <= gapBack then return -gapSide / 64 + (long and 0.5 or 0) end
		return -gapBack / 64 + (long and 0 or 0.5)
	end
	return 0
end

local Cache, Cached = {}, 0

--- The generated build of Kind in Style for Seed: { Parts, Decor, Placed = role index -> module name } in K.Field's and K.FieldDecor's forms, or nil when
--- the side has no recipe for that kind and tier (the hand layout is used as it is).
function K.Generate(style, kind, seed)
	seed = floor(tonumber(seed) or 0)
	local key = tostring(style) .. "|" .. tostring(kind) .. "|" .. seed
	if Cache[key] ~= nil then return Cache[key] or nil end
	local tier = K.TierOf(seed)
	local recipes, def = K.FIELD_RECIPES[style], K.DEFS and K.DEFS[kind]
	local recipe = recipes and recipes[tier] and recipes[tier][kind]
	local out = false
	if recipe and def then
		local hx, hy = def.W * K.GRID / 2, def.D * K.GRID / 2
		local parts, decor, taken, placed, doors = {}, {}, {}, {}, {}
		if tier >= 2 then -- the base: the side's hand layout, every item of it taken
			for _, p in ipairs(K.FieldHand(style, kind, seed) or {}) do
				parts[#parts + 1] = p
				taken[#taken + 1] = Box(p.X, p.Y, p.SX, p.SY, p.Yaw)
			end
			for _, e in ipairs(K.FieldHandDecor(style, kind)) do
				decor[#decor + 1] = e
				taken[#taken + 1] = Box(e.X, e.Y, e.Size, e.Size, 0)
			end
		end
		for i, role in ipairs(recipe) do
			local pick = Hash(seed, 50 + i)
			local name = role.Pick[1 + floor(pick * #role.Pick)]
			local mp, md, mdoors, mkeep = Resolve(name, Hash(seed, 800 + i))
			if #parts + #decor + #mp + #md <= BUDGET then
				-- Every anchor and turn as one number: its score (best first) and its index, sorted without a comparator.
				-- A module's outline turned by a right angle is its outline turned, so no item is placed until tried.
				local out4, keys, cx, cy, cr, n = {}, {}, {}, {}, {}, 0
				for r = 0, 3 do out4[r] = { select(2, Place(mp, md, 0, 0, r, mkeep)) } end
				for ax = -hx, hx, STEP do
					for ay = -hy, hy, STEP do
						for r = 0, role.Where == "back" and 0 or 3 do -- a shelter at the back keeps its open side to the door
							local o = out4[r]
							local x0, y0, x1, y1 = ax + o[1], ay + o[2], ax + o[3], ay + o[4]
							if x0 >= -hx + 2 and x1 <= hx - 2 and y0 >= -hy + 2 and y1 <= hy - 2 and not (x1 > hx * 0.25 and y0 < LANE and y1 > -LANE) then
								n = n + 1
								cx[n], cy[n], cr[n] = ax, ay, r
								local score = Suit(role.Where, x0, y0, x1, y1, hx, hy) + 0.6 * Hash(seed, 1000 + i * 4099 + n)
								keys[n] = floor(-score * 1e6) * 8192 + n
							end
						end
					end
				end
				table.sort(keys)
				for j = 1, n do -- the best anchor whose items all stand clear of what is taken
					local c = keys[j] % 8192
					local ax, ay, r = cx[c], cy[c], cr[c]
					local boxes, free = Place(mp, md, ax, ay, r, mkeep), true
					for _, b in ipairs(boxes) do
						for _, t in ipairs(taken) do if Hit(b, t) then free = false break end end
						if not free then break end
					end
					if free then
						for _, b in ipairs(boxes) do taken[#taken + 1] = b end
						placed[i] = name
						for _, p in ipairs(mp) do
							local x, y = Turn(p.X, p.Y, r)
							parts[#parts + 1] = { M = p.M, SX = p.SX, SY = p.SY, SZ = p.SZ, Yaw = (p.Yaw + 90 * r) % 360, X = ax + x, Y = ay + y,
								Z = p.Z, Stage = p.Stage, Role = p.Role, Group = i } -- a module is seated on the ground as one (TW.Structure.SeatPieces)
						end
						for _, d in ipairs(mdoors) do
							local x, y = Turn(d.X, d.Y, r)
							doors[#doors + 1] = { X = ax + x, Y = ay + y, Z = d.Z, W = d.W, H = d.H, Yaw = (d.Yaw + 90 * r) % 360, Group = i }
						end
						for _, e in ipairs(md) do
							local x, y = Turn(e.X, e.Y, r)
							decor[#decor + 1] = { M = e.M, X = ax + x, Y = ay + y, Z = e.Z, Size = e.Size, Stage = e.Stage, Yaw = (e.Yaw + 90 * r) % 360, Group = i }
						end
						break
					end
				end
			end
		end
		local stages = {}
		for _, p in ipairs(parts) do stages[p.Stage] = true end
		if stages[3] and stages[4] then out = { Parts = parts, Decor = decor, Placed = placed, Doors = doors } end -- a build that shows every stage, or the hand one
	end
	if Cached >= 512 then Cache, Cached = {}, 0 end
	Cache[key], Cached = out, Cached + 1
	return out or nil
end

--- The doors of Kind in Style for Seed, in the structure's frame (TW.Structure.New Doors form): each gap a module
--- leaves for a door, its floor on the slab. Empty for a hand layout and for modules with no door.
function K.FieldDoors(style, kind, seed)
	local gen = K.Generate(style, kind, seed)
	local out = {}
	for i, d in ipairs(gen and gen.Doors or {}) do
		out[i] = { X = d.X, Y = d.Y, Z = K.SLAB + d.Z, W = d.W, H = d.H, Yaw = d.Yaw, Group = d.Group }
	end
	return out
end

-- The server loads every model a module draws (sv_kits_field.lua says why).
if SERVER then
	local list = {}
	TW.WarmProps.kits_gen = list
	for _, mod in pairs(MOD) do
		for _, p in ipairs(mod.Parts) do
			for _, name in ipairs(type(p.M) == "table" and p.M or { p.M }) do list[#list + 1] = "models/" .. name .. ".mdl" end
		end
		for _, e in ipairs(mod.Decor or {}) do for _, name in ipairs(e.M) do list[#list + 1] = "models/" .. name .. ".mdl" end end
	end
end

return K
