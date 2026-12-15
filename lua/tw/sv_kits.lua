-- Building kits: what a settlement builds, as structure templates (sv_structure.lua). Every kit is one storey drawn by
-- one rule: a foundation slab, corner posts (the frame), walls with a door gap in the front (+x) wall, and a roof, so
-- each stage is a visible jump. Footprints are whole multiples of GRID, so kits line up and leave equal gaps. A kit
-- also says what it gives (beds, job slots), how tough its pieces are, and what ground the placer should look for.
-- The numbers are tunable data, not measured (dev/reports/Living civilization sandbox design.md).
TW = TW or {}
local K = TW.Kits or {}
TW.Kits = K

K.GRID, K.SLAB, K.WALL, K.DOOR = 256, 8, 8, 96 -- footprint unit, slab and wall thickness, door width
local FOUNDATION, FRAME, WALLS, DONE = 2, 3, 4, 5

-- Kind = { cells across x and y, wall height, cost, piece HP, beds, jobs, placer weights }
K.DEFS = {
	hq       = { W = 2, D = 2, H = 192, Cost = 40, HP = 800, Beds = 4, Jobs = { builder = 1 }, Want = { Slope = 1, Height = 0.5, Road = 0, Centre = 2, CentreAt = 0, CentreSpread = 512 } },
	house    = { W = 1, D = 1, H = 128, Cost = 20, HP = 300, Beds = 4, Jobs = {}, Want = { Slope = 1, Road = 1, RoadAt = 256, RoadSpread = 512, Centre = 1, CentreAt = 512, CentreSpread = 384 } },
	depot    = { W = 1, D = 2, H = 160, Cost = 30, HP = 400, Beds = 0, Jobs = { carrier = 2 }, Want = { Slope = 1, Road = 1, RoadAt = 128, RoadSpread = 384 } },
	workshop = { W = 2, D = 2, H = 160, Cost = 40, HP = 500, Beds = 0, Jobs = { mechanic = 2 }, Want = { Slope = 1, Road = 0.5, RoadAt = 384 } },
}

local function Piece(list, x, y, z, hx, hy, hz, stage, hp, role)
	list[#list + 1] = { X = x, Y = y, Z = z, HX = hx, HY = hy, HZ = hz, Stage = stage, HP = hp, Role = role }
end

-- How each side builds (buildings are the side's own and lore-grounded). Keyed by the faction's Look (sh_factions.lua). H scales the wall height; Paint is the colour of each stage
-- (2 foundation .. 5 roof) or, with Salvage, a list each piece draws from; Ribs puts that many structural ribs on each long
-- wall, rising RibRise over the roof; Crown raises a block on the roof; Rough makes walls uneven and the roof loose
-- planks, some missing. Salvage and Patch pick per building and stage, never per piece: a shack is one salvaged material
-- (a patchwork per piece looks "duct taped together"). Every piece stays inside the kit's footprint, so placing, overlap and routes are the same.
-- Dress: the stock models the side spreads round its buildings as they rise (client only, tw_structure.lua), Ordered in
-- an aligned ring or scattered. Life: how a finished building shows it is lived in (client only, cl_structure_life.lua):
-- its window Glow colour and its Beacon, a "beam" of light, seen from across the map.
K.STYLES = {
	combine = { H = 1.35, Ribs = 3, RibRise = 56, Crown = true, Ordered = true,
		Dress = { "models/props_combine/combine_barricade_short01a.mdl", "models/props_combine/combine_barricade_short02a.mdl",
			"models/props_combine/combine_barricade_med01a.mdl", "models/props_combine/combine_light001a.mdl" },
		Paint = { [2] = { 64, 68, 74 }, [3] = { 44, 50, 60 }, [4] = { 92, 98, 108 }, [5] = { 36, 40, 48 } },
		Life = { Glow = { 120, 200, 255 }, Beacon = "beam" } },
	police = { H = 1.15, Ribs = 2, RibRise = 24, Ordered = true,
		Dress = { "models/props_wasteland/barricade001a.mdl", "models/props_wasteland/barricade002a.mdl", "models/props_c17/concrete_barrier001a.mdl" },
		Paint = { [2] = { 96, 98, 100 }, [3] = { 58, 66, 80 }, [4] = { 140, 144, 148 }, [5] = { 54, 60, 72 } },
		Life = { Glow = { 200, 220, 255 }, Beacon = "beam" } },
	rebels = { H = 0.85, Rough = true,
		Dress = { "models/props_junk/wood_crate001a.mdl", "models/props_junk/wood_crate002a.mdl", "models/props_c17/oildrum001.mdl",
			"models/props_debris/wood_board04a.mdl", "models/props_vehicles/carparts_tire01a.mdl", "models/props_junk/cardboard_box001a.mdl" },
		Salvage = { { 120, 84, 52 }, { 98, 70, 46 }, { 140, 70, 40 }, { 170, 160, 136 }, { 82, 96, 70 }, { 110, 104, 96 } },
		Life = { Glow = { 255, 170, 80 } } },
}

K.DEFAULT_STYLE = "rebels" -- what a side whose look has no style of its own builds: a salvage camp
--- The style key for a faction Look, or nil (the plain kit).
function K.StyleFor(look) return type(look) == "string" and K.STYLES[look] and look or nil end
--- The style a side named Style (a faction's Build or Look) builds in: its own, else DEFAULT_STYLE; nil stays the plain kit.
function K.BuildStyle(style) return K.StyleFor(style) or (type(style) == "string" and style ~= "" and K.DEFAULT_STYLE) or nil end

-- A number in [0, 1) from Seed and I, the same on every machine (Seed is at most 65535, so no precision is lost).
local function Roll(seed, i) return ((seed * 7919 + i * 104729 + 12345) % 65521) / 65521 end
K.Roll = Roll

-- The pieces of a W x D cell, H tall building around its own origin (the centre of its floor), in Style (nil: plain),
-- varied by Seed.
local function Pieces(def, style, seed, kind)
	local st = style and K.STYLES[style]
	seed = seed or 0
	local hx, hy, h, t, hp, list = def.W * K.GRID / 2, def.D * K.GRID / 2, def.H * (st and st.H or 1), K.WALL / 2, def.HP, {}
	local zWall = K.SLAB + h / 2
	Piece(list, 0, 0, K.SLAB / 2, hx, hy, K.SLAB / 2, FOUNDATION, hp, "slab")
	local parts = K.Field and K.Field(style, kind, seed) -- the side's field build (sv_kits_field.lua): each part's own bounds
	if parts then
		list[1].Ghost = true -- a field build stands on the ground itself; each group is seated on it (TW.Structure.SeatPieces)
		for _, part in ipairs(parts) do
			local turned = part.Yaw % 180 == 90
			Piece(list, part.X, part.Y, K.SLAB + part.Z + part.SZ / 2, (turned and part.SY or part.SX) / 2, (turned and part.SX or part.SY) / 2,
				part.SZ / 2, part.Stage, hp, part.Role)
			list[#list].Group = part.Group or 0 -- a hand layout is one group
		end
		return list
	end
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do Piece(list, sx * (hx - t), sy * (hy - t), zWall, t, t, h / 2, FRAME, hp, "post") end
	end
	-- Walls run between the posts; the front wall is two pieces either side of the door.
	local side = hx - 2 * t
	local rough = st and st.Rough
	-- A wall piece; a rough one sags to a seeded 92-100 % of the height, still on the slab and under the roof.
	local function Wall(x, y, wx, wy, k)
		local wh = rough and h * (0.92 + 0.08 * Roll(seed, k)) or h
		Piece(list, x, y, K.SLAB + wh / 2, wx, wy, wh / 2, WALLS, hp, "wall")
	end
	Wall(0, hy - t, side, t, 1)
	Wall(0, -(hy - t), side, t, 2)
	Wall(-(hx - t), 0, t, hy - 2 * t, 3)
	local jamb = (hy - 2 * t - K.DOOR / 2) / 2 -- half length of each front piece
	for k, sy in ipairs({ -1, 1 }) do Wall(hx - t, sy * (K.DOOR / 2 + jamb), t, jamb, 3 + k) end
	local roofZ = K.SLAB + h + K.SLAB / 2
	if rough then -- loose planks across the width at uneven heights, a seeded one left off
		for k = 1, 3 do
			if Roll(seed, 10 + k) > 0.2 or k == 2 then
				Piece(list, -hx + hx * (2 * k - 1) / 3, 0, roofZ - 6 * Roll(seed, 20 + k), hx / 3 - 6, hy, K.SLAB / 2, DONE, hp, "roof")
			end
		end
	else
		Piece(list, 0, 0, roofZ, hx, hy, K.SLAB / 2, DONE, hp, "roof")
	end
	if st and st.Ribs then -- ribs on both long walls, rising over the roof: the frame of an ordered machine
		local rise = st.RibRise or 0
		for k = 1, st.Ribs do
			local x = -side + 2 * side * k / (st.Ribs + 1)
			for _, sy in ipairs({ -1, 1 }) do Piece(list, x, sy * (hy - t), K.SLAB + (h + rise) / 2, 2 * t, t, (h + rise) / 2, FRAME, hp, "rib") end
		end
	end
	if st and st.Crown then Piece(list, 0, 0, roofZ + K.SLAB / 2 + 16, hx * 0.4, hy * 0.4, 16, DONE, hp, "crown") end
	return list
end

-- Surfaces (flat-colour boxes look awful): stock HL2 textures per stage, each a list of candidates
-- the client takes the first existing one from (a missing texture falls back to the next, then to plain paint). Patch
-- rotates the list per building, so each rebel shack is its own salvage (boards, plaster, brick or tin), all of a piece.
local CONCRETE = { "concrete/concretefloor001a", "concrete/concretefloor011a", "concrete/concretefloor028a" }
K.TEX = {
	combine = { [2] = CONCRETE,
		[3] = { "metal/metalwall026a", "metal/metalfloor001a", "metal/citadel_metalwall072a" },
		[4] = { "metal/citadel_metalwall063a", "metal/metalwall085a", "metal/metalwall026a", "metal/metalwall001a" },
		[5] = { "metal/metalfloor001a", "metal/metalwall026a" } },
	police = { [2] = CONCRETE,
		[3] = { "metal/metalwall026a", "metal/metalwall001a" },
		[4] = { "concrete/concretewall071a", "concrete/concretewall001a", "concrete/concretewall008a" },
		[5] = { "concrete/concretefloor001a", "metal/metalroof005a" } },
	rebels = { Patch = true, [2] = CONCRETE,
		[3] = { "wood/woodbeam001a", "wood/woodwall009a", "wood/woodfloor007a" },
		[4] = { "wood/woodwall009a", "plaster/plasterwall024c", "brick/brickwall001a", "wood/woodwall011a", "metal/metalwall085a",
			"plaster/plasterwall030a" },
		[5] = { "metal/metalroof005a", "metal/metalroof002a", "wood/woodshingles001a", "wood/woodfloor007a" } },
}

--- The texture candidates for piece I (stage Stage) of a building in Style, varied by Seed; nil for plain paint.
function K.Tex(style, i, stage, seed)
	if i == 1 and K.CAMP_GROUND and K.FIELD_RECIPES and K.FIELD_RECIPES[style] and K.TierOf(seed) == 0 then return K.CAMP_GROUND end
	local set = style and K.TEX[style]
	local list = set and set[stage]
	if not list then return nil end
	if not set.Patch then return list end
	local first, out = 1 + math.floor(Roll(seed or 0, 600 + stage) * #list), {}
	for k = 0, #list - 1 do out[#out + 1] = list[(first + k - 1) % #list + 1] end
	return out
end

--- The colour of piece I (stage Stage) of a building in Style, varied by Seed; nil for the plain kit's own paint.
function K.Paint(style, i, stage, seed)
	local st = style and K.STYLES[style]
	if not st then return nil end
	if st.Salvage then return st.Salvage[1 + math.floor(Roll(seed or 0, 100 + stage) * #st.Salvage)] end
	return st.Paint and st.Paint[stage]
end


-- Skins (the box shapes are ugly). The pieces stay boxes for physics, routes
-- and damage; a client draws stock HL2 models instead. Names are "folder/model" under models/, each a candidate list the
-- client takes the first existing one from, so a missing model leaves the textured box. Wall = per wall piece, tiled
-- Tile units long and stretched to the piece (Depth thick); Mix picks a different candidate per tile, Jitter turns tiles
-- by up to that many degrees (a scrap side builds crooked). Extras = single props at a footprint fraction (Fx, Fy of the
-- half sizes) plus Ox, Oy units, standing on the Floor or the Roof, scaled evenly so the longest side is Size, from
-- Stage on; Yaw is added to the building's facing (the door is on its +x side).
K.SKIN = {
	combine = { Wall = { "props_combine/combineinnerwall001a", "props_combine/combineinnerwall001c", "props_combine/combine_barricade_tall01a" },
		Tile = 128, Depth = 24,
		Extras = {
			any = { { M = { "props_combine/combine_light001a", "props_combine/combine_light002a" }, Fx = 1, Fy = -1, Ox = 14, Oy = -24, Z = "floor", Size = 72, Stage = 4 },
				{ M = { "props_combine/combine_light001a", "props_combine/combine_light002a" }, Fx = 1, Fy = 1, Ox = 14, Oy = 24, Z = "floor", Size = 72, Stage = 4 } },
			hq = { { M = { "props_combine/combinetower001", "props_combine/combine_generator01" }, Fx = 0, Fy = 0, Z = "roof", Size = 260, Stage = 5 } },
			depot = { { M = { "props_combine/combine_generator01", "props_combine/combine_dispenser" }, Fx = 0, Fy = 0, Z = "roof", Size = 110, Stage = 5 } },
			workshop = { { M = { "props_combine/combinethumper002", "props_combine/combinethumper001a" }, Fx = 0, Fy = 0, Z = "roof", Size = 190, Stage = 5 } },
			house = { { M = { "props_combine/pipes01_cluster02a", "props_combine/pipes01_single01a" }, Fx = -0.6, Fy = 0, Z = "roof", Size = 120, Stage = 5 } },
		} },
	police = { Wall = { "props_debris/concrete_wall01a", "props_debris/concrete_wall02a", "props_combine/combine_barricade_tall03a" },
		Tile = 128, Depth = 20,
		Extras = {
			any = { { M = { "props_c17/lamppost03a_on", "props_c17/lamppost03a_off" }, Fx = 1, Fy = 1, Ox = 30, Oy = 30, Z = "floor", Size = 150, Stage = 4 } },
			hq = { { M = { "props_combine/combine_booth_med01a" }, Fx = 1, Fy = -1, Ox = 50, Oy = -40, Z = "floor", Size = 110, Stage = 4 } },
		} },
	rebels = { Wall = { "props_debris/metal_panel01a", "props_debris/plaster_wall001a", "props_debris/metal_panel02a", "props_debris/concrete_wall02a",
			"props_debris/plaster_wall002a" },
		Tile = 96, Depth = 14, Mix = true, Jitter = 5,
		Extras = {
			any = { { M = { "props_junk/wood_crate001a", "props_junk/wood_crate002a" }, Fx = 1, Fy = 1, Ox = 40, Oy = 30, Z = "floor", Size = 40, Stage = 4, Yaw = 20 },
				{ M = { "props_c17/oildrum001", "props_junk/metalbucket01a" }, Fx = 1, Fy = -1, Ox = 38, Oy = -34, Z = "floor", Size = 44, Stage = 4 } },
			hq = { { M = { "props_c17/lamppost03a_on", "props_c17/signpole001" }, Fx = -0.7, Fy = 0.7, Z = "roof", Size = 170, Stage = 5 } },
			house = { { M = { "props_wasteland/chimneypipe01a", "props_wasteland/chimneypipe02a" }, Fx = -0.5, Fy = -0.5, Z = "roof", Size = 120, Stage = 5 } },
			depot = { { M = { "props_junk/trashdumpster01a", "props_junk/wood_pallet001a" }, Fx = 0.2, Fy = 1, Oy = 50, Z = "floor", Size = 90, Stage = 4 } },
			workshop = { { M = { "props_c17/factorymachine01", "props_wasteland/gear01" }, Fx = 0, Fy = 1, Oy = 60, Z = "floor", Size = 110, Stage = 4 },
				{ M = { "props_wasteland/chimneypipe02a", "props_wasteland/chimneypipe01b" }, Fx = -0.6, Fy = 0.5, Z = "roof", Size = 150, Stage = 5 } },
		} },
}

--- The model slots of a structure St (TW.Structure.New of K.Def) in its own frame, or an empty list for a plain kit.
--- Each slot: Models (candidates, "folder/model"), X, Y, Z (centre; the base for Fit "uniform"), Yaw, Stage, and for Fit
--- "box" L, D, H (along, across, tall: stretched to fit) and Piece (the wall piece it draws), for "uniform" Size; Until,
--- when set, is the last stage it stands at. At most
--- MAX_SLOTS; deterministic in Seed.
K.MAX_SLOTS = 48
function K.Slots(st)
	local def, out = st and st.Style and K.DEFS[st.Kind], {}
	if not def then return out end
	local skin, seed = K.SKIN[st.Style], st.Seed or 0
	local parts = K.Field and K.Field(st.Style, st.Kind, seed)
	if parts then -- a field build: each model part draws its own piece (piece 1 is the slab), at its natural size
		for k, part in ipairs(parts) do
			if part.M and #out < K.MAX_SLOTS then
				local long = part.SX >= part.SY
				out[#out + 1] = { Models = { part.M }, Fit = "box", Piece = k + 1, Group = part.Group or 0, Stage = part.Stage, X = part.X, Y = part.Y,
					Z = K.SLAB + part.Z + part.SZ / 2, Yaw = part.Yaw + (long and 0 or 90), L = long and part.SX or part.SY,
					D = long and part.SY or part.SX, H = part.SZ }
			end
		end
		for _, e in ipairs(K.FieldDecor(st.Style, st.Kind, seed)) do
			if #out >= K.MAX_SLOTS then break end
			out[#out + 1] = { Models = e.M, Fit = "uniform", Size = e.Size, Group = e.Group or 0, Stage = e.Stage, X = e.X, Y = e.Y, Z = K.SLAB + (e.Z or 0), Yaw = e.Yaw or 0 }
		end
		for _, e in ipairs(K.FIELD_SITE or {}) do -- the builder's yard: Until hides it once the walls go up
			if #out >= K.MAX_SLOTS then break end
			out[#out + 1] = { Models = e.M, Fit = "uniform", Size = e.Size, Stage = K.SITE_FROM, Until = K.SITE_UNTIL, X = e.X, Y = e.Y,
				Z = K.SLAB + e.Z, Yaw = e.Yaw }
		end
		return out
	end
	if not skin then return out end -- a side with only field builds has no wall skin
	for i, p in ipairs(st.Pieces) do
		if p.Role == "wall" and #out < K.MAX_SLOTS then
			local alongX = p.HX >= p.HY
			local len = 2 * (alongX and p.HX or p.HY)
			local n = math.max(1, math.floor(len / skin.Tile + 0.5))
			for k = 1, n do
				if #out >= K.MAX_SLOTS then break end
				local at = -len / 2 + (k - 0.5) * len / n
				local roll = Roll(seed, 700 + i * 8 + k)
				local models = skin.Wall
				if skin.Mix then -- rotate the list so each tile starts from a different candidate
					models = {}
					local first = math.floor(roll * #skin.Wall)
					for j = 0, #skin.Wall - 1 do models[#models + 1] = skin.Wall[(first + j) % #skin.Wall + 1] end
				end
				local jitter = skin.Jitter and (Roll(seed, 900 + i * 8 + k) - 0.5) * 2 * skin.Jitter or 0
				out[#out + 1] = { Models = models, Fit = "box", Piece = i, Stage = p.Stage, L = len / n, D = math.max(2 * (alongX and p.HY or p.HX), skin.Depth),
					H = 2 * p.HZ, X = p.X + (alongX and at or 0), Y = p.Y + (alongX and 0 or at), Z = p.Z, Yaw = (alongX and 0 or 90) + jitter }
			end
		end
	end
	local hx, hy = def.W * K.GRID / 2, def.D * K.GRID / 2
	local style = K.STYLES[st.Style]
	local h = def.H * (style and style.H or 1)
	local floor, roof = K.SLAB, K.SLAB + h + K.SLAB
	for _, list in ipairs({ skin.Extras.any or {}, skin.Extras[st.Kind] or {} }) do
		for _, e in ipairs(list) do
			if #out >= K.MAX_SLOTS then break end
			out[#out + 1] = { Models = e.M, Fit = "uniform", Size = e.Size, Stage = e.Stage, X = e.Fx * hx + (e.Ox or 0), Y = e.Fy * hy + (e.Oy or 0),
				Z = e.Z == "roof" and roof or floor, Yaw = e.Yaw or 0 }
		end
	end
	return out
end

K.Templates = {}
for kind, def in pairs(K.DEFS) do K.Templates[kind] = { Kind = kind, Cost = def.Cost, Pieces = Pieces(def) } end

--- The kit definition for Kind, or nil.
function K.Get(kind) return K.DEFS[kind] end

K.DROP_MAX = 512 -- the deepest plinth a kit stands on (the placer's MaxSlope keeps real drops far under it)

--- A structure definition (for TW.Structure.New) of Kind at (X, Y, Z) facing Yaw, owned by Owner; nil for an unknown kind.
--- Drop (optional): how far the ground falls under the footprint below Z (the placer's site.Drop). The foundation slab
--- then reaches down that far as a plinth, so a building on a slope stands on the ground at every corner instead of
--- hanging over it (measured: corners 71-99 u in the air on gm_tankmania).
--- Style (optional, a K.STYLES key) and Seed (optional, 0-65535) give the side's own build of the kit.
function K.Def(kind, x, y, z, yaw, owner, drop, style, seed)
	local template = K.Templates[kind]
	if not template then return nil end
	drop = type(drop) == "number" and drop == drop and math.min(K.DROP_MAX, math.max(0, drop)) or 0
	style = K.BuildStyle(style)
	seed = type(seed) == "number" and seed == seed and math.floor(math.min(65535, math.max(0, seed))) or 0
	local pieces = style and Pieces(K.DEFS[kind], style, seed, kind) or template.Pieces
	if drop > 0 then
		local copy = {} -- pure Lua: the headless tests load this file too
		for i, p in ipairs(pieces) do copy[i] = { X = p.X, Y = p.Y, Z = p.Z, HX = p.HX, HY = p.HY, HZ = p.HZ, Stage = p.Stage, HP = p.HP, Role = p.Role, Group = p.Group, Ghost = p.Ghost } end
		pieces = copy
		local slab = pieces[1] -- the foundation slab is the first piece of every kit (Pieces)
		slab.Z, slab.HZ = (K.SLAB - drop) / 2, (K.SLAB + drop) / 2
	end
	local field = style and K.Field(style, kind, seed)
	return { Kind = kind, Owner = owner, Cost = template.Cost, X = x, Y = y, Z = z, Yaw = yaw, Pieces = pieces, Drop = drop, Style = style, Seed = seed,
		Doors = field and (K.FieldDoors and K.FieldDoors(style, kind, seed) or {}) or K.PlainDoors(kind, style) }
end

--- The doors of the plain kit of Kind (in Style, for its wall height): the gap in the front (+x) wall, its floor on the slab.
function K.PlainDoors(kind, style)
	local def, look = K.DEFS[kind], style and K.STYLES[style]
	if not def then return {} end
	return { { X = def.W * K.GRID / 2 - K.WALL / 2, Y = 0, Z = K.SLAB, W = K.DOOR, H = def.H * (look and look.H or 1), Yaw = 0 } }
end

--- The door's world point of a placed structure St of a known kind: the middle of the front wall's gap, on the slab.
function K.Door(st)
	local def = K.DEFS[st.Kind]
	if not def then return nil end
	local a = math.rad(st.Yaw)
	local reach = def.W * K.GRID / 2
	return st.X + reach * math.cos(a), st.Y + reach * math.sin(a), st.Z + K.SLAB
end
