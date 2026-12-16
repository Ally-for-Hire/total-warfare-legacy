-- Building kits (lua/tw/sv_kits.lua): every kit is a valid structure that shows something new at each stage, sits on
-- the footprint grid, keeps its door open, and is a site the placer accepts on flat ground.
return function(check, root)
	dofile(root .. "lua/tw/sv_structure.lua")
	dofile(root .. "lua/tw/sv_placer.lua")
	dofile(root .. "lua/tw/sv_kits.lua")
	dofile(root .. "lua/tw/sv_kits_field.lua")
	dofile(root .. "lua/tw/sv_kits_gen.lua")
	local s, p, k = TW.Structure, TW.Placer, TW.Kits
	local flat = function() return 0, false, false end

	local kinds = {}
	for kind in pairs(k.DEFS) do kinds[#kinds + 1] = kind end
	table.sort(kinds)
	check(#kinds == 4, "kits: four kits (" .. table.concat(kinds, ",") .. ")")
	for _, kind in ipairs(kinds) do
		local def = k.Get(kind)
		local st = s.New(k.Def(kind, 0, 0, 0, 0, "side"))
		check(st ~= nil and st.Kind == kind and st.Owner == "side" and #st.Pieces == 11, "kits: " .. kind .. " is a structure of 11 pieces")
		-- Each stage adds pieces: slab, then four posts, then five walls, then the roof.
		local seen = {}
		for _ = 1, 4 do
			s.Work(st, def.Cost / 4)
			seen[#seen + 1] = s.Standing(st)
		end
		check(table.concat(seen, ",") == "1,5,10,11", "kits: " .. kind .. " shows new pieces at every stage (" .. table.concat(seen, ",") .. ")")
		check(s.Done(st) and st.Pieces[1].MaxHP == def.HP, "kits: " .. kind .. " is done when paid and its pieces carry the kit's HP")
		local _, _, hx, hy = s.Footprint(st)
		check(hx == def.W * k.GRID / 2 and hy == def.D * k.GRID / 2, "kits: " .. kind .. " sits on the grid (" .. hx .. " x " .. hy .. ")")
		-- The door: open in the middle of the front wall, wall either side of it.
		local doorX = hx - k.WALL / 2
		local midZ = k.SLAB + def.H / 2
		check(s.PieceAtPoint(st, doorX, 0, midZ) == nil, "kits: " .. kind .. "'s door is open")
		check(s.PieceAtPoint(st, doorX, k.DOOR / 2 - 4, midZ) == nil and s.PieceAtPoint(st, doorX, k.DOOR / 2 + 4, midZ) ~= nil,
			"kits: " .. kind .. "'s door is " .. k.DOOR .. " wide")
		check(s.PieceAtPoint(st, 0, 0, midZ) == nil, "kits: " .. kind .. " is hollow")
		local score = p.Score(st, 0, 0, 0, { Probe = flat, Want = def.Want })
		check(score > 0, "kits: the placer takes " .. kind .. " on flat ground (" .. score .. ")")
	end
	check(k.DOOR >= 64, "kits: a door lets two soldiers pass side by side")

	check(k.Def("castle", 0, 0, 0, 0) == nil, "kits: an unknown kind has no definition")
	-- Two structures of one kit share no piece tables: damage to one leaves the other whole.
	local a, b = s.New(k.Def("house", 0, 0, 0, 0)), s.New(k.Def("house", 1000, 0, 0, 0))
	s.Work(a, 1e6) s.Work(b, 1e6)
	s.Damage(a, 11, 1e9)
	check(a.Stage == 4 and b.Stage == 5 and b.Pieces[11].HP > 0, "kits: built structures do not share pieces")
	local dx, dy, dz = k.Door(s.New(k.Def("house", 100, 50, 10, 90)))
	check(math.abs(dx - 100) < 1e-6 and math.abs(dy - (50 + k.GRID / 2)) < 1e-6 and dz == 10 + k.SLAB, "kits: the door turns with the yaw")
	check(k.Door({ Kind = "castle" }) == nil, "kits: an unknown kind has no door")

	-- One building, one material, never a patchwork: every piece of a stage takes
	-- the same texture and colour, rolled from the building's seed; buildings still differ from each other.
	local function Looks(seed)
		local house = s.New(k.Def("house", 0, 0, 0, 0, "side", nil, "rebels", seed))
		local tex, paint = {}, {}
		for i, piece in ipairs(house.Pieces) do
			if piece.Stage == 4 then
				tex[(k.Tex("rebels", i, 4, seed) or {})[1] or "-"] = true
				local c = k.Paint("rebels", i, 4, seed) or {}
				paint[table.concat(c, ",")] = true
			end
		end
		local nt, np = 0, 0
		for _ in pairs(tex) do nt = nt + 1 end
		for _ in pairs(paint) do np = np + 1 end
		return nt, np, next(tex), next(paint)
	end
	local nt, np = Looks(4301)
	check(nt == 1 and np == 1, "kits: a rebel building's walls share one texture and one colour (" .. nt .. ", " .. np .. ")")
	local differ = false
	local _, _, t0, p0 = Looks(1)
	for seed = 2, 40 do local _, _, t1, p1 = Looks(seed) if t1 ~= t0 or p1 ~= p0 then differ = true end end
	check(differ, "kits: different rebel buildings can look different")
	-- Rough walls lean and sag, but no wall leaves a gap a man could see daylight through under the roof.
	local rough = s.New(k.Def("house", 0, 0, 0, 0, "side", nil, "rebels", 77))
	local tallest, shortest = 0, math.huge
	for _, piece in ipairs(rough.Pieces) do
		if piece.Stage == 4 then tallest, shortest = math.max(tallest, piece.HZ), math.min(shortest, piece.HZ) end
	end
	check(shortest >= tallest * 0.92 - 1e-6, "kits: rough walls stand at least 92 % of the height")
	-- Field builds: only what a real war zone would build. Every side's
	-- kit is real props at their natural size. Each fits the kit's footprint, leaves the door open, shows something new at
	-- every stage, and each model part has a measured size and draws its own piece.
	for style in pairs(k.FIELD) do
		for _, kind in ipairs(kinds) do
			local def = k.Get(kind)
			local name = style .. " " .. kind
			local st = s.New(k.Def(kind, 0, 0, 0, 0, "side", nil, style, 4301))
			check(st ~= nil and #st.Pieces <= s.MAX_PIECES, "kits field: " .. name .. " is a structure")
			local hx, hy = def.W * k.GRID / 2, def.D * k.GRID / 2
			local inside, stages = true, {}
			for _, piece in ipairs(st.Pieces) do
				if math.abs(piece.X) + piece.HX > hx + 0.5 or math.abs(piece.Y) + piece.HY > hy + 0.5 then inside = false end
				stages[piece.Stage] = true
			end
			check(inside, "kits field: " .. name .. " stays inside its footprint")
			check(stages[2] and stages[3] and stages[4], "kits field: " .. name .. " shows something at foundation, frame and walls")
			local open = true
			for x = 0, hx - 1, 8 do
				for _, z in ipairs({ k.SLAB + 8, k.SLAB + 60 }) do if s.PieceAtPoint(st, x + 1, 0, z) and x > hx * 0.4 then open = false end end
			end
			check(open, "kits field: " .. name .. "'s door way is open")
			local parts, models, slots = k.Field(style, kind, 4301), 0, 0
			for _, part in ipairs(parts) do if part.M then models = models + 1 check(k.FIELD_SIZE[part.M] ~= nil, "kits field: " .. part.M .. " has a size") end end
			for _, slot in ipairs(k.Slots(st)) do if slot.Piece then slots = slots + 1 end end
			check(slots == models, "kits field: " .. name .. " draws every model part (" .. slots .. " of " .. models .. ")")
			local yard, clear = 0, true
			for _, slot in ipairs(k.Slots(st)) do
				if slot.Until then
					yard = yard + 1
					if slot.Stage > 2 or slot.Until >= 4 or math.abs(slot.X) > 110 or math.abs(slot.Y) > 110 then clear = false end
					if slot.X > 0 and math.abs(slot.Y) < 30 then clear = false end
				end
			end
			check(yard > 0 and clear, "kits field: " .. name .. " has a builder's yard from the foundation, gone by the walls, off the door way")
		end
	end
	local planks = {}
	-- the base tier is the hand shack
	for _, part in ipairs(k.Field("rebels", "house", k.SeedFor(2, 77))) do if part.M and part.M:find("fence01") then planks[part.M] = true end end
	local n = 0
	for _ in pairs(planks) do n = n + 1 end
	check(n == 1, "kits field: a shack is all one kind of plank (" .. n .. ")")
	check(k.Field("martians", "house", 1) == nil and k.Field("rebels", "castle", 1) == nil, "kits field: no field build for an unknown side or kind")
	-- Generated builds (sv_kits_gen.lua): for every side, tier and kind, many seeds each give a valid build: inside the
	-- footprint, every stage shown, the door lane clear of parts and decor, within the slot budget, and no two generated
	-- pieces inside each other. Seeds vary the layout, and the tier decides what is built.
	check(k.TierOf(k.SeedFor(0, 9)) == 0 and k.TierOf(k.SeedFor(1, 9)) == 1 and k.TierOf(k.SeedFor(2, 9)) == 2 and k.TierOf(65535) == 2
		and k.SeedFor(7, -3) == k.SeedFor(2, 3), "kits gen: the seed carries the tier, bounded")
	local bad = {}
	local function Bad(what) bad[what] = (bad[what] or 0) + 1 end
	local function Overlap(a, b)
		return math.abs(a.X - b.X) < a.HX + b.HX - 0.5 and math.abs(a.Y - b.Y) < a.HY + b.HY - 0.5 and math.abs(a.Z - b.Z) < a.HZ + b.HZ - 0.5
	end
	for style, tiers in pairs(k.FIELD_RECIPES) do
		for tier = 0, 2 do
			for kind in pairs(tiers[tier] or {}) do
				local def, shapes = k.Get(kind), {}
				local hx, hy = def.W * k.GRID / 2, def.D * k.GRID / 2
				for n = 1, 24 do
					local seed = k.SeedFor(tier, n * 211)
					local name = style .. " " .. kind .. " tier " .. tier
					local st = s.New(k.Def(kind, 0, 0, 0, 0, "side", nil, style, seed))
					local gen = k.Generate(style, kind, seed)
					if not (st and gen) then Bad(name .. " builds") else
						local stages, sig = {}, {}
						for i, piece in ipairs(st.Pieces) do
							stages[piece.Stage] = true
							if math.abs(piece.X) + piece.HX > hx + 0.5 or math.abs(piece.Y) + piece.HY > hy + 0.5 then Bad(name .. " inside") end
							if i > 1 and piece.X - piece.HX > hx * 0.4 and math.abs(piece.Y) < piece.HY and piece.Z - piece.HZ < k.SLAB + 60 then Bad(name .. " door") end
							if tier < 2 then for j = 2, i - 1 do if Overlap(piece, st.Pieces[j]) then Bad(name .. " overlap") end end end
							sig[#sig + 1] = math.floor(piece.X) .. "," .. math.floor(piece.Y)
						end
						for _, e in ipairs(gen.Decor) do
							if tier < 2 and e.X > hx * 0.25 and math.abs(e.Y) < 60 then Bad(name .. " decor in the door lane") end
							if tier < 2 and (math.abs(e.X) > hx or math.abs(e.Y) > hy) then Bad(name .. " decor inside") end
						end
						for _, part in ipairs(gen.Parts) do if part.M and not k.FIELD_SIZE[part.M] then Bad(part.M .. " size") end end
						if not (stages[2] and stages[3] and stages[4]) then Bad(name .. " stages") end
						if tier < 2 and not gen.Placed[1] then Bad(name .. " main structure placed") end
						if #k.Slots(st) > k.MAX_SLOTS or #st.Pieces > s.MAX_PIECES then Bad(name .. " budget") end
						shapes[table.concat(sig, ";")] = true
					end
				end
				local kinds = 0
				for _ in pairs(shapes) do kinds = kinds + 1 end
				if tier < 2 and kinds < 3 then Bad(style .. " " .. kind .. " tier " .. tier .. " varies (" .. kinds .. ")") end
			end
		end
	end
	local list = {}
	for what, n in pairs(bad) do list[#list + 1] = what .. " x" .. n end
	table.sort(list)
	check(#list == 0, "kits gen: every generated build is valid and varied: " .. table.concat(list, ", "))
	local function Has(tier, needle)
		for n = 1, 12 do
			for _, part in ipairs(k.Field("rebels", "hq", k.SeedFor(tier, n * 97))) do if part.M and part.M:find(needle) then return true end end
		end
		return false
	end
	check(k.Tex("rebels", 1, 2, k.SeedFor(0, 5)) == k.CAMP_GROUND and k.Tex("combine", 1, 2, k.SeedFor(0, 5)) == k.CAMP_GROUND
		and k.Tex("rebels", 1, 2, k.SeedFor(1, 5)) ~= k.CAMP_GROUND and k.Tex("rebels", 2, 3, k.SeedFor(0, 5)) ~= k.CAMP_GROUND
		and k.Tex(nil, 1, 2, k.SeedFor(0, 5)) == nil, "kits gen: a camp stands on bare ground, an outpost on its slab")
	check(not Has(0, "cargo_container") and Has(1, "cargo_container") and Has(2, "cargo_container"),
		"kits gen: a rebel camp is tin and junk; the outpost and base stand on containers")
	-- Every side builds its own way: each built-in style has a recipe for every tier and kind, a look with no style of
	-- its own builds a salvage camp, and a style with no skin still draws its field build.
	local missing = {}
	for _, style in ipairs({ "rebels", "police", "combine", "blufor", "opfor", "zombies", "antlions" }) do
		for tier = 0, 2 do
			for kind in pairs(k.DEFS) do
				local gen = k.Generate(style, kind, k.SeedFor(tier, 5)) -- a base with no recipe of its own is the hand layout
				local ok = tier == 2 and k.Field(style, kind, k.SeedFor(tier, 5)) or gen and gen.Placed[1]
				if not (k.STYLES[style] and ok) then missing[#missing + 1] = style .. " " .. kind .. " " .. tier end
			end
		end
	end
	check(#missing == 0, "kits gen: every side builds every kind at every tier: " .. table.concat(missing, ", "))
	local odd, plain = k.Def("house", 0, 0, 0, 0, "side", nil, "martians", 3), k.Def("house", 0, 0, 0, 0, "side", nil, nil, 3)
	check(k.StyleFor("martians") == nil and k.DEFAULT_STYLE == "rebels" and odd.Style == "rebels" and plain.Style == nil,
		"kits: a look with no style of its own builds the default camp; no look stays the plain kit")
	check(k.SKIN.zombies == nil and #k.Slots(s.New(k.Def("house", 0, 0, 0, 0, "side", nil, "zombies", k.SeedFor(0, 3)))) > 0,
		"kits: a side with no wall skin still draws its field build")
	local wrecks = false
	for n = 1, 12 do for _, e in ipairs(k.FieldDecor("zombies", "hq", k.SeedFor(0, n * 31))) do if e.M[1]:find("props_vehicles/car") then wrecks = true end end end
	check(wrecks, "kits gen: the horde nests among wrecked cars")
	-- Ground: a field build's slab is a ghost (the build stands on the ground), each module's pieces share a group, and
	-- every model slot says its group; the plain kit keeps its solid slab.
	local field = s.New(k.Def("hq", 0, 0, 0, 0, "side", 40, "rebels", k.SeedFor(1, 9)))
	local groups, grouped, slotsGrouped = {}, true, true
	for i, p in ipairs(field.Pieces) do
		if i > 1 then if p.Group then groups[p.Group] = true else grouped = false end end
	end
	for _, slot in ipairs(k.Slots(field)) do if slot.Piece and slot.Group ~= field.Pieces[slot.Piece].Group then slotsGrouped = false end end
	local nGroups = 0
	for _ in pairs(groups) do nGroups = nGroups + 1 end
	check(field.Pieces[1].Ghost and grouped and nGroups >= 3 and slotsGrouped and not s.New(k.Def("hq", 0, 0, 0, 0, "side", 40)).Pieces[1].Ghost,
		"kits: a field build stands on the ground in groups (" .. nGroups .. "), the plain kit on its slab")

	-- A soldier's home is a shelter he sleeps in, not stores under a tarp: every tier of an army's house has a roof and
	-- a bed under it, whatever the seed.
	local homeless = {}
	for _, style in ipairs({ "blufor", "opfor" }) do
		for tier = 0, 2 do
			for n = 1, 24 do
				local gen = k.Generate(style, "house", k.SeedFor(tier, n * 97))
				local roof, bed = false, false
				for _, p in ipairs(gen and gen.Parts or {}) do if p.Role == "roof" then roof = true end end
				for _, e in ipairs(gen and gen.Decor or {}) do
					local m = type(e.M) == "table" and table.concat(e.M, " ") or tostring(e.M)
					if m:find("mattress", 1, true) or m:find("bedframe", 1, true) then bed = true end
				end
				if not (roof and bed) then homeless[style .. " tier " .. tier] = true end
			end
		end
	end
	local hl = {}
	for what in pairs(homeless) do hl[#hl + 1] = what end
	table.sort(hl)
	check(#hl == 0, "kits: an army's home has a roof and a bed at every tier (" .. table.concat(hl, ", ") .. ")")
	-- The pillbox (sv_kits_gen.lua MOD.pill): hollow, a door a man passes, a firing slit that passes an eye and a
	-- bullet either way and blocks everything above and below it, and a roof that comes last.
	local mod = k.FIELD_MODULES.pill
	local bits = {}
	for _, part in ipairs(mod.Parts) do
		local z = part.Z or 0
		bits[#bits + 1] = { X = part.X, Y = part.Y, Z = z + part.Box[3] / 2, HX = part.Box[1] / 2, HY = part.Box[2] / 2, HZ = part.Box[3] / 2,
			Stage = part.Stage, HP = 100, Role = part.Role }
	end
	local box = s.New({ Kind = "pill", Cost = 10, X = 0, Y = 0, Z = 0, Yaw = 0, Pieces = bits })
	s.Work(box, 1e6)
	local function Blocked(x0, y0, z0, x1, y1, z1)
		for t = 0, 1, 1 / 64 do
			if s.PieceAtPoint(box, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, z0 + (z1 - z0) * t, 0) then return true end
		end
		return false
	end
	check(s.Done(box), "pillbox: paid in full it is done")
	for _, sy in ipairs({ -1, 1 }) do
		check(not Blocked(0, sy * 100, 60, 0, 0, 60) and not Blocked(0, 0, 60, 0, sy * 100, 60),
			"pillbox: a shot at eye height passes the slit on the " .. (sy < 0 and "-y" or "+y") .. " side in and out")
		check(Blocked(0, sy * 100, 30, 0, 0, 30) and Blocked(0, sy * 100, 96, 0, 0, 96), "pillbox: the sill below the slit and the roof above it stop a shot")
	end
	check(not Blocked(-100, 0, 60, 0, 0, 60) and Blocked(-100, 0, 30, 0, 0, 30), "pillbox: the back wall has a slit at eye height over a sill")
	local function Passes(halfWide, tall)
		for y = -halfWide, halfWide, 4 do
			for z = 2, tall, 4 do if Blocked(100, y, z, 0, y, z) then return false end end
		end
		return true
	end
	check(Passes(14, 72), "pillbox: the door lets a soldier's body (26 wide, 72 tall) in to the middle")
	check(not Passes(34, 72), "pillbox: the door is no wider than its gap")
	check(s.PieceAtPoint(box, 0, 0, 78, 0) == nil and s.PieceAtPoint(box, 0, 0, 82, 0) ~= nil, "pillbox: 80 clear inside under the roof")
	check(Blocked(46, 100, 60, 46, 0, 60), "pillbox: a corner block stops a shot at eye height")
	local stages = {}
	for _, p in ipairs(bits) do stages[p.Stage] = (stages[p.Stage] or 0) + 1 end
	check(stages[3] == 4 and stages[4] == 4 and stages[5] == 1, "pillbox: posts, then sills and ladder, then the roof last")
	local sited = 0
	for _, style in ipairs({ "rebels", "police", "blufor", "opfor" }) do
		for n = 0, 49 do
			local gen = k.Generate(style, "hq", k.SeedFor(1, n))
			for _, name in pairs(gen and gen.Placed or {}) do if name == "pill" then sited = sited + 1 break end end
		end
	end
	check(sited == 200, "pillbox: every side but the Combine and the creatures puts one in an outpost headquarters (" .. sited .. " of 200)")
	-- Doors: each gap a kit leaves is a door of the structure (S.New Doors), sized from the gap and placed from the data.
	for _, kind in ipairs(kinds) do
		local st = s.New(k.Def(kind, 0, 0, 0, 0, "side"))
		local def, door = k.Get(kind), st.Doors[1]
		check(#st.Doors == 1 and door.W == k.DOOR and door.H == def.H and door.Yaw == 0, "doors: the plain " .. kind .. " has one door, the width and height of its gap")
		s.Work(st, 1e6)
		check(s.PieceAtPoint(st, door.X, door.Y, door.Z + door.H / 2, 0) == nil and s.PieceAtPoint(st, door.X, door.Y + door.W / 2 + 2, door.Z + door.H / 2, 0) ~= nil,
			"doors: the " .. kind .. "'s door sits in its gap, wall on both sides")
	end
	local pillDoors = 0
	for _, style in ipairs({ "rebels", "police", "blufor", "opfor" }) do
		for n = 0, 29 do
			local seed = k.SeedFor(1, n)
			local st = s.New(k.Def("hq", 0, 0, 0, 0, "side", 0, style, seed))
			s.Work(st, 1e6)
			local gen = k.Generate(style, "hq", seed)
			local pills = 0
			for _, name in pairs(gen.Placed) do if name == "pill" then pills = pills + 1 end end
			local fits = #st.Doors == pills
			for _, door in ipairs(st.Doors) do
				local a = math.rad(door.Yaw)
				local ax, ay = -math.sin(a), math.cos(a) -- across the gap
				local fx, fy = math.cos(a), math.sin(a) -- through it
				local mid = door.Z + 30
				local function At(across, through) return s.PieceAtPoint(st, door.X + ax * across + fx * through, door.Y + ay * across + fy * through, mid, 0) end
				-- open on the line through the gap, closed by the blocks of its own module either side
				fits = fits and At(0, 0) == nil and At(0, 40) == nil and At(0, -40) == nil and At(door.W / 2 + 4, 0) ~= nil and At(-door.W / 2 - 4, 0) ~= nil
					and st.Pieces[At(door.W / 2 + 4, 0)].Group == door.Group
			end
			if not fits then pillDoors = -1000 end
			pillDoors = pillDoors + pills
		end
	end
	check(pillDoors == 120, "doors: every pillbox has a door in the gap its blocks leave, whichever way it is turned (" .. pillDoors .. " of 120)")
	-- A door leaf's size comes from the gap and the model: a narrow gap and a wide one get leaves of different sizes, each
	-- no taller than its gap and together covering it; the model stands centred in its place with its wide side along the gap.
	local model = { mins = { x = -3, y = 0, z = 0 }, maxs = { x = 3, y = 54, z = 112 } }
	local sizes = {}
	for _, gap in ipairs({ { W = 56, H = 80 }, { W = 96, H = 128 }, { W = 200, H = 100 } }) do
		local door = { X = 40, Y = 10, Z = 8, W = gap.W, H = gap.H, Yaw = 30 }
		local leaves = s.DoorLeaves(door, model)
		local cover = 0
		local ok = leaves ~= nil and #leaves >= 1
		for _, leaf in ipairs(leaves or {}) do
			cover = cover + 54 * leaf.Scale
			ok = ok and 112 * leaf.Scale <= gap.H + 1e-6 and math.abs(leaf.Along) < gap.W / 2
		end
		check(ok and cover >= 0.85 * gap.W and cover <= gap.W + 1e-6, "doors: leaves fit a " .. gap.W .. " x " .. gap.H .. " gap (" .. #(leaves or {}) .. " leaf, covering " .. math.floor(cover) .. ")")
		sizes[#sizes + 1] = leaves[1].Scale .. "/" .. #leaves
	end
	check(sizes[1] ~= sizes[2] and sizes[2] ~= sizes[3], "doors: leaf size follows the gap, not a fixed door (" .. table.concat(sizes, " ") .. ")")
	check(s.DoorLeaves({ W = 56, H = 80 }, { mins = { x = 0, y = 0, z = 0 }, maxs = { x = 0, y = 0, z = 0 } }) == nil and s.DoorLeaves({ W = 56, H = 80 }, nil) == nil,
		"doors: a model with no size gives no leaf")
	local turned = s.New({ Kind = "x", Cost = 1, X = 100, Y = 200, Z = 50, Yaw = 30, Pieces = { { X = 0, Y = 0, Z = 4, HX = 4, HY = 4, HZ = 4, Stage = 2, Group = 1 } },
		Doors = { { X = 40, Y = 10, Z = 8, W = 56, H = 80, Yaw = 90, Group = 1 } } })
	turned.Seats = { [1] = 5 }
	local door = turned.Doors[1]
	local leaf = s.DoorLeaves(door, model)[1]
	local at = s.DoorPlace(turned, door, leaf, model)
	local c, sn = math.cos(math.rad(at.Yaw)), math.sin(math.rad(at.Yaw))
	local cx, cy = (model.mins.x + model.maxs.x) / 2 * at.Scale, (model.mins.y + model.maxs.y) / 2 * at.Scale
	local wx, wy = at.X + cx * c - cy * sn, at.Y + cx * sn + cy * c -- the model's box centre in the world
	local a = math.rad(turned.Yaw)
	local gx, gy = 100 + 40 * math.cos(a) - 10 * math.sin(a), 200 + 40 * math.sin(a) + 10 * math.cos(a) -- the gap's centre (the door's own across axis is its yaw + 90)
	local ex, ey = gx - math.sin(math.rad(turned.Yaw + door.Yaw)) * leaf.Along, gy + math.cos(math.rad(turned.Yaw + door.Yaw)) * leaf.Along
	check(math.abs(wx - ex) < 1e-6 and math.abs(wy - ey) < 1e-6, "doors: the model's box is centred on the leaf's place in the gap")
	check(math.abs(at.Z + model.mins.z * at.Scale - (50 + 8 + 5)) < 1e-6, "doors: the leaf stands on the gap's floor, lifted with its group's seat")
	check(math.abs(((at.Yaw - (turned.Yaw + door.Yaw + 90)) % 360)) < 1e-6 or math.abs(((at.Yaw - (turned.Yaw + door.Yaw)) % 360)) < 1e-6, "doors: its wide side runs along the gap")
	local hostile = s.New({ Kind = "x", Cost = 1, X = 0, Y = 0, Z = 0, Pieces = { { X = 0, Y = 0, Z = 4, HX = 4, HY = 4, HZ = 4, Stage = 2 } },
		Doors = { { X = 0, Y = 0, Z = 0, W = 0 / 0, H = 80 }, { X = 0, Y = 0, Z = 0, W = 1e12, H = -5 }, "x", { X = 0, Y = 0, W = 40, H = 40 }, { X = 1, Y = 1, W = 40, H = 40 },
			{ X = 2, Y = 2, W = 40, H = 40 }, { X = 3, Y = 3, W = 40, H = 40 }, { X = 4, Y = 4, W = 40, H = 40 } } })
	local good = true
	for _, d in ipairs(hostile.Doors) do good = good and d.W >= s.MIN_DOOR and d.W <= s.MAX_HALF and d.H >= s.MIN_DOOR end
	check(#hostile.Doors == s.MAX_DOORS and good, "doors: hostile door data is refused or bounded, and at most " .. s.MAX_DOORS .. " doors stand")
end
