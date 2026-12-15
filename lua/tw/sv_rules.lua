-- The rules, level 3 (dev/FOUNDATIONS.md): what each pillar decides from what TW knows (sv_know.lua). Every rule is a
-- pure function of plain numbers, so the headless test (dev/tests/rules_test.lua) proves it. Level 3 only decides:
-- R.Decide writes the decisions to R.Now once a second (and tw_live_rules to a file); nothing here changes the game.
-- Level 4 applies them.
--   Players  a row is a Body where a player sees or soon could, else Abstract; the rows he witnessed are kept
--   Minds    a side's target is the freshest place it knew an enemy to be
--   Map      each cell's use from how much it sees: watch post, open, cover
--   Install  a kind is fielded, and SProps used, only if every machine has the content
--   Bodies   one Hit for every row and every body
--   Forces   each side's purpose from what it is (else the seed and the map): hold, raid or emerge
--   History  deaths leave marks where they happened
--   Cost     the body cap: the war's cap, cut by the measured worst gap and heap growth
TW = TW or {}
TW.Rules = TW.Rules or {}
local R = TW.Rules
local band, lshift, floor, min, max = bit.band, bit.lshift, math.floor, math.min, math.max

--- Is cell c in a set of cells (32-bit words, as sv_know.lua keeps them)? Cell 0 or nil is in no set.
local function In(words, c)
	return words ~= nil and c ~= nil and c > 0 and band(words[floor((c - 1) / 32) + 1] or 0, lshift(1, (c - 1) % 32)) ~= 0
end
R.In = In

local function Count(words)
	local n = 0
	for _, w in ipairs(words or {}) do while w ~= 0 do w = band(w, w - 1) n = n + 1 end end
	return n
end
R.Count = Count

-- Players -------------------------------------------------------------------------------------------------------------

R.HEAR, R.MUFFLED = 3000, 1000 -- a shot carries 3000 u where the way is open, 1000 u through walls
--- Is a sound at squared distance d2 heard? open: its cell is in the listener's Soon (seen from his cell or one step
--- away), so it reaches him round at most one corner; otherwise walls muffle it.
function R.Heard(d2, open)
	local reach = open and R.HEAR or R.MUFFLED
	return d2 < reach * reach
end

--- Body or Abstract for a row standing in `cell` (0: no nav area under it, so nobody can say it is unseen). viewers:
--- list of { Now = words, Soon = words }; a viewer whose Now is unknown (off the cells, cells not built) may see anything.
function R.Tier(cell, viewers)
	if not cell or cell <= 0 then return "Body" end
	for _, v in ipairs(viewers) do
		if not v.Now or In(v.Now, cell) or In(v.Soon, cell) then return "Body" end
	end
	return "Abstract"
end

--- True when the map's visibility data is empty: the cells see little but themselves (a navmesh without it). Then
--- nobody can say anyone is unseen. Counted once per built map.
function R.Blind(m)
	if m.Blind == nil and m.Ready and m.N > 1 then
		local seen = 0
		for c = 1, m.N do seen = seen + Count(m.Vis[c]) end
		m.Blind = seen < 2 * m.N
	end
	return m.Blind == true
end

--- The rows a player has witnessed and that are still here: those he saw before, and those in his Now. seen: the set
--- from the last call (id -> true); rows 1..n with ids and cells. Returns the new set; it never forgets a present row.
function R.Witness(seen, now, n, ids, cells)
	local out = {}
	for i = 1, n do
		local id = ids[i]
		if seen[id] or In(now, cells[i]) then out[id] = true end
	end
	return out
end

-- Minds ---------------------------------------------------------------------------------------------------------------

--- Where a side goes to fight: the freshest place it knew an enemy to be (known: { [enemy] = {T, X, Y, Z} }), or nil
--- when it knows of none. It never sees more than it was told.
function R.Target(known)
	local best, enemy
	for name, e in pairs(known or {}) do
		if not best or e.T > best.T or (e.T == best.T and name < enemy) then best, enemy = e, name end
	end
	return best and { Enemy = enemy, T = best.T, X = best.X, Y = best.Y, Z = best.Z } or nil
end

--- What a squad with nothing else to do is sent to: what its side last knew, when its purpose lets it go that far
--- (raid: anywhere; hold and emerge: within REACH of home), else the post its purpose keeps near home (hold: the nearest
--- watch post, emerge: the nearest cover). home, target, post: { X, Y, Z } or nil. Returns { X, Y, Z, Why } or nil.
R.REACH = 2000
R.POST = { hold = "watch", emerge = "cover" }
function R.Order(purpose, home, target, post)
	if target and (purpose == "raid" or (target.X - home.X) ^ 2 + (target.Y - home.Y) ^ 2 + (target.Z - home.Z) ^ 2 < R.REACH * R.REACH) then
		return { X = target.X, Y = target.Y, Z = target.Z, Why = "search" }
	end
	if post and R.POST[purpose] then return { X = post.X, Y = post.Y, Z = post.Z, Why = R.POST[purpose] } end
end

-- Map -----------------------------------------------------------------------------------------------------------------

--- The cell of use `want` nearest a point (cells 1..n at xs, ys, zs), or nil when none has that use.
function R.Nearest(uses, xs, ys, zs, n, want, x, y, z)
	local best, bestD
	for c = 1, n do
		if uses[c] == want then
			local d = (xs[c] - x) ^ 2 + (ys[c] - y) ^ 2 + (zs[c] - z) ^ 2
			if not bestD or d < bestD then best, bestD = c, d end
		end
	end
	return best
end

--- The post a side takes near home (level 6): `want` counted from the threat's cell when one is known. Cover is the
--- nearest cell to (x, y, z) that the threat cannot see, a cover cell first; a watch post is the nearest cell that sees
--- it, a watch cell first. With no threat cell (or no cell that fits), the nearest cell of the use (R.Nearest).
--- vis: each cell's seen set (words); the threat sees a cell when that cell is in vis[threat].
function R.Post(uses, vis, xs, ys, zs, n, want, x, y, z, threat)
	if threat and vis[threat] and (want == "cover" or want == "watch") then
		local seeing = want == "watch"
		local best, bestD, bestUse
		for c = 1, n do
			if In(vis[threat], c) == seeing then
				local use = uses[c] == want
				local d = (xs[c] - x) ^ 2 + (ys[c] - y) ^ 2 + (zs[c] - z) ^ 2
				if not bestD or (use and not bestUse) or (use == bestUse and d < bestD) then best, bestD, bestUse = c, d, use end
			end
		end
		if best then return best end
	end
	return R.Nearest(uses, xs, ys, zs, n, want, x, y, z)
end

--- Each cell's use from how many cells it sees: twice the median or more is a watch post, half or less is cover, the
--- rest is open ground. Returns the uses (cell -> name) and the median.
function R.Uses(vis, n)
	local seen, sorted = {}, {}
	for c = 1, n do seen[c] = Count(vis[c]) sorted[c] = seen[c] end
	table.sort(sorted)
	local mid = sorted[math.ceil(n / 2)] or 0
	local uses = {}
	for c = 1, n do uses[c] = seen[c] >= 2 * mid and "watch" or seen[c] * 2 <= mid and "cover" or "open" end
	return uses, mid
end

-- Install -------------------------------------------------------------------------------------------------------------

--- What may be used: kinds (name -> list of models) whose every model every machine has, and SProps if every machine
--- has it. machines: list of { SProps = bool, Models = { [model] = true } }. Returns the sorted names and the SProps flag.
function R.Allowed(kinds, machines)
	local names, sprops = {}, #machines > 0
	for _, m in ipairs(machines) do sprops = sprops and m.SProps == true end
	for name, models in pairs(kinds) do
		local ok = #machines > 0
		for _, mdl in ipairs(models) do
			for _, m in ipairs(machines) do if not (m.Models and m.Models[mdl]) then ok = false end end
		end
		if ok then names[#names + 1] = name end
	end
	table.sort(names)
	return names, sprops
end

-- Bodies --------------------------------------------------------------------------------------------------------------

--- One hit, the same for a row and a body: the health left (never below 0) and whether it died. An amount that is not
--- a number, is NaN or is negative does nothing (damage comes from other code and is untrusted).
function R.Hit(hp, amount)
	if type(amount) ~= "number" or amount ~= amount or amount < 0 then amount = 0 end
	local left = max(0, (tonumber(hp) or 0) - amount)
	return left, left <= 0
end

-- Forces --------------------------------------------------------------------------------------------------------------

R.PURPOSES = { "hold", "raid", "emerge" }
local function Hash(s)
	local h = 5381
	for i = 1, #s do h = band(h * 33 + s:byte(i), 0x7fffffff) end
	return h
end
--- What a faction is sent to do, from the owner's premise (dev/FOUNDATIONS.md "Paths", Forces): the Combine is sent to
--- hold, the Resistance raids, creatures emerged. The faction is the side's name before its number ("combine 1").
R.NATURE = { combine = "hold", civil_protection = "hold", police = "hold", overwatch = "hold", rebels = "raid", resistance = "raid",
	citizens = "raid", antlions = "emerge", zombies = "emerge", headcrabs = "emerge", xen = "emerge" }
--- A side's purpose in this world: its faction's nature, else fixed by the seed, the map and the side's name, so it is
--- the same every time it is asked (written once per world by construction).
function R.Purpose(seed, map, side)
	local nature = R.NATURE[(tostring(side):match("^(%S+)") or ""):lower()]
	if nature then return nature end
	return R.PURPOSES[Hash(tostring(seed) .. "|" .. tostring(map) .. "|" .. tostring(side)) % #R.PURPOSES + 1]
end

-- History -------------------------------------------------------------------------------------------------------------

R.MARK = 128 -- deaths in one 128 u square and storey make one mark
--- Marks from the chronicle ({ {T, Side, X, Y, Z} }): one per place, with how many died there, first and last.
function R.Marks(chronicle)
	local by, list = {}, {}
	for _, e in ipairs(chronicle) do
		local key = (floor(e.X / R.MARK) + 1024) * 4194304 + (floor(e.Y / R.MARK) + 1024) * 2048 + floor(e.Z / R.MARK) + 1024
		local m = by[key]
		if not m then
			m = { Key = key, X = floor(e.X), Y = floor(e.Y), Z = floor(e.Z), N = 0, First = e.T, Side = e.Side }
			by[key], list[#list + 1] = m, m
		end
		m.N, m.Last = m.N + 1, e.T
	end
	return list
end

-- Cost ----------------------------------------------------------------------------------------------------------------

R.GAP_TICKS, R.GROW_KBS, R.EDICT_KEEP, R.CAP_MIN = 4, 2048, 1024, 4
R.HEAP_ROWS = 40 -- seconds of samples before the heap's growth is judged
--- Heap growth in KB/s from once-a-second samples { t, x = heap KB }, oldest first: the rise of the floor (what a
--- collection leaves) from the older half to the newer. nil until R.HEAP_ROWS samples.
function R.HeapGrowth(rows)
	if #rows < R.HEAP_ROWS then return nil end
	local mid = floor(#rows / 2)
	local function Low(from, to)
		local low = rows[from]
		for k = from + 1, to do if rows[k].x < low.x then low = rows[k] end end
		return low
	end
	local old, new = Low(1, mid), Low(mid + 1, #rows)
	return max((new.x - old.x) / (new.t - old.t), 0)
end

--- How many bodies may exist: the war's cap (ceiling), cut in proportion when the worst gap between ticks passes four
--- ticks or the heap grows faster than 2 MB/s, never into the last 1024 edicts, never under 4 (or the ceiling).
--- b: K.Budget() { TickMs, WorstGapMs, HeapGrowKBs, EdictRoom }.
function R.BodyCap(b, ceiling)
	local scale, gapLimit = 1, R.GAP_TICKS * (b.TickMs or 15)
	if b.WorstGapMs and b.WorstGapMs > gapLimit then scale = min(scale, gapLimit / b.WorstGapMs) end
	if b.HeapGrowKBs and b.HeapGrowKBs > R.GROW_KBS then scale = min(scale, R.GROW_KBS / b.HeapGrowKBs) end
	local cap = floor(ceiling * scale)
	if b.EdictRoom then cap = min(cap, b.EdictRoom - R.EDICT_KEEP) end
	return max(min(R.CAP_MIN, ceiling), cap)
end

-- The decisions, once a second; level 4 (sv_apply.lua and the callers it names) reads them ---------------------------

--- Is a row in `cell` a Body now? Until the first decision every row is (nobody's sight is known yet).
function R.IsBody(cell)
	return not R.Viewers or R.Tier(cell, R.Viewers) == "Body"
end
--- May kind `name` (a TW.Arch name) be fielded now? Not until the first decision has heard from the machines.
function R.Fielded(name)
	return R.Now ~= nil and R.Now.KindSet[name] == true
end

R.Seen = R.Seen or {} -- [UserID] = { [row id] = true }: what each player witnessed
local mapUses = {} -- { Name, Uses, Mid } for the loaded map, once its cells are built

local function Machines(k)
	local list, waiting = { k.Install.Server }, false
	for _, ply in ipairs(player.GetHumans()) do
		local c = k.Install.Clients[ply:SteamID64() or tostring(ply:UserID())]
		if c and c.Models then list[#list + 1] = c else waiting = true end
	end
	return list, waiting
end

function R.Decide()
	local k = TW.Know
	if not (k and k.Map and k.Install.Server) then return end
	local t0, m, r = SysTime(), k.Map, k.Rows
	local out = { T = CurTime(), Tier = {}, Ids = {}, Witnessed = {}, Targets = {}, Purposes = {} }
	-- Players
	local viewers = {}
	for _, ply in ipairs(player.GetHumans()) do
		local o = k.Players[ply:UserID()]
		viewers[#viewers + 1] = { Id = ply:UserID(), Now = o and o.Cell and m.Ready and not R.Blind(m) and m.Vis[o.Cell] or nil, Soon = o and o.Soon }
	end
	for i = 1, r.N do
		out.Tier[i] = R.Tier(r.Cell[i], viewers)
		out.Ids[i] = IsValid(r.Ent[i]) and r.Ent[i]:EntIndex() or -i
	end
	R.Viewers = viewers
	for _, v in ipairs(viewers) do
		R.Seen[v.Id] = R.Witness(R.Seen[v.Id] or {}, v.Now, r.N, out.Ids, r.Cell)
		out.Witnessed[v.Id] = R.Seen[v.Id]
	end
	-- Minds
	for side, s in pairs(k.Sides) do out.Targets[side] = R.Target(s.Known) end
	-- Map
	if m.Ready and mapUses.Name ~= m.Name then
		local uses, mid = R.Uses(m.Vis, m.N)
		mapUses = { Name = m.Name, Uses = uses, Mid = mid }
	end
	out.Uses, out.UsesMid = mapUses.Name == m.Name and mapUses.Uses or nil, mapUses.Mid
	-- Install
	local kinds = {}
	for name, def in pairs(TW.Arch and TW.Arch.ByName or {}) do kinds[name] = def.Models end
	local machines, waiting = Machines(k)
	out.Kinds, out.SProps = R.Allowed(kinds, machines)
	out.KindSet = {}
	for _, name in ipairs(out.Kinds) do out.KindSet[name] = true end
	out.Machines, out.Waiting = #machines, waiting
	-- Forces
	local f = k.Forces()
	for side in pairs(f.Sides) do out.Purposes[side] = R.Purpose(f.Seed, f.Map, side) end
	-- History
	out.Marks = R.Marks(k.Chronicle)
	-- Cost
	out.Budget = k.Budget()
	out.Ceiling = TW.Gov.MaxNPCs()
	out.Cap = R.BodyCap(out.Budget, out.Ceiling)
	out.Ms = (SysTime() - t0) * 1000
	R.Now = out
end

if SERVER and timer then timer.Create("TW_Rules", 1, 0, R.Decide) end

return R
