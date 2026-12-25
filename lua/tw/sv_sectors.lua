-- Sectors: the map as territory. A grid of square cells over the main piece of the navigation graph (ground a side can
-- stand on and reach), each held by one side or by nobody. A side takes a cell by keeping soldiers, vehicles or players
-- in it with no enemy there; a cell nobody stands in, or that both sides contest, keeps its holder. Cells are worth more
-- for what the map puts in them (objectives, buildings, high ground); a side's share of the map's worth is its
-- domination and pays its income (TW.BaseIncome). Only changes are networked (net TW.Net.Sectors: the whole small table,
-- when an owner changes; each cell: grid column and row, worth, holder, ground height). Hooks: TW_SectorsBuilt() once cells are laid, TW_SectorsStepped(changed) after each look
-- (regions, sv_regions.lua, read both).

TW.Sectors = TW.Sectors or {}
local S = TW.Sectors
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
-- The frontier (guerrilla orders, sv_infantry.lua; the general's reserve post): a cell with STRONG presence weight or more
-- of enemies in or around it is a strong point raiders leave alone (two vehicles, or six soldiers). A raid on an enemy's
-- cell scores RAID_ENEMY times a neutral one (it costs them too); distance halves a score every REACH u.
S.STRONG, S.RAID_ENEMY, S.REACH = 6, 1.25, 6000
-- A cell an enemy's finished fort holds (TW.Fort.Guarded) is worth 1 / (1 + GUARD_K) as much to a raider per fort: raids
-- go round dug-in ground and take the soft cells beside it.
S.GUARD_K = 2
-- Rounds (sv_infantry.lua Inf.Round): Looked[S.Eyes(side)][cell] is when a side or its allies last had anyone in or next to
-- a cell. Ground not looked at for QUIET_S or longer (or ever) pulls idle squads the most; ground closer than REACH to
-- where a friend is already going pulls less, so squads draw apart.
S.QUIET_S = 600
S.Looked = S.Looked or setmetatable({}, { __mode = "k" })

-- One layer of ground: the cells are laid over the navigation nodes of ONE level, by default the surface (a node with open sky
-- over it) of ONE connected piece: the piece a base stands on, else the one with the most ground under open sky (as war
-- placement picks), else the largest. The largest piece is no guide: on gm_genesis it lies under the map. So no cell, region heart or order lies in a tunnel, cellar or under the map. A fixed
-- layer (tw_territory_layer, set from the menu) keeps the nodes within LAYER_BAND of one height instead. Presence counts only
-- at a cell's own height: within LAYER_SLACK of the lowest and highest ground in it, so a tunnel under a cell holds nothing.
-- Too little under open sky (an indoor map: under SURFACE_NODES nodes; a navmesh has few nodes on open ground and many
-- indoors, so the share of nodes says nothing): all of the main piece.
S.LAYER_BAND, S.LAYER_SLACK, S.SURFACE_NODES = 400, 300, 40
S.ZLo, S.ZHi = S.ZLo or {}, S.ZHi or {}
S.Layer = S.Layer or { Mode = "all", Z = 0, Nodes = 0, Kept = 0 }

S.N, S.Total, S.Size, S.X0, S.Y0, S.Gen = S.N or 0, S.Total or 0, S.Size or S.SIZE_MIN, S.X0 or 0, S.Y0 or 0, S.Gen or 0
S.Gx, S.Gy, S.Index, S.Value, S.Spot = S.Gx or {}, S.Gy or {}, S.Index or {}, S.Value or {}, S.Spot or {}
S.SeenSide, S.SeenW, S.SeenMixed = S.SeenSide or {}, S.SeenW or {}, S.SeenMixed or {}
S.Owner, S.Prog, S.Taker = S.Owner or {}, S.Prog or {}, S.Taker or {}
S.HeldBy = S.HeldBy or setmetatable({}, { __mode = "k" })
S.Homed = S.Homed or setmetatable({}, { __mode = "k" })

--- Are sides A and B enemies (allies share cells: neither contests nor takes the other's)?
local function Hostile(a, b) local rule = TW.BasesHostile return a ~= b and (not rule or rule(a, b)) end

--- A player counts toward holding or contesting ground only while they can be fought there: alive, not noclipping,
--- not spectating, not in god mode (one could otherwise freeze ground from where nothing can touch them).
function S.Fightable(ply)
	if not (IsValid(ply) and ply:Alive()) then return false end
	if ply.GetMoveType and ply:GetMoveType() == MOVETYPE_NOCLIP and not (ply.InVehicle and ply:InVehicle()) then return false end -- seated players report noclip
	if ply.GetObserverMode and ply:GetObserverMode() ~= (OBS_MODE_NONE or 0) then return false end
	if ply.HasGodMode and ply:HasGodMode() then return false end
	return true
end

--- What a map entity class marks: "objective", "building" or nil.
function S.FeatureKind(cls)
	if BUILDING_CLASSES[cls] then return "building" end
	for _, word in ipairs(OBJECTIVE_WORDS) do if string.find(cls, word, 1, true) then return "objective" end end
end

--- The nodes of Positions that make up the territory's layer, and which rule chose them: FixedZ (a height) keeps those
--- within LAYER_BAND of it ("fixed"); else those OnSurface says are under open sky ("surface"); when too few qualify,
--- every node ("all").
function S.LayerNodes(positions, onSurface, fixedZ)
	local kept = {}
	if fixedZ then
		for _, p in ipairs(positions) do if math.abs(p.z - fixedZ) <= S.LAYER_BAND then kept[#kept + 1] = p end end
		if #kept >= S.MIN_NODES then return kept, "fixed" end
	elseif onSurface then
		for i, p in ipairs(positions) do
			if onSurface(p) then kept[#kept + 1] = p end
			if i % 64 == 0 and TW.Yield then TW.Yield() end
		end
		if #kept >= S.SURFACE_NODES then return kept, "surface" end
	end
	return positions, "all"
end

--- Lays the cells over Positions (graph node vectors): cells of the map's size over the nodes' box. Features: map
--- entities as { X, Y, Kind } (S.FeatureKind) that add to their cell's worth.
function S.Build(positions, features)
	local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
	for _, p in ipairs(positions) do x0, y0, x1, y1 = min(x0, p.x), min(y0, p.y), max(x1, p.x), max(y1, p.y) end
	local size = math.Clamp(max(x1 - x0, y1 - y0, 0) / S.ACROSS, S.SIZE_MIN, S.SIZE_MAX)
	local counts, sumZ, keys, spot, spotD, zLo, zHi = {}, {}, {}, {}, {}, {}, {}
	for _, p in ipairs(positions) do
		local gx, gy = floor((p.x - x0) / size), floor((p.y - y0) / size)
		local key = gx * KEY_ROW + gy
		if not counts[key] then counts[key], sumZ[key], zLo[key], zHi[key] = 0, 0, p.z, p.z keys[#keys + 1] = key end
		zLo[key], zHi[key] = min(zLo[key], p.z), max(zHi[key], p.z)
		counts[key], sumZ[key] = counts[key] + 1, sumZ[key] + p.z
		local d2 = (p.x - x0 - (gx + 0.5) * size) ^ 2 + (p.y - y0 - (gy + 0.5) * size) ^ 2
		if not spot[key] or d2 < spotD[key] then spot[key], spotD[key] = p, d2 end -- the ground nearest the cell's centre
	end
	table.sort(keys)
	S.Gx, S.Gy, S.Index, S.Value, S.Spot, S.Owner, S.Prog, S.Taker = {}, {}, {}, {}, {}, {}, {}, {}
	S.ZLo, S.ZHi, S.Parts = {}, {}, {}
	S.SeenSide, S.SeenW, S.SeenMixed = {}, {}, {}
	S.Gen = S.Gen + 1
	S.Looked = setmetatable({}, { __mode = "k" })
	S.HeldBy, S.Homed = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
	S.X0, S.Y0, S.Size = x0 == math.huge and 0 or x0, y0 == math.huge and 0 or y0, size
	local n, groundZ = 0, {}
	for _, key in ipairs(keys) do
		if counts[key] >= S.MIN_NODES then
			n = n + 1
			S.Gx[n], S.Gy[n], S.Index[key] = floor(key / KEY_ROW), key % KEY_ROW, n
			S.Owner[n], S.Prog[n], S.Taker[n], S.Value[n], S.Spot[n] = false, 0, false, 1, spot[key]
			groundZ[n] = sumZ[key] / counts[key]
			S.ZLo[n], S.ZHi[n] = zLo[key], zHi[key]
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
		local hill = around > 0 and groundZ[i] - sum / around >= S.HILL_DZ
		if hill then value = value + S.HILL_VALUE end
		S.Value[i] = min(S.VALUE_MAX, value)
		S.Parts[i] = { Objective = objectives[i] or 0, Building = buildings[i] or false, Hill = hill } -- why it is worth that (sv_fort_why.lua)
		total = total + S.Value[i]
	end
	S.Total = total
	if hook and hook.Run then hook.Run("TW_SectorsBuilt") end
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
	if owner and not Hostile(owner, side) then -- its holder or an ally of it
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
--- Base's share of the map's worth, 0..1: its domination.
function S.Share(base) return S.Total > 0 and S.Held(base) / S.Total or 0 end

-- The frontier ------------------------------------------------------------------------------------------------------

--- Calls Fn(j) for each cell next to cell I (8 around).
local function EachAround(i, fn)
	local gx, gy = S.Gx[i], S.Gy[i]
	for dx = -1, 1 do
		for dy = -1, 1 do
			local j = (dx ~= 0 or dy ~= 0) and gy + dy >= 0 and S.Index[(gx + dx) * KEY_ROW + gy + dy]
			if j then fn(j) end
		end
	end
end

--- Presence weight of Base's enemies seen last step in cell I and the cells around it (a contested cell counts whole).
function S.EnemyAround(i, base)
	local function Seen(j)
		local side = S.SeenSide[j]
		return side and (Hostile(side, base) or S.SeenMixed[j]) and S.SeenW[j] or 0
	end
	local sum = Seen(i)
	EachAround(i, function(j) sum = sum + Seen(j) end)
	return sum
end

--- Is cell I Base's and next to ground that is not (its frontier)?
function S.Frontier(i, base)
	if S.Owner[i] ~= base then return false end
	local edge = false
	EachAround(i, function(j) if S.Owner[j] ~= base then edge = true end end)
	return edge
end

--- Is cell I Base's and next to a hostile side's ground (empty ground beside it is no front)?
function S.FacesEnemy(i, base)
	if S.Owner[i] ~= base then return false end
	local faces = false
	EachAround(i, function(j) local o = S.Owner[j] if o and Hostile(o, base) then faces = true end end)
	return faces
end

--- Is cell I not Base's but next to Base's ground?
function S.Borders(i, base)
	if S.Owner[i] == base then return false end
	local touches = false
	EachAround(i, function(j) if S.Owner[j] == base then touches = true end end)
	return touches
end

local function Reach(i, from)
	local cx, cy = S.Center(i)
	return 1 + math.sqrt((cx - from.x) ^ 2 + (cy - from.y) ^ 2) / S.REACH
end

-- What cell I calls a squad with nothing to do to, over 1 (guns heard, a man calling: sv_senses.lua).
local function Called(i, base, now)
	local signal = TW.Signal
	return 1 + (signal and signal.Value and signal.Value("Call", S.Spot[i], base, now) or 0)
end

--- The cell for Base's next raid from From: the best unclaimed (Claimed[i]) cell next to its ground that is not a
--- strong point, worth over how well held and how far; nil when there is none.
function S.PickRaid(base, from, claimed)
	local best, bestScore
	for i = 1, S.N do
		if not claimed[i] and S.Borders(i, base) then
			local enemy = S.EnemyAround(i, base)
			if enemy < S.STRONG then
				local guarded = TW.Fort and TW.Fort.Guarded and TW.Fort.Guarded(i, base) or 0
				local score = S.Value[i] * (S.Owner[i] and S.RAID_ENEMY or 1) / (1 + enemy * 0.5) / (1 + S.GUARD_K * guarded) / Reach(i, from)
				if not best or score > bestScore then best, bestScore = i, score end
			end
		end
	end
	return best
end

--- The frontier cell for Base's next patrol (an ambush where enemy ground touches ours) from From, unclaimed; nil when
--- it has none.
function S.PickPatrol(base, from, claimed)
	local best, bestScore
	for i = 1, S.N do
		if not claimed[i] and S.Frontier(i, base) then
			local hostile = 0
			EachAround(i, function(j) local owner = S.Owner[j] if owner and owner ~= base then hostile = hostile + 1 end end)
			local score = S.Value[i] * (1 + hostile) * Called(i, base, CurTime()) / Reach(i, from)
			if not best or score > bestScore then best, bestScore = i, score end
		end
	end
	return best
end

--- Whose looks count as Side's: its alliance's, else its own.
function S.Eyes(side) return side.GetAlliance and TW.SideKey and TW.SideKey(side) or side end

--- Side looks at cell I and the cells around it at Now.
function S.Look(i, side, now)
	local eyes = S.Eyes(side)
	local looked = S.Looked[eyes]
	if not looked then looked = {} S.Looked[eyes] = looked end
	looked[i] = now
	EachAround(i, function(j) looked[j] = now end)
end

--- When Side or an ally last looked at cell I (-math.huge: never).
function S.LookedAt(i, side)
	local looked = S.Looked[S.Eyes(side)]
	return looked and looked[i] or -math.huge
end

--- The cell for Base's next round from From: unclaimed, no strong point, the longest unseen by its side first, worth and
--- nearness weighed in as for a raid, away from the cells friends are going to (Taken, a list), none that is shut to the walker (Shut[cell]: until when); nil when there is none.
function S.PickQuiet(base, from, claimed, now, taken, shut)
	local best, bestScore
	local function Apart(i)
		local cx, cy = S.Center(i)
		local near = S.REACH * S.REACH
		for _, j in ipairs(taken or {}) do
			local x, y = S.Center(j)
			near = min(near, (cx - x) ^ 2 + (cy - y) ^ 2)
		end
		return math.sqrt(near) / S.REACH
	end
	for i = 1, S.N do
		if not claimed[i] and not (shut and (shut[i] or 0) > now) and S.EnemyAround(i, base) < S.STRONG then
			local score = min(now - S.LookedAt(i, base), S.QUIET_S) * S.Value[i] * Apart(i) * Called(i, base, now) / Reach(i, from)
			if score > 0 and (not best or score > bestScore) then best, bestScore = i, score end
		end
	end
	return best
end

-- The eight cells round a cell, in order round it (a ring: W.Neck reads its arcs).
local RING = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }
--- Whether each of the eight cells round cell I is passable ground (a cell exists there), in order round it.
function S.Ring(i)
	local out, gx, gy = {}, S.Gx[i], S.Gy[i]
	for k, d in ipairs(RING) do out[k] = gy + d[2] >= 0 and S.Index[(gx + d[1]) * KEY_ROW + gy + d[2]] ~= nil end
	return out
end

--- Up to N of Base's frontier cells to fortify (sv_fort.lua): those touching ground it does not hold with no enemy in
--- them at the last look, the most valuable and most exposed (hostile neighbours) first. Judge (optional, sv_fort_why.lua):
--- Judge(i, score) returns the cell's score with its reasons, and the reasons come back per cell as the second result.
function S.FortCells(base, n, judge)
	local cells, score, why = {}, {}, {}
	for i = 1, S.N do
		local seen = S.SeenSide[i]
		if S.Frontier(i, base) and not (seen and (seen ~= base or S.SeenMixed[i])) then
			local hostile = 0
			EachAround(i, function(j) local owner = S.Owner[j] if owner and owner ~= base then hostile = hostile + 1 end end)
			cells[#cells + 1], score[i] = i, S.Value[i] * (1 + hostile)
			if judge then score[i], why[i] = judge(i, score[i]) end
		end
	end
	table.sort(cells, function(a, b) if score[a] ~= score[b] then return score[a] > score[b] end return a < b end)
	for k = #cells, n + 1, -1 do cells[k] = nil end
	return cells, why
end

--- The yaw (degrees) from cell I toward the ground around it Base does not hold (its cover faces out), or nil.
function S.OutwardYaw(i, base)
	local cx, cy = S.Center(i)
	local dx, dy = 0, 0
	EachAround(i, function(j)
		if S.Owner[j] ~= base then local x, y = S.Center(j) dx, dy = dx + x - cx, dy + y - cy end
	end)
	if dx == 0 and dy == 0 then return nil end
	return math.deg(math.atan2(dy, dx))
end

--- The ground spots of Base's frontier cells (the general's reserve post), or nil when there are no cells.
function S.FrontierSpots(base)
	if S.N == 0 then return nil end
	local out = {}
	for i = 1, S.N do if S.Frontier(i, base) then out[#out + 1] = S.Spot[i] end end
	return out
end

-- Presence this step, per touched cell: the first side seen, its weight, and whether another side is there too. The
-- last step's stays in SeenSide / SeenW / SeenMixed for the frontier.
local Side, Weight, Mixed, Touched, TouchedN = {}, {}, {}, {}, 0
local SeenList, SeenN = {}, 0
local function Add(x, y, z, side, weight)
	local i = S.At(x, y)
	if not i or z < S.ZLo[i] - S.LAYER_SLACK or z > S.ZHi[i] + S.LAYER_SLACK then return end -- not on the cell's layer
	if not Side[i] then
		Side[i], Weight[i], Mixed[i] = side, weight, false
		TouchedN = TouchedN + 1
		Touched[TouchedN] = i
	elseif Hostile(Side[i], side) then Mixed[i] = true
	else Weight[i] = Weight[i] + weight end -- allies stand together
end

local function Active(base) return IsValid(base) and base.GetBaseActive and base:GetBaseActive() end

--- Counts what each side holds, publishes its share on the base (NW2 TW_MapPct) and sends the cells to every client.
function S.Publish(target)
	local held = {}
	for i = 1, S.N do local owner = S.Owner[i] if owner then held[owner] = (held[owner] or 0) + S.Value[i] end end
	S.HeldBy = setmetatable(held, { __mode = "k" })
	for _, base in ipairs(TW.ActiveBases()) do if base.SetNW2Int then base:SetNW2Int("TW_MapPct", floor(S.Share(base) * 100 + 0.5)) end end
	if not (net and net.Start and TW.Net and TW.Net.Sectors) then return end
	net.Start(TW.Net.Sectors)
	net.WriteUInt(S.N, 12)
	net.WriteFloat(S.Size)
	net.WriteFloat(S.X0)
	net.WriteFloat(S.Y0)
	for i = 1, S.N do
		local owner = S.Owner[i]
		net.WriteUInt(S.Gx[i], 6)
		net.WriteUInt(S.Gy[i], 6)
		net.WriteUInt(floor(S.Value[i] * 2 + 0.5), 4)
		net.WriteUInt(owner and IsValid(owner) and owner:EntIndex() or 0, 13)
		net.WriteInt(math.Clamp(floor(S.Spot[i].z), -65536, 65535), 17) -- its ground, for markers
	end
	if target then net.Send(target) else net.Broadcast() end
end

--- One look at the map: who stands where, and what changes hands. Dt: seconds since the last.
function S.Step(dt)
	if S.NeedsLaying() and not TW.JobRunning("sectors_build") then TW.Job("sectors_build", S.Rebuild) end
	if S.N == 0 then return end
	local changed = false
	for _, base in ipairs(TW.ActiveBases()) do if Active(base) and S.Claim(base) then changed = true end end
	local inf = TW.Infantry
	for _, squad in ipairs(inf and inf.Squads or {}) do
		local side = squad.Base
		if Active(side) then
			for _, member in ipairs(squad.Members) do
				if IsValid(member) then local p = member:GetPos() Add(p.x, p.y, p.z, side, 1) end
			end
		end
	end
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		if unit.Alive and unit.Pos and Active(unit.Base) then Add(unit.Pos.x, unit.Pos.y, unit.Pos.z, unit.Base, S.VEHICLE_WEIGHT) end
	end
	for _, ply in ipairs(player.GetHumans()) do
		local side = TW.PlayerBase and TW.PlayerBase(ply)
		if Active(side) and S.Fightable(ply) then local p = ply:GetPos() Add(p.x, p.y, p.z, side, 1) end
	end
	for k = 1, SeenN do local i = SeenList[k] S.SeenSide[i], S.SeenW[i], S.SeenMixed[i] = nil, nil, nil end
	SeenN = TouchedN
	for k = 1, TouchedN do
		local i = Touched[k]
		SeenList[k], S.SeenSide[i], S.SeenW[i], S.SeenMixed[i] = i, Side[i], Weight[i], Mixed[i]
		S.Look(i, Side[i], CurTime())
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
	if hook and hook.Run then hook.Run("TW_SectorsStepped", changed) end
end

--- The connected piece of the navigation the territory lies on, and why: the piece a base stands on ("base"), else the one
--- with the most nodes under open sky among a sample of them ("sky"), else the largest ("largest").
function S.PickPiece(nav)
	local comp = nav.Comp
	if not comp then return nil, "largest" end
	for _, base in ipairs(TW.ActiveBases()) do
		if Active(base) and base.GetPos and nav.Nearest then
			local n = nav.Nearest(base:GetPos())
			if n and comp[n] then return comp[n], "base" end
		end
	end
	local sizes, sky, largest, skyBest = {}, {}, nil, nil
	local stride = max(1, floor(nav.Count / 3000))
	for n = 1, nav.Count do
		if n % 64 == 0 and TW.Yield then TW.Yield() end
		local c = comp[n]
		if c then
			sizes[c] = (sizes[c] or 0) + 1
			if n % stride == 0 and nav.Outdoors and nav.Outdoors(nav.Pos[n]) then sky[c] = (sky[c] or 0) + 1 end
		end
	end
	for c, count in pairs(sizes) do if not largest or count > sizes[largest] then largest = c end end
	for c, count in pairs(sky) do if not skyBest or count > sky[skyBest] then skyBest = c end end
	if skyBest and sky[skyBest] >= 5 then return skyBest, "sky" end
	return largest, "largest"
end

--- Does a base stand where the cells are not (off them, or at another height)? Asked until each base has had one new laying.
S.Tried = S.Tried or setmetatable({}, { __mode = "k" })
function S.NeedsLaying()
	local nav = TW.Nav
	if not (nav and nav.Ready and nav.Pos) then return false end
	for _, base in ipairs(TW.ActiveBases()) do
		if Active(base) and base.GetPos and not S.Tried[base] then
			local pos = base:GetPos()
			local i = S.At(pos.x, pos.y)
			if not i or pos.z < S.ZLo[i] - 2 * S.LAYER_BAND or pos.z > S.ZHi[i] + 2 * S.LAYER_BAND then S.Tried[base] = true return true end
		end
	end
	return false
end

--- Lays the cells over one layer of one connected piece of the navigation graph now in use (a sealed room or rooftop is
--- no territory), valued by the map's own entities. A fixed layer (tw_territory_layer) takes that height wherever it is.
function S.Rebuild()
	local nav = TW.Nav
	if not (nav and nav.Ready and nav.Pos) then return end
	local cv = TW.CV
	local fixed = cv.TerritoryLayer and cv.TerritoryLayer:GetBool() and cv.TerritoryLayerZ:GetFloat() or nil
	local piece, why = nil, "fixed"
	if not fixed then piece, why = S.PickPiece(nav) end
	local positions = {}
	for n = 1, nav.Count do if not piece or nav.Comp[n] == piece then positions[#positions + 1] = nav.Pos[n] end end
	local layer, mode = S.LayerNodes(positions, nav.Outdoors, fixed)
	S.Layer = { Mode = mode, Z = fixed or 0, Nodes = #positions, Kept = #layer, Piece = why }
	local features = {}
	for _, ent in ipairs(ents and ents.GetAll() or {}) do
		if ent:CreatedByMap() then
			local kind = S.FeatureKind(ent:GetClass())
			if kind then local p = ent:WorldSpaceCenter() features[#features + 1] = { X = p.x, Y = p.y, Kind = kind } end
		end
	end
	S.Build(layer, features)
	local low, high = math.huge, -math.huge
	for i = 1, S.N do low, high = min(low, S.Spot[i].z), max(high, S.Spot[i].z) end
	TW.Print(string.format("[TW] sectors: %d cells of %d u, worth %.1f (%d map features); layer %s (piece by %s), %d of %d nodes, cell ground z %d..%d", S.N, floor(S.Size), S.Total, #features, mode, why, #layer, #positions, S.N > 0 and low or 0, S.N > 0 and high or 0))
	S.Publish()
end

--- The layer the cells lie on, for the menu: Mode ("surface", "fixed", "all"), Z, Nodes, Kept.
function S.LayerInfo() return S.Layer end

hook.Add("TW_NavReady", "TW_Sectors", function() TW.Job("sectors_build", S.Rebuild) end)
if cvars and cvars.AddChangeCallback then -- a changed layer lays the territory again, once, a second after the last change
	for _, name in ipairs({ "tw_territory_layer", "tw_territory_layer_z" }) do
		cvars.AddChangeCallback(name, function() timer.Create("TW_SectorsLayer", 1, 1, function() S.Rebuild() end) end, "TW_Sectors")
	end
end
hook.Add("PlayerInitialSpawn", "TW_Sectors", function(ply)
	timer.Simple(5, function() if IsValid(ply) and S.N > 0 then S.Publish(ply) end end)
end)
TW.Every("TW_Sectors", S.STEP_S, function() if #TW.ActiveBases() > 0 then S.Step(S.STEP_S) end end)
if (S.N == 0 or not S.Spot[1]) and TW.Nav and TW.Nav.Ready then S.Rebuild() end -- hot reload after the nav is built
