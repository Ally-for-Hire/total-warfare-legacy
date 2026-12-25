-- Field structures: only what a real war zone would build, never plain boxes. A side's kit is built from what an army or an insurgency really puts up: the Combine
-- drop a prefab bunker and guard booths behind their barricades, the rebels stack shipping containers, nail plank shacks
-- and fence a yard with chain link. Each part is a stock HL2 model at its natural size, and the part's piece (the box
-- physics, damage and routes use) is that model's own bounds, so what a player walks into is what he sees. A part with
-- Box instead of M is a plain textured box (a roof sheet, a post). Parts stay inside the kit's footprint, leave the
-- door (the middle of the +x side) open, and keep the slab as piece 1 (sv_kits.lua Pieces). Shared and pure.
TW = TW or {}
local K = TW.Kits or {}
TW.Kits = K

-- Natural extents x, y, z of every model a part uses (measured in the engine: the tw_live model bounds probe).
-- Alternatives in one part list models of the same size.
local SIZE = {
	["props_combine/combine_bunker01"] = { 273, 410, 262 },
	["props_combine/combine_booth_med01a"] = { 174, 262, 282 },
	["props_combine/combine_barricade_tall03a"] = { 193, 130, 171 },
	["props_combine/combine_barricade_tall04a"] = { 193, 130, 171 },
	["props_combine/combine_barricade_short01a"] = { 18, 66, 48 },
	["props_combine/combine_barricade_med01a"] = { 96, 64, 107 },
	["props_combine/combine_generator01"] = { 59, 68, 192 },
	["props_combine/combinethumper002"] = { 64, 92, 338 },
	["props_wasteland/cargo_container01"] = { 132, 387, 129 },
	["props_wasteland/cargo_container01b"] = { 130, 388, 129 },
	["props_c17/concrete_barrier001a"] = { 21, 112, 48 },
	["props_wasteland/wood_fence01a"] = { 129, 4, 136 },
	["props_wasteland/wood_fence01b"] = { 128, 4, 136 },
	["props_wasteland/wood_fence02a"] = { 64, 4, 137 },
	["props_wasteland/exterior_fence002d"] = { 26, 258, 152 },
	["props_wasteland/exterior_fence002e"] = { 26, 512, 152 },
	["props_canal/generator01"] = { 228, 244, 146 },
	["props_c17/light_floodlight02_off"] = { 24, 50, 84 }, ["props_debris/concrete_debris256barricade001a"] = { 126, 262, 50 },
	["props_debris/concrete_debris128pile001a"] = { 138, 145, 29 }, ["props_debris/plaster_floorpile002a"] = { 233, 164, 101 },
	["props_debris/barricade_tall01a"] = { 82, 105, 121 }, ["props_wasteland/antlionhill"] = { 279, 335, 550 },
	["props_wasteland/rockgranite01a"] = { 178, 118, 88 }, ["props_wasteland/rockgranite02a"] = { 90, 62, 54 },
	["props_wasteland/rockgranite64b"] = { 110, 110, 167 }, ["props_canal/rock_riverbed02a"] = { 126, 104, 53 }, ["props_debris/broken_pile001a"] = { 82, 61, 16 },
	["props_wasteland/rockgranite02b"] = { 52, 55, 86 },
}
K.FIELD_SIZE = SIZE

local CONTAINER = { "props_wasteland/cargo_container01", "props_wasteland/cargo_container01b" }
local PLANKS = { "props_wasteland/wood_fence01a", "props_wasteland/wood_fence01b" }
local BARRIER = "props_c17/concrete_barrier001a"
local CMB_WALL = { "props_combine/combine_barricade_tall03a", "props_combine/combine_barricade_tall04a" }
local GEN = "props_combine/combine_generator01"

-- A part: M (a model, or same-sized alternatives: one pick per building), X, Y (its centre), Yaw (0/90/180/270), Z (its
-- base over the slab), S (scale), Stage (3 frame, 4 walls, 5 done), Role. Decor: client-only props round the parts
-- (no collisions): M candidates, X, Y, Z, Size (longest side), Stage, Yaw.
K.FIELD = {
	combine = {
		hq = { Parts = {
			{ M = CMB_WALL, X = 190, Y = 159, Yaw = 90, Stage = 3 }, { M = CMB_WALL, X = 190, Y = -159, Yaw = 90, Stage = 3 },
			{ M = "props_combine/combine_bunker01", X = -110, Y = 0, Stage = 4 },
			{ M = GEN, X = 60, Y = -200, Stage = 5 } },
			Decor = { { M = { "props_combine/combine_light002a" }, X = 240, Y = 70, Size = 44, Stage = 5 },
				{ M = { "props_combine/combine_light002a" }, X = 240, Y = -70, Size = 44, Stage = 5 } } },
		house = { Parts = {
			{ M = "props_combine/combine_barricade_short01a", X = 110, Y = 90, Stage = 3 }, { M = "props_combine/combine_barricade_short01a", X = 110, Y = -90, Stage = 3 },
			{ M = "props_combine/combine_booth_med01a", X = -30, Y = 0, S = 0.95, Stage = 4 } } },
		depot = { Parts = {
			{ M = "props_combine/combine_barricade_med01a", X = 95, Y = 200, Yaw = 90, Stage = 3 }, { M = "props_combine/combine_barricade_med01a", X = 95, Y = -200, Yaw = 90, Stage = 3 },
			{ M = CONTAINER, X = -50, Y = 0, Stage = 4 },
			{ M = GEN, X = 70, Y = -120, Stage = 5 } } },
		workshop = { Parts = {
			{ M = CMB_WALL, X = -191, Y = 100, Yaw = 90, Stage = 3 }, { M = CMB_WALL, X = -191, Y = -100, Yaw = 90, Stage = 3 },
			{ M = "props_combine/combinethumper002", X = -60, Y = -190, Stage = 4 },
			{ M = GEN, X = -60, Y = 190, Stage = 5 } } },
	},
	police = {
		hq = { Parts = {
			{ M = BARRIER, X = 240, Y = 120, Stage = 3 }, { M = BARRIER, X = 240, Y = -120, Stage = 3 },
			{ M = "props_combine/combine_booth_med01a", X = -120, Y = 0, Stage = 4 },
			{ M = GEN, X = 40, Y = -200, Stage = 5 } } },
		house = { Parts = {
			{ M = BARRIER, X = 72, Y = 110, Yaw = 90, Stage = 3 }, { M = BARRIER, X = 72, Y = -110, Yaw = 90, Stage = 3 },
			{ M = "props_combine/combine_booth_med01a", X = -30, Y = 0, S = 0.95, Stage = 4 } } },
		depot = { Parts = {
			{ M = BARRIER, X = 110, Y = 150, Stage = 3 }, { M = BARRIER, X = 110, Y = -150, Stage = 3 },
			{ M = CONTAINER, X = -50, Y = 0, Stage = 4 } } },
		workshop = { Parts = {
			{ M = "props_wasteland/exterior_fence002e", X = -243, Y = 0, Stage = 3 },
			{ M = "props_canal/generator01", X = -110, Y = 0, Stage = 4 } } },
	},
	rebels = {
		hq = { Parts = {
			{ M = BARRIER, X = 240, Y = 120, Stage = 3 }, { M = BARRIER, X = 240, Y = -120, Stage = 3 },
			{ M = BARRIER, X = 150, Y = 240, Yaw = 90, Stage = 3 }, { M = BARRIER, X = 150, Y = -240, Yaw = 90, Stage = 3 },
			{ M = CONTAINER, X = -180, Y = 0, Stage = 4 }, { M = CONTAINER, X = -40, Y = 0, Stage = 4 },
			{ M = CONTAINER, X = -110, Y = 0, Z = 129, Stage = 5 } }, -- a third stacked on the pair: the lookout
			Decor = { { M = { "props_c17/oildrum001" }, X = 120, Y = 200, Size = 45, Stage = 4 },
				{ M = { "props_c17/oildrum001" }, X = 96, Y = 214, Size = 45, Stage = 4, Yaw = 40 },
				{ M = { "props_junk/wood_pallet001a" }, X = 110, Y = -200, Size = 76, Stage = 4, Yaw = 15 },
				{ M = { "props_junk/wood_crate001a" }, X = 80, Y = -150, Size = 40, Stage = 5, Yaw = 25 },
				{ M = { "props_vehicles/carparts_tire01a" }, X = 60, Y = 220, Size = 40, Stage = 5 } } },
		house = { Parts = {
			{ Box = { 16, 16, 140 }, X = -120, Y = 120, Stage = 3, Role = "post" }, { Box = { 16, 16, 140 }, X = -120, Y = -120, Stage = 3, Role = "post" },
			{ Box = { 16, 16, 140 }, X = 120, Y = 120, Stage = 3, Role = "post" }, { Box = { 16, 16, 140 }, X = 120, Y = -120, Stage = 3, Role = "post" },
			{ M = PLANKS, X = -126, Y = 63.5, Yaw = 90, Stage = 4 }, { M = PLANKS, X = -126, Y = -63.5, Yaw = 90, Stage = 4 },
			{ M = PLANKS, X = -63.5, Y = 126, Stage = 4 }, { M = PLANKS, X = 63.5, Y = 126, Stage = 4 },
			{ M = PLANKS, X = -63.5, Y = -126, Stage = 4 }, { M = PLANKS, X = 63.5, Y = -126, Stage = 4 },
			{ M = "props_wasteland/wood_fence02a", X = 126, Y = 80, Yaw = 90, Stage = 4 }, { M = "props_wasteland/wood_fence02a", X = 126, Y = -80, Yaw = 90, Stage = 4 },
			{ Box = { 256, 256, 6 }, X = 0, Y = 0, Z = 140, Stage = 5, Role = "roof" } },
			Decor = { { M = { "props_wasteland/chimneypipe02a" }, X = -70, Y = -70, Z = 146, Size = 90, Stage = 5 },
				{ M = { "props_c17/oildrum001" }, X = 150, Y = 110, Size = 45, Stage = 5 } } },
		depot = { Parts = {
			{ M = BARRIER, X = 110, Y = 150, Stage = 3 }, { M = BARRIER, X = 110, Y = -150, Stage = 3 },
			{ M = CONTAINER, X = -50, Y = 0, Stage = 4 } },
			Decor = { { M = { "props_junk/wood_crate002a" }, X = 60, Y = 90, Size = 68, Stage = 4, Yaw = 10 },
				{ M = { "props_junk/wood_crate001a" }, X = 60, Y = 140, Size = 40, Stage = 5, Yaw = 30 },
				{ M = { "props_junk/wood_pallet001a" }, X = 60, Y = -100, Size = 76, Stage = 4 },
				{ M = { "props_c17/oildrum001" }, X = 50, Y = -200, Size = 45, Stage = 5 } } },
		workshop = { Parts = {
			{ M = "props_wasteland/exterior_fence002e", X = -243, Y = 0, Stage = 3 },
			{ M = "props_wasteland/exterior_fence002d", X = -100, Y = 243, Yaw = 90, Stage = 3 }, { M = "props_wasteland/exterior_fence002d", X = 127, Y = 243, Yaw = 90, Stage = 3 },
			{ M = "props_wasteland/exterior_fence002d", X = -100, Y = -243, Yaw = 90, Stage = 3 }, { M = "props_wasteland/exterior_fence002d", X = 127, Y = -243, Yaw = 90, Stage = 3 },
			{ M = "props_canal/generator01", X = -110, Y = 0, Stage = 4 } },
			Decor = { { M = { "props_vehicles/car002a", "props_vehicles/car003a" }, X = 90, Y = 130, Size = 190, Stage = 5, Yaw = 75 },
				{ M = { "props_vehicles/carparts_tire01a" }, X = 40, Y = -120, Size = 40, Stage = 4 },
				{ M = { "props_vehicles/carparts_tire01a" }, X = 60, Y = -140, Size = 40, Stage = 4, Yaw = 50 },
				{ M = { "props_c17/oildrum001" }, X = 20, Y = -190, Size = 45, Stage = 5 } } },
	},
}

--- The parts of Kind in Style for Seed, resolved: { M = model name or nil (a box), SX, SY, SZ (scaled, in the model's
--- own frame), Yaw, X, Y, Z (base over the slab), Stage, Role }; nil when the side has no field build of that kind.
--- The generated build (sv_kits_gen.lua) when the side has a recipe for the seed's tier, else the hand layout.
function K.Field(style, kind, seed)
	local gen = K.Generate and K.Generate(style, kind, seed)
	if gen then return gen.Parts end
	return K.FieldHand(style, kind, seed)
end

--- The hand layout of Kind in Style for Seed (K.Field's form). Every multi-model part of one building takes the same
--- pick, so a shack is all one kind of plank.
function K.FieldHand(style, kind, seed)
	local set = style and K.FIELD[style]
	local def = set and set[kind]
	if not def then return nil end
	local pick = K.Roll and K.Roll(seed or 0, 800) or 0
	local out = {}
	for _, part in ipairs(def.Parts) do
		local m, size = part.M, part.Box
		if type(m) == "table" then m = m[1 + math.floor(pick * #m)] end
		if m then size = SIZE[m] end
		local s = part.S or 1
		out[#out + 1] = { M = m, SX = size[1] * s, SY = size[2] * s, SZ = size[3] * s, Yaw = part.Yaw or 0, X = part.X, Y = part.Y,
			Z = part.Z or 0, Stage = part.Stage, Role = part.Role or "field" }
	end
	return out
end

-- The builder's yard every field build has while it goes up (foundation and frame), cleared when the walls start: two
-- stacked pallets with crates, cinder blocks, steel beams, a rubble pile, a concrete pipe, drums and a bucket at the back
-- (-x), clear of the door way (y = 0 on +x) and inside the smallest slab (+-110).
K.FIELD_SITE = {
	{ M = { "props_junk/wood_pallet001a" }, Size = 48, X = -80, Y = -70, Z = 0, Yaw = 0 },
	{ M = { "props_junk/wood_pallet001a" }, Size = 48, X = -80, Y = -70, Z = 5, Yaw = 12 },
	{ M = { "props_junk/wood_crate001a" }, Size = 34, X = -82, Y = -68, Z = 10, Yaw = 20 },
	{ M = { "props_junk/cinderblock01a" }, Size = 16, X = -40, Y = -92, Z = 0, Yaw = 0 },
	{ M = { "props_junk/cinderblock01a" }, Size = 16, X = -40, Y = -80, Z = 0, Yaw = 0 },
	{ M = { "props_junk/cinderblock01a" }, Size = 16, X = -26, Y = -92, Z = 0, Yaw = 90 },
	{ M = { "props_junk/cinderblock01a" }, Size = 16, X = -40, Y = -86, Z = 8, Yaw = 5 },
	{ M = { "props_junk/ibeam01a_cluster01" }, Size = 96, X = -55, Y = 35, Z = 0, Yaw = 0 },
	{ M = { "props_c17/oildrum001" }, Size = 44, X = -100, Y = 0, Z = 0, Yaw = 0 },
	{ M = { "props_borealis/bluebarrel001" }, Size = 44, X = -100, Y = 24, Z = 0, Yaw = 40 },
	{ M = { "props_junk/wood_pallet001a" }, Size = 48, X = -85, Y = 80, Z = 0, Yaw = 90 },
	{ M = { "props_junk/wood_crate002a" }, Size = 40, X = -85, Y = 80, Z = 5, Yaw = 85 },
	{ M = { "props_debris/concrete_wallpile01a" }, Size = 60, X = -30, Y = 82, Z = 0, Yaw = 200 },
	{ M = { "props_pipes/concrete_pipe001a" }, Size = 56, X = -35, Y = -30, Z = 0, Yaw = 0 },
	{ M = { "props_junk/metalbucket01a" }, Size = 14, X = -30, Y = -60, Z = 0, Yaw = 30 },
}
K.SITE_FROM, K.SITE_UNTIL = 2, 3 -- the yard stands from the foundation through the frame

--- The decor of Kind in Style for Seed (a list, maybe empty): the generated build's, else the hand layout's.
function K.FieldDecor(style, kind, seed)
	local gen = K.Generate and K.Generate(style, kind, seed)
	if gen then return gen.Decor end
	return K.FieldHandDecor(style, kind)
end

--- The hand layout's decor of Kind in Style (a list, maybe empty).
function K.FieldHandDecor(style, kind)
	local set = style and K.FIELD[style]
	return set and set[kind] and set[kind].Decor or {}
end

-- The sides with no hand layout build only from modules (sv_kits_gen.lua merges these): BLUFOR a fenced army FOB of
-- tarps, containers, jersey walls and floodlights; OPFOR a militia yard of shacks, sawhorses and dug-in rubble; the
-- zombie horde a nest in rubble heaps and wrecked cars; the antlion hive mounds of rock round a hill. A faction picks
-- its style by Build (sh_factions.lua), else by Look; a look with no style builds DEFAULT_STYLE (sv_kits.lua K.Def).
local WRECK = { "props_vehicles/car004b", "props_vehicles/car002b", "props_vehicles/car005b", "props_vehicles/car003b" }
local function R(where, ...) return { Where = where, Pick = { ... } } end
K.FIELD_SIDES = {
	Modules = {
		flood = { Parts = { { M = "props_c17/light_floodlight02_off", X = 0, Y = 0, Stage = 4 } },
			Decor = { { M = { "props_vehicles/generatortrailer01" }, X = -64, Y = 0, Size = 90, W = 50, Stage = 5, Yaw = 90 } } },
		truck = { Parts = {}, Decor = { { M = { "props_vehicles/truck003a", "props_vehicles/truck001a" }, X = 0, Y = 0, Size = 280, W = 110, Stage = 5 } } },
		rubble = { Parts = { { M = "props_debris/concrete_debris256barricade001a", X = 0, Y = 0, Stage = 3 } } }, -- a dug-in berm of broken concrete
		pile = { Parts = { { M = "props_debris/concrete_debris128pile001a", X = 0, Y = 0, Stage = 3 } } },
		heap = { Parts = { { M = "props_debris/plaster_floorpile002a", X = 0, Y = 0, Stage = 4 } },
			Decor = { { M = { "props_c17/furnituremattress001a" }, X = 0, Y = 112, Size = 76, W = 38, Stage = 5 } } },
		barr = { Parts = { { M = "props_debris/barricade_tall01a", X = 0, Y = 0, Stage = 4 } } }, -- junk dragged into a heap
		wreck = { Parts = {}, Decor = { { M = WRECK, X = 0, Y = 0, Size = 190, W = 90, Stage = 4 }, { M = { "props_vehicles/carparts_tire01a" }, X = 0, Y = 70, Size = 40, Stage = 5 } } },
		hive = { Parts = { { M = "props_wasteland/antlionhill", X = 0, Y = 0, Stage = 4 }, { M = "props_wasteland/rockgranite02a", X = 0, Y = 210, Stage = 3 } } },
		spire = { Parts = { { M = "props_wasteland/rockgranite64b", X = 0, Y = 0, Stage = 4 } } },
		rocks = { Parts = { { M = "props_wasteland/rockgranite01a", X = 0, Y = 0, Stage = 3 } } },
		spur = { Parts = { { M = "props_wasteland/rockgranite02b", X = 0, Y = 0, Stage = 4 } } },
		crag = { Parts = { { M = "props_wasteland/rockgranite02a", X = 0, Y = 0, Stage = 3 } } },
		scraps = { Parts = { { M = "props_debris/broken_pile001a", X = 0, Y = 0, Stage = 3 } } },
		stone = { Parts = { { M = "props_canal/rock_riverbed02a", X = 0, Y = 0, Stage = 3 } } },
	},
	Recipes = {
		blufor = {
			[0] = { hq = { R("back", "tarp"), R("edge", "jersey"), R("edge", "jersey"), R("any", "flood"), R("any", "dump") },
				house = { R("back", "lean"), R("edge", "jersey"), R("any", "flood") }, depot = { R("back", "tarp"), R("any", "dump"), R("edge", "jersey") },
				workshop = { R("any", "truck"), R("back", "tarp"), R("edge", "jersey"), R("any", "flood") } },
			[1] = { hq = { R("back", "box"), R("any", "tarp"), R("edge", "pill"), R("edge", "jersey"), R("edge", "chain"), R("any", "flood"), R("any", "dump") },
				house = { R("back", "shed", "lean"), R("edge", "jersey"), R("any", "flood"), R("any", "dump") },
				depot = { R("back", "can"), R("edge", "jersey"), R("any", "flood") }, workshop = { R("back", "box"), R("any", "truck"), R("edge", "chain"), R("any", "flood") } },
			[2] = { hq = { R("back", "box"), R("any", "can"), R("edge", "jersey"), R("edge", "chain"), R("front", "jersey"), R("any", "flood"), R("any", "flood"), R("any", "truck") },
				house = { R("back", "shed", "lean"), R("edge", "jersey"), R("edge", "chain"), R("any", "flood") },
				depot = { R("back", "can"), R("any", "dump"), R("edge", "jersey"), R("any", "flood") },
				workshop = { R("back", "box"), R("any", "truck"), R("edge", "chain"), R("edge", "jersey"), R("any", "flood") } },
		},
		opfor = {
			[0] = { hq = { R("back", "lean", "shed"), R("edge", "rubble", "saw"), R("edge", "junk", "saw"), R("any", "burn"), R("any", "dump") },
				house = { R("back", "lean", "shed"), R("edge", "saw", "junk"), R("any", "burn") }, depot = { R("back", "tarp"), R("any", "dump"), R("edge", "saw", "rubble") },
				workshop = { R("any", "truck"), R("back", "lean"), R("edge", "rubble", "scrap"), R("any", "burn") } },
			[1] = { hq = { R("back", "box"), R("any", "shed"), R("edge", "pill"), R("edge", "rubble"), R("edge", "scrap", "jersey"), R("any", "burn"), R("any", "truck") },
				house = { R("back", "shed", "lean"), R("edge", "rubble", "scrap"), R("any", "dump", "burn") },
				depot = { R("back", "can"), R("edge", "rubble"), R("any", "dump") }, workshop = { R("back", "box"), R("any", "truck"), R("edge", "scrap"), R("any", "burn") } },
			[2] = { hq = { R("back", "box"), R("any", "shed"), R("edge", "rubble"), R("edge", "scrap"), R("front", "rubble"), R("any", "burn"), R("any", "truck") },
				house = { R("back", "shed", "lean"), R("edge", "rubble"), R("edge", "jersey"), R("any", "burn") },
				depot = { R("back", "can"), R("edge", "rubble"), R("any", "dump"), R("any", "burn") },
				workshop = { R("back", "box"), R("any", "truck"), R("edge", "scrap"), R("edge", "rubble"), R("any", "park") } },
		},
		zombies = {
			[0] = { hq = { R("back", "heap"), R("edge", "pile", "rubble"), R("edge", "wreck"), R("any", "burn"), R("front", "barr") },
				house = { R("back", "barr"), R("edge", "scraps"), R("any", "burn") }, depot = { R("back", "pile"), R("edge", "barr"), R("any", "wreck") },
				workshop = { R("back", "heap"), R("edge", "pile"), R("any", "wreck"), R("edge", "barr") } },
			[1] = { hq = { R("back", "heap"), R("edge", "rubble", "pile"), R("edge", "wreck"), R("edge", "wreck"), R("any", "pile"), R("any", "barr"), R("any", "burn") },
				house = { R("back", "barr"), R("edge", "scraps"), R("any", "scraps"), R("any", "bins", "burn") },
				depot = { R("back", "rubble", "pile"), R("edge", "barr"), R("any", "wreck"), R("any", "scraps") },
				workshop = { R("back", "heap"), R("edge", "rubble", "pile"), R("any", "wreck"), R("edge", "barr"), R("any", "wreck") } },
			[2] = { hq = { R("back", "heap"), R("edge", "rubble", "pile"), R("edge", "wreck"), R("edge", "wreck"), R("front", "rubble"), R("any", "pile"), R("any", "barr"), R("any", "burn") },
				house = { R("back", "barr"), R("edge", "scraps"), R("edge", "scraps"), R("any", "bins") },
				depot = { R("back", "rubble", "pile"), R("edge", "barr"), R("any", "wreck"), R("any", "scraps"), R("any", "burn") },
				workshop = { R("back", "heap"), R("edge", "rubble", "pile"), R("any", "wreck"), R("edge", "barr"), R("any", "wreck"), R("any", "scraps") } },
		},
		antlions = {
			[0] = { hq = { R("back", "hive"), R("edge", "rocks"), R("edge", "stone"), R("any", "spire") },
				house = { R("back", "spur"), R("edge", "crag"), R("any", "crag", "spire") }, depot = { R("back", "spire"), R("edge", "rocks", "crag"), R("any", "stone") },
				workshop = { R("back", "hive"), R("edge", "stone"), R("any", "spire") } },
			[1] = { hq = { R("back", "hive"), R("edge", "rocks"), R("edge", "rocks"), R("any", "spire"), R("any", "stone") },
				house = { R("back", "spur"), R("edge", "crag"), R("any", "spire"), R("any", "crag") },
				depot = { R("back", "spire"), R("edge", "rocks", "crag"), R("any", "spire"), R("any", "stone") }, workshop = { R("back", "hive"), R("edge", "rocks"), R("any", "spire"), R("any", "stone") } },
			[2] = { hq = { R("back", "hive"), R("edge", "rocks"), R("edge", "rocks"), R("front", "spire"), R("any", "spire"), R("any", "stone"), R("any", "stone") },
				house = { R("back", "spur"), R("edge", "crag"), R("edge", "crag"), R("any", "spire") },
				depot = { R("back", "spire"), R("edge", "rocks", "crag"), R("any", "spire"), R("any", "stone"), R("any", "crag") },
				workshop = { R("back", "hive"), R("edge", "rocks"), R("edge", "stone"), R("any", "spire"), R("any", "spire") } },
		},
	},
}
-- Their looks (sv_kits.lua K.STYLES, K.TEX say what each field means). The creatures light nothing.
local DUST = { "nature/dirtfloor006a", "nature/dirtfloor005c" }
K.STYLES.blufor = { H = 1, Ordered = true, Dress = { "models/props_c17/concrete_barrier001a.mdl", "models/props_junk/trafficcone001a.mdl", "models/props_junk/wood_crate001a.mdl" },
	Paint = { [2] = { 92, 94, 90 }, [3] = { 70, 76, 58 }, [4] = { 96, 102, 80 }, [5] = { 64, 70, 54 } }, Life = { Glow = { 255, 236, 200 } } }
K.STYLES.opfor = { H = 0.85, Rough = true, Dress = { "models/props_c17/oildrum001.mdl", "models/props_vehicles/carparts_tire01a.mdl", "models/props_debris/broken_pile001a.mdl" },
	Salvage = { { 104, 96, 80 }, { 86, 80, 70 }, { 120, 92, 60 }, { 74, 82, 64 } }, Life = { Glow = { 255, 150, 70 } } }
K.STYLES.zombies = { H = 0.8, Rough = true, Dress = { "models/props_debris/broken_pile001a.mdl", "models/props_vehicles/carparts_tire01a.mdl", "models/props_junk/garbage128_composite001a.mdl" },
	Salvage = { { 70, 64, 56 }, { 58, 54, 50 }, { 84, 70, 58 } } }
K.STYLES.antlions = { H = 0.8, Rough = true, Dress = { "models/props_wasteland/rockgranite03a.mdl", "models/props_wasteland/rockgranite03b.mdl" },
	Salvage = { { 150, 128, 92 }, { 130, 112, 84 } } }
K.TEX.blufor = { [2] = { "concrete/concretefloor001a" }, [3] = { "metal/metalwall026a" }, [4] = { "metal/metalwall085a" }, [5] = { "metal/metalroof005a" } }
K.TEX.opfor = { Patch = true, [2] = DUST, [3] = { "wood/woodbeam001a", "wood/woodwall009a" }, [4] = { "wood/woodwall009a", "metal/metalwall085a" },
	[5] = { "metal/metalroof005a", "metal/metalroof002a" } }
K.TEX.zombies = { [2] = DUST, [3] = { "wood/woodbeam001a" }, [4] = { "metal/metalwall085a" }, [5] = { "metal/metalroof002a" } }
K.TEX.antlions = { [2] = { "nature/sandfloor010a", "nature/dirtfloor006a" }, [3] = DUST, [4] = DUST, [5] = DUST }

-- The server loads every model a field build draws, once settlements are on (sv_colony_run.lua): a client cannot add to
-- the model precache table, and its util.IsValidModel is false for a stock model nothing loaded yet (it would draw as its box).
if SERVER then
	local list = {}
	TW.WarmLater.colony = { Models = list }
	for name in pairs(SIZE) do list[#list + 1] = "models/" .. name .. ".mdl" end
	for _, set in pairs(K.FIELD) do
		for _, def in pairs(set) do
			for _, e in ipairs(def.Decor or {}) do for _, name in ipairs(e.M) do list[#list + 1] = "models/" .. name .. ".mdl" end end
		end
	end
	for _, e in ipairs(K.FIELD_SITE) do list[#list + 1] = "models/" .. e.M[1] .. ".mdl" end
end

return K
