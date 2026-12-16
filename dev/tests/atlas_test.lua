-- The atlas (sh_atlas.lua, sv_atlas_history.lua, cl_atlas_draw.lua): places come from the ground's shape, histories are
-- repeatable and sound, the wire holds a view and refuses a broken one, and the painter paints it.
return function(check, root)
	local saved = TW.Atlas
	TW.Atlas = nil
	TW.Nemesis = TW.Nemesis or {}
	if not TW.Nemesis.NewOfficer then dofile(root .. "lua/tw/sh_nemesis.lua") end
	dofile(root .. "lua/tw/sh_atlas.lua")
	dofile(root .. "lua/tw/sv_atlas_history.lua")
	dofile(root .. "lua/tw/cl_atlas_draw.lua")
	local aValue, n = TW.Atlas, TW.Nemesis

	-- A square of land with a lake in the north-east, a steep hill in the south-west and a wall with one gap across it.
	local function Land()
		local g = aValue.Grid(60, 60, 100, -3000, -3000)
		for i = 1, 3600 do
			local x, y = (i - 1) % 60, math.floor((i - 1) / 60)
			local z = 0
			local d = math.sqrt((x - 14) ^ 2 + (y - 14) ^ 2)
			if d < 9 then z = (9 - d) * 55 end
			if y == 34 and not (x >= 29 and x <= 31) then z = 900 end
			g.Z[i], g.Wet[i] = z, x > 40 and y > 42
		end
		return g
	end

	local atlas = aValue.Read(Land(), "gm_test")
	check(atlas and #atlas.Places >= aValue.MIN_PLACES and #atlas.Places <= aValue.MAX_PLACES, "atlas: a map yields its count of places")
	local kinds, names, sound = {}, {}, true
	for i, p in ipairs(atlas.Places) do
		kinds[p.Kind] = true
		sound = sound and p.Id == i and not names[p.Name] and p.Value >= 1 and p.Value <= 5 and #p.Adj >= 1
		names[p.Name] = true
		for _, j in ipairs(p.Adj) do
			local back = false
			for _, k in ipairs(atlas.Places[j].Adj) do back = back or k == i end
			sound = sound and back
		end
	end
	check(sound, "atlas: places are numbered, uniquely named, valued, and touch each other both ways")
	check(kinds.shore and (kinds.heights or kinds.pass or kinds.tower), "atlas: the lake and the high or narrow ground are found for what they are")
	local again = aValue.Read(Land(), "gm_test")
	local same = #again.Places == #atlas.Places
	for i, p in ipairs(again.Places) do same = same and atlas.Places[i] and p.Name == atlas.Places[i].Name and p.I == atlas.Places[i].I end
	check(same, "atlas: the same ground reads the same every time")
	check(aValue.Read(aValue.Grid(5, 5, 100, 0, 0), "void") == nil, "atlas: a map with no ground has no atlas")
	local cell = aValue.CellOf(atlas.Grid, -3000 + atlas.Places[1].X * 100 + 50, -3000 + atlas.Places[1].Y * 100 + 50)
	check(cell and atlas.Land[cell] == 1, "atlas: a world position knows its place")
	check(aValue.NET and aValue.ASK and aValue.HERE, "atlas: both realms know the names of the messages")
	local beyond = aValue.Spread(atlas.Grid, { atlas.Places[1].I })
	local hill = aValue.Index(atlas.Grid, 14, 14)
	local flat = aValue.Index(atlas.Grid, 14, 33)
	check(beyond[hill] and beyond[flat], "atlas: every cell is some walk away")

	local houses = { { Name = "Combine", School = "combine", R = 1, G = 2, B = 3 }, { Name = "Rebels", School = "resistance", R = 4, G = 5, B = 6 },
		{ Name = "Civil Protection", School = "army", R = 7, G = 8, B = 9 } }
	local factions = TW.FactionData
	TW.FactionData = { Get = function(id)
		return { Id = id, Name = id, Look = id == "civil_protection" and "police" or id, Color = { r = 1, g = 2, b = 3 } }
	end }
	local own = aValue.DefaultHouses()
	check(#own == 3 and own[1].School == "combine" and own[2].School == "resistance" and own[3].School == "combine",
		"atlas: TW's own sides take their school from their faction, the same in the game and in the preview")
	TW.FactionData = factions
	local totals = { battle = 0, death = 0, reborn = 0, pact = 0 }
	local fine = true
	for seed = 1, 40 do
		local h = aValue.Write(atlas, houses, seed)
		for _, e in ipairs(h.Events) do
			totals[e.K] = (totals[e.K] or 0) + 1
			fine = fine and type(e.T) == "string" and e.T ~= "" and not e.T:find("{", 1, true) and not e.T:find("%%s") and e.Y >= 0 and e.Y <= h.Years
				and (not e.P or atlas.Places[e.P] ~= nil)
		end
		fine = fine and #h.Events <= aValue.MAX_EVENTS
		for _, side in ipairs(h.Houses) do
			fine = fine and #side.Officers >= 1 and #side.Officers <= 4
			local ids = {}
			for _, o in ipairs(side.Officers) do fine = fine and not ids[o.Id] ids[o.Id] = true end
		end
		for year = 0, h.Years do
			for place, house in pairs(h.Owners[year]) do fine = fine and atlas.Places[place] ~= nil and h.Houses[house] ~= nil end
		end
	end
	check(fine, "atlas: forty histories are all well formed")
	check(totals.battle > 100 and totals.death > 20 and totals.reborn > 5 and totals.pact > 5,
		"atlas: across histories there are battles, deaths, souls reborn and pacts")
	local one, two = aValue.Write(atlas, houses, 7), aValue.Write(atlas, houses, 7)
	local text = {}
	for i, e in ipairs(one.Events) do text[i] = e.T end
	local matches = #one.Events == #two.Events
	for i, e in ipairs(two.Events) do matches = matches and e.T == text[i] end
	check(matches, "atlas: the same seed writes the same history")
	local heirs = aValue.Heirs(one, "Rebels")
	check(heirs and #heirs.Officers >= 1 and #heirs.Story >= 1 and #heirs.Story <= n.MAX_STORY and aValue.Heirs(one, "Nobody") == nil, "atlas: a house leaves heirs")

	local told = true
	for p = 1, #atlas.Places do
		local tale = aValue.Tale(one, nil, p)
		told = told and tale.Name == one.PlaceNames[p] and tale.Fights >= 0 and type(tale.Line) == "string"
	end
	local now = aValue.Tale(one, { { K = "battle", T = "The Rebels took it.", P = 1, H = 2 } }, 1)
	check(told and now.Holder == 2 and now.Line == "The Rebels took it." and now.Fights == aValue.Tale(one, nil, 1).Fights + 1,
		"atlas: a place is remembered, and the present war outranks the past")

	local renamed
	for _, e in ipairs(one.Events) do if e.K == "name" then renamed = e break end end
	local sheet = aValue.View(atlas, one)
	sheet.Year = 0
	local first = renamed and aValue.Names(sheet)[renamed.P]
	sheet.Year = sheet.LastYear
	check(renamed and renamed.N and first == atlas.Places[renamed.P].Name and aValue.Names(sheet)[renamed.P] == one.PlaceNames[renamed.P],
		"atlas: a place is called what it was called that year")

	local live = { { K = "battle", T = "The Rebels took it.", P = 1, H = 2 } }
	local view = aValue.View(atlas, one, live)
	local head, bytes = aValue.Pack(view)
	local back = aValue.Unpack(head, bytes)
	check(back and back.LastYear == one.Years + 1 and #back.Places == #atlas.Places and back.Owners[back.LastYear + 1][1] == 2,
		"atlas: a view survives the wire with the present war on it")
	local close = true
	for i = 1, view.Grid.W * view.Grid.H do
		local a, b = view.Grid.Z[i], back.Grid.Z[i]
		close = close and ((not a and not b) or (a and b and math.abs(a - b) <= head.Step))
		close = close and (back.Land[i] or 0) == (view.Land[i] or 0)
	end
	check(close, "atlas: heights arrive within one step and land arrives exactly")
	check(aValue.Unpack(head, bytes:sub(2)) == nil and aValue.Unpack(nil, bytes) == nil and aValue.Unpack({ V = head.V, W = 9999, H = 9999 }, "") == nil,
		"atlas: a broken message is refused")

	back.Sheet = aValue.Sheet(back.Grid)
	back.L = { arrival = "a", now = "n", nowShort = "n", year = "y %d", more = "+%d", quiet = "q", before = "b" }
	back.Title = "t"
	local painted, inside = 0, true
	local canvas = {
		Rect = function(x, y, w, h) painted = painted + 1 inside = inside and w >= 0 and h >= 0 and x > -50 and x + w < 1650 and y > -50 and y + h < 1050 end,
		Line = function() painted = painted + 1 end, Text = function() painted = painted + 1 end,
		Width = function(s) return #s * 7 end,
	}
	local at
	for year = 0, back.LastYear do
		back.Year, back.Hover = year, year % 3 == 0 and 1 or nil
		at = aValue.Paint(canvas, back, 1600, 1000)
	end
	check(painted > 2000 and inside, "atlas: every year paints inside the sheet")
	local px = at.Map[1] + (back.Places[2].X + 0.5) * at.Map[3]
	local py = at.Map[2] + (back.Grid.H - back.Places[2].Y - 0.5) * at.Map[3]
	check(aValue.PlaceUnder(back, at, px, py) == 2 and aValue.YearAt(back, at, at.Time[1] + at.Time[3]) == back.LastYear and aValue.YearAt(back, at, -999) == 0,
		"atlas: the mouse finds places and years")
	TW.Atlas = saved
end
