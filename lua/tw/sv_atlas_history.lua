-- The atlas, part two: the war this map had before anyone arrived (dev/docs/ATLAS.md). Houses with an origin and a
-- purpose fight over the places sh_atlas.lua read, year by year, on those places' own values and defences. Commanders
-- (sh_nemesis.lua) rise, are scarred and fall; the fallen are sometimes reborn without their memories and with their
-- hatreds. Pure and deterministic: the same map, houses and seed give the same history.
TW = TW or {}
local A = TW.Atlas
local N = TW.Nemesis

A.YEARS, A.MAX_HOUSES, A.MAX_EVENTS = 16, 4, 200

local floor, min, max = math.floor, math.min, math.max
local Pick = A.Pick

local BOLD = { butcher = 0.55, gambler = 0.5, hound = 0.65, fox = 0.75, warden = 0.95, mason = 1.05 }
local SPEND = { butcher = 0.75, gambler = 0.85, hound = 0.65, fox = 0.55, warden = 0.5, mason = 0.45 }

local ORIGINS = {
	{ "native", "%s had always been here, or said so.", "rose out of" },
	{ "sent", "%s was sent in from beyond the map with orders nobody else saw.", "marched into" },
	{ "drifted", "%s were what was left of somewhere else. They stopped at %s.", "drifted down on" },
	{ "emerged", "%s came up from underneath, and would not say what was down there.", "came up through" },
}
local PURPOSES = {
	{ "hold", "to hold %s until relieved. No relief is coming." },
	{ "find", "to find what lies beneath %s." },
	{ "keep", "to keep %s quiet, whatever that costs." },
	{ "return", "to get back to %s, which they remember and nobody else does." },
	{ "strip", "to strip %s and carry it home." },
}

local TAKEN = {
	"%s took %s. Nobody was there to say no.",
	"%s raised a flag over %s.",
	"%s moved into %s and began to sweep it.",
	"%s came to %s and found the doors open.",
	"Lamps burned in %s that night. They belonged to %s.",
}
-- battle lines take (battle, winner, loser) by number, so each may tell them in any order
local WON = {
	"{b}: {w} broke {l} and took the ground.",
	"{b} went to {w}. Their dead stayed where {l} could see them.",
	"{b}: by nightfall {w} stood where {l} had eaten breakfast.",
	"{b}. {w} came through the smoke and did not stop.",
	"{b}: {l} ran out of men before {w} ran out of anger.",
}
local HELD = {
	"{b}: {w} threw back {l}.",
	"{b} went badly for {l}. {w} did not give a step.",
	"{b}: {l} came on three times. It was not enough.",
	"{b}. {w} held, and counted what it had cost.",
}
local FELL = { "%s died at %s.", "%s did not leave %s.", "They carried %s out of %s under a coat.", "%s was last seen holding the line at %s." }
local REBORN = {
	"A recruit called %s reports to %s. Nobody can say why they will not speak of %s.",
	"%s walks into the lines of %s asking for work, and flinches at the name of %s.",
	"%s is back with %s, remembering nothing. They already hate %s.",
}
local BLOODY = { "Weeping", "Red", "Widowed", "Broken", "Bitter", "Silent", "Last" }
local ORDINAL = { "First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth" }
local SUFFIX = { "st", "nd", "rd" }
local function Ordinal(n)
	return ORDINAL[n] or n .. (floor(n / 10) % 10 ~= 1 and SUFFIX[n % 10] or "th")
end

-- A line from list, never the one it told last time.
local function Line(h, list, rand)
	local i = floor(rand() * #list) + 1
	if h.Told[list] == i then i = i % #list + 1 end
	h.Told[list] = i
	return list[i]
end

--- TW's own sides, for a map nobody is fighting on. The game and the offline preview both take them from here, so the
--- same map and seed write the same history. Needs sh_factions.lua.
A.DEFAULT_HOUSES = { "combine", "resistance", "civil_protection" }
function A.DefaultHouses()
	local out = {}
	for _, id in ipairs(A.DEFAULT_HOUSES) do
		local f = TW.FactionData and TW.FactionData.Get(id)
		if f then out[#out + 1] = { Name = f.Name, School = N.School(f), R = f.Color.r, G = f.Color.g, B = f.Color.b } end
	end
	return out
end

--- A house's name as a sentence says it: "the Rebels", "Civil Protection".
function A.The(name)
	if name == "Combine" or name == "Rebels" then return "the " .. name end
	return name
end
local The = A.The

-- A line with {b} {w} {l} filled.
local function Fill(line, b, w, l) return (line:gsub("{(%a)}", { b = b, w = w, l = l })) end

local function Event(h, year, kind, text, place, house, foe, from)
	text = text:sub(1, 1):upper() .. text:sub(2)
	text = text:gsub("(%. )the ", "%1The ")
	h.Events[#h.Events + 1] = { Y = year, K = kind, T = text, P = place, H = house, F = foe, From = from }
end

local function Count(owner, house)
	local n = 0
	for _, o in pairs(owner) do if o == house then n = n + 1 end end
	return n
end

local function Commission(h, house, rand, year)
	local side = h.Houses[house]
	local taken = {}
	for _, o in ipairs(side.Officers) do taken[o.Name], taken[o.Origin] = true, true end
	local limbo = side.Limbo
	if #limbo > 0 and rand() < 0.45 then
		local old = table.remove(limbo, 1)
		if not taken[old.Name] then
			-- the soul keeps its nature, its strength (halved) and its hatreds, and nothing that would explain them
			old.Strength, old.Scars, old.Trophies, old.Falls, old.Epithet, old.Reborn = floor(old.Strength / 2), {}, {}, 0, "", (old.Reborn or 0) + 1
			side.Officers[#side.Officers + 1] = old
			local foe
			for name, heat in pairs(old.Grudges) do if not foe or heat > old.Grudges[foe] or heat == old.Grudges[foe] and name < foe then foe = name end end
			Event(h, year, "reborn", Line(h, REBORN, rand):format(old.Name, The(side.Name), foe and The(foe) or "home"), nil, house)
			return old
		end
	end
	h.Next = h.Next + 1
	local o = N.NewOfficer("a" .. h.Next, side.School, rand, 0, taken)
	side.Officers[#side.Officers + 1] = o
	return o
end

local function Chief(side)
	local chief = N.Chief(side.Officers, side.ChiefId)
	side.ChiefId = chief and chief.Id
	return chief
end

-- Who commands an attack or a defence: the warlord at home or one of the others.
local function Captain(side, rand)
	return rand() < 0.4 and Chief(side) or Pick(side.Officers, rand)
end

-- The capitals: each house as far as the place graph allows from the ones before it.
local function Capitals(places, count, rand)
	local function Hops(from)
		local d, order, head = { [from] = 0 }, { from }, 1
		while head <= #order do
			local v = order[head]
			head = head + 1
			for _, w in ipairs(places[v].Adj) do
				if not d[w] then d[w] = d[v] + 1 order[#order + 1] = w end
			end
		end
		return d
	end
	local chosen = { floor(rand() * #places) + 1 }
	while #chosen < count do
		local maps = {}
		for i, c in ipairs(chosen) do maps[i] = Hops(c) end
		local best, bestScore = nil, -1
		for _, p in ipairs(places) do
			local near = 99
			for _, d in ipairs(maps) do near = min(near, d[p.Id] or 50) end
			local score = near * 10 + p.Value
			if near > 0 and score > bestScore then best, bestScore = p.Id, score end
		end
		if not best then break end
		chosen[#chosen + 1] = best
	end
	return chosen
end

local function BattleName(h, place, defence, name)
	h.Battles[place] = (h.Battles[place] or 0) + 1
	local n = h.Battles[place]
	return ("The %s %s of %s"):format(Ordinal(n), defence > 0.3 and "Siege" or "Battle", name)
end

local function Fight(h, rand, year, house, target, from)
	local atlas, places = h.Atlas, h.Atlas.Places
	local place = places[target]
	local side = h.Houses[house]
	local foe = h.Owner[target]
	local chief = Chief(side)
	local lead = Captain(side, rand)
	local force = side.Muster * SPEND[chief.Nature] * (1 + 0.04 * N.Rank(lead))
	local guard, warden, other = 2, nil, nil
	if foe then
		other = h.Houses[foe]
		warden = Captain(other, rand)
		guard = (other.Muster / max(1, Count(h.Owner, foe)) * 1.3 + 2) * (1 + place.Defence) * (1 + 0.04 * N.Rank(warden))
	end
	-- empty ground needs only men to hold it; taking it from someone needs the nerve for it, less with a grudge
	if foe and force / guard < BOLD[chief.Nature] * (1 - min(0.5, (chief.Grudges[other.Name] or 0) / 14)) then return false end
	if not foe and side.Muster < 3 then return false end
	if not foe then
		h.Owner[target] = house
		side.Muster = max(1, side.Muster - 1)
		Event(h, year, "claim", (function()
			local line = Line(h, TAKEN, rand)
			if line:find("^Lamps") then return line:format(place.Name, The(side.Name)) end
			return line:format(The(side.Name), place.Name)
		end)(), target, house, nil, from)
		return true
	end
	h.Fought[target] = year
	local won = rand() < force * force / (force * force + guard * guard)
	local battle = BattleName(h, target, place.Defence, h.PlaceNames[target])
	side.Muster = max(1, side.Muster - force * (won and 0.35 or 0.6))
	other.Muster = max(1, other.Muster - guard * (won and 0.4 or 0.2))
	if won then
		h.Owner[target] = house
		Event(h, year, "battle", Fill(Line(h, WON, rand), battle, The(side.Name), The(other.Name)), target, house, foe, from)
	else
		Event(h, year, "repulse", Fill(Line(h, HELD, rand), battle, The(other.Name), The(side.Name)), target, house, foe, from)
	end
	local victor, victorSide, victorHouse = won and lead or warden, won and side or other, won and house or foe
	local loser, loserSide, loserHouse = won and warden or lead, won and other or side, won and foe or house
	N.Grudge(loser, victorSide.Name, 2)
	N.Grudge(victor, loserSide.Name, 1)
	for _, o in ipairs(loserSide.Officers) do N.Grudge(o, victorSide.Name, 1) end
	N.Deed(victor, won and "assault" or "repulsed")
	if rand() < 0.6 then
		local fate, scar = N.Fate(loser, rand() < 0.3 and "blast" or "bullet", rand)
		if fate == "dead" then
			for i, o in ipairs(loserSide.Officers) do if o == loser then table.remove(loserSide.Officers, i) break end end
			Event(h, year, "death", Line(h, FELL, rand):format(N.Title(loser) .. " of " .. The(loserSide.Name), place.Name), target, loserHouse, victorHouse)
			N.Deed(victor, "slew")
			victor.Trophies[#victor.Trophies + 1] = loser.Name
			while #victor.Trophies > N.MAX_TROPHIES do table.remove(victor.Trophies, 1) end
			loserSide.Limbo[#loserSide.Limbo + 1] = loser
			while #loserSide.Limbo > 6 do table.remove(loserSide.Limbo, 1) end
			loserSide.Fallen[#loserSide.Fallen + 1] = N.Title(loser) .. ". Fell at " .. place.Name .. "."
			while #loserSide.Fallen > N.MAX_FALLEN do table.remove(loserSide.Fallen, 1) end
			if loserSide.ChiefId == loser.Id then loserSide.ChiefId = nil end
			Commission(h, loserHouse, rand, year)
		elseif loser == Chief(loserSide) or rand() < 0.4 then
			Event(h, year, "scar", loser.Name .. " of " .. The(loserSide.Name) .. " was carried from " .. place.Name .. ". " .. scar, target, loserHouse)
		end
	end
	if h.Battles[target] == 3 and not h.Renamed[target] then
		local noun = h.PlaceNames[target]:match("(%S+)$")
		local renamed = "the " .. Pick(BLOODY, rand) .. " " .. noun
		h.Renamed[target] = renamed
		Event(h, year, "name", "They have stopped calling it " .. h.PlaceNames[target] .. ". It is " .. renamed .. " now.", target)
		h.Events[#h.Events].N = renamed
		h.PlaceNames[target] = renamed
	end
	return true
end

local function Shuffled(n, rand)
	local order = {}
	for i = 1, n do order[i] = i end
	for i = n, 2, -1 do
		local j = floor(rand() * i) + 1
		order[i], order[j] = order[j], order[i]
	end
	return order
end

-- When one house holds most of the map the rest swear a pact against it; the pact is broken by whoever profits.
local function Diplomacy(h, rand, year)
	local total, lead, most = 0, nil, 0
	for i = 1, #h.Houses do
		local c = Count(h.Owner, i)
		total = total + c
		if c > most then lead, most = i, c end
	end
	if #h.Houses < 3 then return end
	if not h.Pact and lead and most >= #h.Atlas.Places * 0.45 then
		h.Pact = { Against = lead, Since = year }
		local others = {}
		for i, s in ipairs(h.Houses) do if i ~= lead then others[#others + 1] = The(s.Name) end end
		Event(h, year, "pact", table.concat(others, " and ") .. " swore on each other's dead to bring down " .. The(h.Houses[lead].Name) .. ".", nil, nil, lead)
	elseif h.Pact and (year - h.Pact.Since >= 2 and rand() < 0.4 or Count(h.Owner, h.Pact.Against) <= total / #h.Houses) then
		local breakers = {}
		for i = 1, #h.Houses do if i ~= h.Pact.Against then breakers[#breakers + 1] = i end end
		local traitor = Pick(breakers, rand)
		local victim = breakers[1] ~= traitor and breakers[1] or breakers[2]
		if victim then
			for _, o in ipairs(h.Houses[victim].Officers) do N.Grudge(o, h.Houses[traitor].Name, 5) end
			Chief(h.Houses[traitor]) -- the oath is broken by their warlord
			Event(h, year, "betrayal", The(h.Houses[traitor].Name) .. " broke the oath while " .. The(h.Houses[victim].Name) .. " slept. It will not be forgiven.", nil, traitor, victim)
			h.Betrayed = h.Betrayed or {}
			h.Betrayed[traitor] = victim
		end
		h.Pact = nil
	end
end

local function Target(h, rand, house)
	local places, side = h.Atlas.Places, h.Houses[house]
	local chief = Chief(side)
	local best, from, score = nil, nil, 0
	local held = false
	for _, p in ipairs(places) do
		if h.Owner[p.Id] == house then
			held = true
			for _, q in ipairs(p.Adj) do
				local owner = h.Owner[q]
				if owner ~= house and h.Fought[q] ~= h.Year and not (h.Pact and owner and h.Pact.Against ~= house and owner ~= h.Pact.Against) then
					local s = places[q].Value * (1 + (owner and chief.Grudges[h.Houses[owner].Name] or 0) / 4)
					if not owner then s = s * 1.6 end
					if side.Aim == q then s = s * 2 end
					if h.Pact and owner == h.Pact.Against then s = s * 2 end
					if h.Betrayed and h.Betrayed[house] == owner then s = s * 2.5 end
					s = s * (0.7 + 0.6 * rand()) / (1 + 0.35 * (h.Battles[q] or 0))
					if s > score then best, from, score = q, p.Id, s end
				end
			end
		end
	end
	if held then return best, from end
	-- a house with no ground comes back from outside, to the place its purpose names or wherever is weakest held
	local q = side.Aim
	if h.Owner[q] == house then q = floor(rand() * #places) + 1 end
	return q, nil
end

--- Writes the history. Houses = { { Name, School, R, G, B } }. Returns { Atlas, Houses (each with Officers, ChiefId,
--- Fallen, Origin, Purpose, Capital), Owners (by year: { [place] = house }), Events, PlaceNames, Battles, Years }.
function A.Write(atlas, houses, seed, years)
	local rand = A.Rand(seed)
	years = years or A.YEARS
	local h = { Atlas = atlas, Houses = {}, Events = {}, Owner = {}, Owners = {}, Battles = {}, Renamed = {}, PlaceNames = {}, Fought = {}, Told = {}, Next = 0, Years = years }
	local places = atlas.Places
	for _, p in ipairs(places) do h.PlaceNames[p.Id] = p.Name end
	local count = min(#houses, A.MAX_HOUSES, #places)
	local capitals = Capitals(places, count, rand)
	for i = 1, min(count, #capitals) do
		local def = houses[i]
		local side = { Name = def.Name, School = def.School, R = def.R, G = def.G, B = def.B, Officers = {}, Limbo = {}, Fallen = {}, Muster = 10, Capital = capitals[i] }
		h.Houses[i] = side
		for _ = 1, 3 do Commission(h, i, rand, 0) end
		side.Officers[1].Strength, side.Officers[2].Strength, side.ChiefId = 40, 14, side.Officers[1].Id
		h.Owner[capitals[i]] = i
		local origin = ORIGINS[(floor(rand() * #ORIGINS) + i) % #ORIGINS + 1]
		local purpose = Pick(PURPOSES, rand)
		side.Aim = Pick(places, rand).Id
		if side.Aim == side.Capital then side.Aim = places[side.Capital].Adj[1] or side.Aim end
		side.Origin, side.Purpose = origin[1], purpose[2]:format(places[side.Aim].Name)
		local arrive = origin[2]:format(The(side.Name), places[capitals[i]].Name)
		Event(h, 0, "origin", arrive .. " They " .. origin[3] .. " " .. places[capitals[i]].Name .. " " .. side.Purpose, capitals[i], i)
	end
	local function Snapshot(year)
		local copy = {}
		for k, v in pairs(h.Owner) do copy[k] = v end
		h.Owners[year] = copy
	end
	Snapshot(0)
	for year = 1, years do
		h.Year = year
		for i, side in ipairs(h.Houses) do
			local income = 6
			for _, p in ipairs(places) do if h.Owner[p.Id] == i then income = income + p.Value * 1.4 end end
			side.Muster = min(40, side.Muster * 0.6 + income)
		end
		for _, i in ipairs(Shuffled(#h.Houses, rand)) do
			local moves = Count(h.Owner, i) > #places / 3 and 1 or 2
			for _ = 1, moves do
				local q, from = Target(h, rand, i)
				if not q or not Fight(h, rand, year, i, q, from) then break end
			end
		end
		Diplomacy(h, rand, year)
		Snapshot(year)
	end
	h.Present = h.Owner
	h.Owner = nil
	while #h.Events > A.MAX_EVENTS do table.remove(h.Events, #h.Houses + 1) end
	return h
end

--- The state each house's commanders carry into the live war: who leads, who fell, what is remembered. Grudges are kept
--- by house name, so the war starts with the hatreds the history made.
function A.Heirs(h, name)
	for _, side in ipairs(h.Houses) do
		if side.Name == name then
			local story = {}
			for _, e in ipairs(h.Events) do
				if e.H and h.Houses[e.H] == side or e.F and h.Houses[e.F] == side then story[#story + 1] = e.T end
			end
			while #story > N.MAX_STORY do table.remove(story, 1) end
			return { Officers = side.Officers, ChiefId = side.ChiefId, Fallen = side.Fallen, Story = story }
		end
	end
end

--- What a place is remembered for: { Name, Fights, Holder (house number, after Live), Line (the one thing told of it) }.
--- A death outlives a renaming, a renaming outlives a battle.
function A.Tale(h, live, place)
	local rank = { death = 4, name = 3, betrayal = 3, battle = 2, repulse = 2, scar = 1, claim = 1, origin = 1 }
	local fights, best, line, holder = 0, 0, "", h.Present[place]
	for _, e in ipairs(h.Events) do
		if e.P == place then
			if e.K == "battle" or e.K == "repulse" then fights = fights + 1 end
			if (rank[e.K] or 0) >= best then best, line = rank[e.K] or 0, e.T end
		end
	end
	for _, e in ipairs(live or {}) do
		if e.P == place then
			if e.K == "battle" then holder = e.H or holder end
			if e.K ~= "claim" then fights, line = fights + 1, e.T end
		end
	end
	return { Name = h.PlaceNames[place], Fights = fights, Holder = holder, Line = line }
end
