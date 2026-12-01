-- Sectors: the map as territory. A grid of square cells over the main piece of the navigation graph (ground a side can
-- stand on and reach), each held by one side or by nobody. A side takes a cell by keeping soldiers, vehicles or players
-- in it with no enemy there; a cell nobody stands in, or that both sides contest, keeps its holder. Cells are worth more
-- for what the map puts in them (objectives, buildings, high ground); a side's share of the map's worth is its
-- domination and pays its income (PB.BaseIncome). Only changes are networked (net PB.Net.Sectors: the whole small table,
-- when an owner changes).

PB.Sectors = PB.Sectors or {}
local S = PB.Sectors
local IsValid = IsValid
local floor, min, max = math.floor, math.min, math.max

-- A cell's side is about 1/ACROSS of the map, between SIZE_MIN and SIZE_MAX (a 31k u map: ~2600 u cells); it needs
-- MIN_NODES graph nodes in it. KEY_ROW packs a cell's grid column and row into one key.
S.SIZE_MIN, S.SIZE_MAX, S.ACROSS, S.MIN_NODES = 1500, 4000, 12, 2
local KEY_ROW = 4096
-- Worth: 1, plus OBJECTIVE_VALUE per map objective in it (at most OBJECTIVE_MAX of them), BUILDING_VALUE with a map door
-- in it, HILL_VALUE when its ground stands HILL_DZ over the cells around it. At most VALUE_MAX (networked in halves).
S.OBJECTIVE_VALUE, S.OBJECTIVE_MAX, S.BUILDING_VALUE, S.HILL_VALUE, S.HILL_DZ, S.VALUE_MAX = 1, 2, 0.5, 0.5, 300, 4
-- Map entity classes that mark a place worth holding (substrings), and the doors that mark a building.
local OBJECTIVE_WORDS = { "capture", "cap_point", "resource", "flag", "objective", "bomb_target", "hostage" }
local BUILDING_CLASSES = { prop_door_rotating = true, func_door_rotating = true, func_door = true }
-- Taking a cell: TAKE_S of presence with no enemy turns a neutral cell, as long again an enemy's (it goes neutral
-- first). A vehicle counts as VEHICLE_WEIGHT soldiers; presence weight W takes at 0.5 + W / 4 times that pace, at most
-- RATE_MAX. The holder standing in its cell wears an attacker's progress back down at the base pace.
S.TAKE_S, S.VEHICLE_WEIGHT, S.RATE_MAX = 30, 3, 3
-- Cells whose centre lies within HOME_R of a base are its home ground when it arrives.
S.HOME_R = 2500
S.STEP_S = 2

S.N, S.Total, S.Size, S.X0, S.Y0 = S.N or 0, S.Total or 0, S.Size or S.SIZE_MIN, S.X0 or 0, S.Y0 or 0
S.Gx, S.Gy, S.Index, S.Value = S.Gx or {}, S.Gy or {}, S.Index or {}, S.Value or {}
S.Owner, S.Prog, S.Taker = S.Owner or {}, S.Prog or {}, S.Taker or {}
S.HeldBy = S.HeldBy or setmetatable({}, { __mode = "k" })
S.Homed = S.Homed or setmetatable({}, { __mode = "k" })

--- What a map entity class marks: "objective", "building" or nil.
function S.FeatureKind(cls)
	if BUILDING_CLASSES[cls] then return "building" end
	for _, word in ipairs(OBJECTIVE_WORDS) do if string.find(cls, word, 1, true) then return "objective" end end
end

--- Lays the cells over Positions (graph node vectors): cells of the map's size over the nodes' box. Features: map
--- entities as { X, Y, Kind } (S.FeatureKind) that add to their cell's worth.
function S.Build(positions, features)
	local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
	for _, p in ipairs(positions) do x0, y0, x1, y1 = min(x0, p.x), min(y0, p.y), max(x1, p.x), max(y1, p.y) end
	local size = math.Clamp(max(x1 - x0, y1 - y0, 0) / S.ACROSS, S.SIZE_MIN, S.SIZE_MAX)
	local counts, sumZ, keys = {}, {}, {}
	for _, p in ipairs(positions) do
		local key = floor((p.x - x0) / size) * KEY_ROW + floor((p.y - y0) / size)
		if not counts[key] then counts[key], sumZ[key] = 0, 0 keys[#keys + 1] = key end
		counts[key], sumZ[key] = counts[key] + 1, sumZ[key] + p.z
	end
	table.sort(keys)
	S.Gx, S.Gy, S.Index, S.Value, S.Owner, S.Prog, S.Taker = {}, {}, {}, {}, {}, {}, {}
	S.HeldBy, S.Homed = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
	S.X0, S.Y0, S.Size = x0 == math.huge and 0 or x0, y0 == math.huge and 0 or y0, size
	local n, groundZ = 0, {}
	for _, key in ipairs(keys) do
		if counts[key] >= S.MIN_NODES then
			n = n + 1
			S.Gx[n], S.Gy[n], S.Index[key] = floor(key / KEY_ROW), key % KEY_ROW, n
			S.Owner[n], S.Prog[n], S.Taker[n], S.Value[n] = false, 0, false, 1
			groundZ[n] = sumZ[key] / counts[key]
		end
	end
	S.N = n
	local objectives, buildings = {}, {}
	for _, feature in ipairs(features or {}) do
		local i = S.At(feature.X, feature.Y)
		if i and feature.Kind == "objective" then objectives[i] = (objectives[i] or 0) + 1
		elseif i and feature.Kind == "building" then buildings[i] = true end
	end
	local total = 0
	for i = 1, n do
		local around, sum = 0, 0
		for dx = -1, 1 do
			for dy = -1, 1 do
				local j = (dx ~= 0 or dy ~= 0) and S.Index[(S.Gx[i] + dx) * KEY_ROW + S.Gy[i] + dy]
				if j then around, sum = around + 1, sum + groundZ[j] end
			end
		end
		local value = 1 + S.OBJECTIVE_VALUE * min(S.OBJECTIVE_MAX, objectives[i] or 0) + (buildings[i] and S.BUILDING_VALUE or 0)
		if around > 0 and groundZ[i] - sum / around >= S.HILL_DZ then value = value + S.HILL_VALUE end
		S.Value[i] = min(S.VALUE_MAX, value)
		total = total + S.Value[i]
	end
	S.Total = total
end

--- The cell over (X, Y), or nil.
function S.At(x, y)
	if S.N == 0 then return nil end
	local gx, gy = floor((x - S.X0) / S.Size), floor((y - S.Y0) / S.Size)
	if gx < 0 or gy < 0 or gy >= KEY_ROW then return nil end
	return S.Index[gx * KEY_ROW + gy]
end

--- The centre of cell I.
function S.Center(i) return S.X0 + (S.Gx[i] + 0.5) * S.Size, S.Y0 + (S.Gy[i] + 0.5) * S.Size end

--- Side alone in cell I with presence Weight for Dt seconds. Returns true when the cell's holder changed.
function S.Apply(i, side, weight, dt)
	local owner = S.Owner[i]
	if side == owner then
		if S.Prog[i] > 0 then S.Prog[i] = max(0, S.Prog[i] - dt / S.TAKE_S) end
		return false
	end
	if S.Taker[i] ~= side then S.Taker[i], S.Prog[i] = side, 0 end
	S.Prog[i] = S.Prog[i] + dt / S.TAKE_S * min(S.RATE_MAX, 0.5 + weight * 0.25)
	if S.Prog[i] < 1 then return false end
	S.Prog[i], S.Taker[i] = 0, false
	S.Owner[i] = not owner and side or false -- an enemy's cell goes neutral first
	return true
end

--- Gives Base the unheld cells around it (its home ground), once per base. Returns true when any changed.
function S.Claim(base)
	if S.Homed[base] then return false end
	S.Homed[base] = true
	local pos, lim, changed = base:GetPos(), S.HOME_R * S.HOME_R, false
	for i = 1, S.N do
		if not S.Owner[i] then
			local cx, cy = S.Center(i)
			if (cx - pos.x) ^ 2 + (cy - pos.y) ^ 2 <= lim then S.Owner[i], S.Prog[i], S.Taker[i] = base, 0, false changed = true end
		end
	end
	return changed
end

--- The worth of the cells Base holds (as last counted).
function S.Held(base) return S.HeldBy[base] or 0 end
--- The worth of the cells any side holds.
function S.HeldAll()
	local sum = 0
	for _, value in pairs(S.HeldBy) do sum = sum + value end
	return sum
end
--- Base's share of the map's worth, 0..1: its domination.
function S.Share(base) return S.Total > 0 and S.Held(base) / S.Total or 0 end

-- Presence this step, per touched cell: the first side seen, its weight, and whether another side is there too.
local Side, Weight, Mixed, Touched, TouchedN = {}, {}, {}, {}, 0
local function Add(x, y, side, weight)
	local i = S.At(x, y)
	if not i then return end
	if not Side[i] then
		Side[i], Weight[i], Mixed[i] = side, weight, false
		TouchedN = TouchedN + 1
		Touched[TouchedN] = i
	elseif Side[i] ~= side then Mixed[i] = true
	else Weight[i] = Weight[i] + weight end
end

local function Active(base) return IsValid(base) and base.GetBaseActive and base:GetBaseActive() end

--- Counts what each side holds, publishes its share on the base (NW2 PB_MapPct) and sends the cells to every client.
function S.Publish(target)
	local held = {}
	for i = 1, S.N do local owner = S.Owner[i] if owner then held[owner] = (held[owner] or 0) + S.Value[i] end end
	S.HeldBy = setmetatable(held, { __mode = "k" })
	for _, base in ipairs(PB.ActiveBases()) do if base.SetNW2Int then base:SetNW2Int("PB_MapPct", floor(S.Share(base) * 100 + 0.5)) end end
	if not (net and net.Start and PB.Net and PB.Net.Sectors) then return end
	net.Start(PB.Net.Sectors)
	net.WriteUInt(S.N, 12)
	net.WriteFloat(S.Size)
	net.WriteFloat(S.X0)
	net.WriteFloat(S.Y0)
	for i = 1, S.N do
		local owner = S.Owner[i]
		net.WriteUInt(S.Gx[i], 6)
		net.WriteUInt(S.Gy[i], 6)
		net.WriteUInt(floor(S.Value[i] * 2 + 0.5), 4)
		net.WriteUInt(IsValid(owner) and owner:EntIndex() or 0, 13)
	end
	if target then net.Send(target) else net.Broadcast() end
end

--- One look at the map: who stands where, and what changes hands. Dt: seconds since the last.
function S.Step(dt)
	if S.N == 0 then return end
	local changed = false
	for _, base in ipairs(PB.ActiveBases()) do if Active(base) and S.Claim(base) then changed = true end end
	local inf = PB.Infantry
	for _, squad in ipairs(inf and inf.Squads or {}) do
		local side = squad.Base
		if Active(side) then
			for _, member in ipairs(squad.Members) do
				if IsValid(member) then local p = member:GetPos() Add(p.x, p.y, side, 1) end
			end
		end
	end
	for _, unit in ipairs(PB.Units and PB.Units.All() or {}) do
		if unit.Alive and unit.Pos and Active(unit.Base) then Add(unit.Pos.x, unit.Pos.y, unit.Base, S.VEHICLE_WEIGHT) end
	end
	for _, ply in ipairs(player.GetHumans()) do
		local side = PB.PlayerBase and PB.PlayerBase(ply)
		if Active(side) and ply:Alive() then local p = ply:GetPos() Add(p.x, p.y, side, 1) end
	end
	for k = 1, TouchedN do
		local i = Touched[k]
		if not Mixed[i] and S.Apply(i, Side[i], Weight[i], dt) then changed = true end
		Side[i] = nil
	end
	TouchedN = 0
	for i = 1, S.N do
		local owner = S.Owner[i]
		if owner and not Active(owner) then S.Owner[i], S.Prog[i] = false, 0 changed = true end
		if S.Taker[i] and not Active(S.Taker[i]) then S.Taker[i], S.Prog[i] = false, 0 end
	end
	if changed then S.Publish() end
end

--- Lays the cells over the main piece of the navigation graph now in use (a sealed room or rooftop is no territory),
--- valued by the map's own entities.
function S.Rebuild()
	local nav = PB.Nav
	if not (nav and nav.Ready and nav.Pos) then return end
	local comp, sizes, main = nav.Comp, {}, nil
	if comp then
		for n = 1, nav.Count do local c = comp[n] if c then sizes[c] = (sizes[c] or 0) + 1 end end
		for c, count in pairs(sizes) do if not main or count > sizes[main] then main = c end end
	end
	local positions = {}
	for n = 1, nav.Count do if not main or comp[n] == main then positions[#positions + 1] = nav.Pos[n] end end
	local features = {}
	for _, ent in ipairs(ents and ents.GetAll() or {}) do
		if ent:CreatedByMap() then
			local kind = S.FeatureKind(ent:GetClass())
			if kind then local p = ent:WorldSpaceCenter() features[#features + 1] = { X = p.x, Y = p.y, Kind = kind } end
		end
	end
	S.Build(positions, features)
	print(string.format("[PB] sectors: %d cells of %d u, worth %.1f (%d map features)", S.N, floor(S.Size), S.Total, #features))
	S.Publish()
end

hook.Add("PB_NavReady", "PB_Sectors", function() S.Rebuild() end)
hook.Add("PlayerInitialSpawn", "PB_Sectors", function(ply)
	timer.Simple(5, function() if IsValid(ply) and S.N > 0 then S.Publish(ply) end end)
end)
timer.Create("PB_Sectors", S.STEP_S, 0, function()
	if PB.CV.Enabled:GetBool() and #PB.ActiveBases() > 0 then S.Step(S.STEP_S) end
end)
if (S.N == 0 or not S.Value[1]) and PB.Nav and PB.Nav.Ready then S.Rebuild() end -- hot reload after the nav is built
