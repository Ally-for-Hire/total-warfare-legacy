-- Fair share of the global unit cap (sv_quota.lua; the hand-back in sv_commander.lua): a base at its share takes no slot while a rival is starved, and an
-- over-share base hands back one dormant, unwatched vehicle when the cap is full.
return function(check, root)
	local saved = { AB = PB.ActiveBases, Cmd = PB.Commander, V = PB.Vehicles, Gov = PB.Gov, All = PB.Units.All, NH = PB.Units.NearestHuman2,
		Every = PB.Sched.Every }
	local function MkBase(name, count, max)
		return { N = count, PBState = {}, GetBaseActive = function() return true end, GetUnitCount = function(b) return b.N end,
			GetMaxUnits = function() return max or 8 end, GetFactionName = function() return name end }
	end
	local a, b = MkBase("Crimson", 4), MkBase("Azure", 0)
	local bases = { a, b }
	PB.ActiveBases = function() return bases end
	PB.Vehicles = PB.Vehicles or { Queue = {} }
	PB.Vehicles.Queue = PB.Vehicles.Queue or {}
	local cap = 4
	PB.Gov = { MaxUnits = function() return cap end }
	PB.Commander = nil
	PB.Sched.Every = function() end
	dofile(root .. "lua/pb/sv_quota.lua")
	dofile(root .. "lua/pb/sv_commander.lua")
	local cmd, q = PB.Commander, PB.Quota
	check("share: ceil(cap / bases)", q.Share(4, 2) == 2 and q.Share(5, 2) == 3 and q.Share(1, 3) == 1)
	check("share: a starved rival is found", q.Starved(a, 2) == b)
	check("share: the starved base is not held back", q.OverShare(b, 0) == false)
	check("share: the full base is held back", q.OverShare(a, 4) == true)
	b.N = 2
	check("share: no rival starved, no hold", q.OverShare(a, 4) == false)
	-- A rival whose missing vehicles are slots it turned into rifle squads (Inf.WarSlots: FreeSlots) uses its share
	-- (live ws101 emp_alpinerush_b3: Crimson traded a vehicle for squads, Azure bought the slot, then handed it back
	-- to a base that did not want it).
	b.N, b.PBState.FreeSlots = 1, 1
	check("share: a rival using its missing slots for squads is not starved", q.Starved(a, 2) == nil and q.OverShare(a, 4) == false)
	b.PBState.FreeSlots = nil
	check("share: one vehicle short with no squads in its place is starved", q.Starved(a, 2) == b)
	-- So is one whose replacement is already bought and being pasted (live ws106 gm_construct: Crimson spawned a WPV-12
	-- and recycled it at once, a slot handed to a rival that was already refilling it).
	b.N, b.PBState.Pending = 1, 1
	check("share: a rival refilling its slot (a purchase pending) is not starved", q.Starved(a, 2) == nil)
	b.PBState.Pending = nil
	b.N = 1
	b.N = 2
	b.GetMaxUnits = function() return 0 end
	b.N = 0
	check("share: a rival with no cap of its own is not starved", q.OverShare(a, 4) == false)
	bases = { a }
	check("share: one base keeps the whole cap", q.OverShare(a, 4) == false)
	local savedCap, savedBases = cap, bases
	cap, bases = 0, { a, b }
	check("share: a global cap of 0 gives every base 0, not the share's floor of 1", q.CapNow(a, 0) == 0 and q.CapNow(b, 0) == 0)
	cap, bases = savedCap, savedBases

	-- Yield (Commander.Reassign): Crimson holds the whole cap of 4, Azure is on 0. A freed slot gates the next hand-back:
	-- none again until someone fills it, and none of this is timed.
	b.GetMaxUnits, bases = function() return 8 end, { a, b }
	a.GetPoints = function() return 0 end
	local recycled, picked, all, rival = 0, nil, {}, {}
	local function Recycle(u) recycled, picked = recycled + 1, u.Tag u.Alive = false end
	local function Fresh(dormant)
		all, rival, b.N = {}, {}, 0
		for i = 1, 4 do all[i] = { Alive = true, Dormant = dormant and i > 1, Pos = Vector(i, 0, 0), Recycle = Recycle, Tag = i } end
	end
	local function Mine() local o = {} for _, u in ipairs(all) do if u.Alive then o[#o + 1] = u end end return o end
	PB.Units.All = function() local o = Mine() for _, r in ipairs(rival) do o[#o + 1] = r end return o end
	local near = math.huge
	PB.Units.NearestHuman2 = function() return near end
	local s = { Stats = {}, Pending = 0 }
	Fresh(true)
	cmd.Reassign(a, s, Mine(), 100)
	check("yield: an over-share base hands back one dormant unit", recycled == 1 and s.Stats.Yielded == 1)
	cmd.Reassign(a, s, Mine(), 100)
	check("yield: none again while the freed slot is unfilled", recycled == 1)
	rival[1], b.N = { Alive = true }, 1
	cmd.Reassign(a, s, Mine(), 101)
	check("yield: once the rival fills it and is still starved, the next goes at once", recycled == 2)
	Fresh(true)
	near = 100 * 100
	cmd.Reassign(a, s, Mine(), 200)
	check("yield: never a unit a player is near", recycled == 2)
	near = math.huge
	b.N = 2
	cmd.Reassign(a, s, Mine(), 300)
	check("yield: none once the rival has its share", recycled == 2)
	b.N = 0
	cap = 8
	cmd.Reassign(a, s, Mine(), 400)
	check("yield: none while the cap has room", recycled == 2)
	-- War vehicles are rarely asleep (live ws71 gm_construct, 900 s: Crimson yielded twice; Azure, under its share, sat on
	-- 1646 supply with two vehicles): with none dormant, a calm one (Quota.Calm) is handed back, never one in a fight.
	cap = 4
	Fresh(false)
	for _, u in ipairs(all) do u.Target = {} end
	all[3].Target = nil
	cmd.Reassign(a, s, Mine(), 500)
	check("yield: with none asleep, a calm unit is handed back", recycled == 3 and picked == 3)
	Fresh(false)
	for _, u in ipairs(all) do u.Target = {} end
	cmd.Reassign(a, s, Mine(), 600)
	check("yield: never a unit in a fight", recycled == 3)
	for _, u in ipairs(all) do u.Target, u.ThreatTime, u.ThreatPt, u.ThreatSpot, u.ThreatBy = nil, 605, Vector(900, 0, 0), u.Pos, false end
	all[2].ThreatTime = 608 -- just hit
	cmd.Reassign(a, s, Mine(), 610)
	check("yield: never one just hit or threatened", recycled == 3)
	-- The hot zone holder's extra slot is its own (live ws99 emp_caverats_rv1a: Azure, 3 of a share of 2 with the hot zone,
	-- handed a slot back and bought it again itself, seven times in 600 s): it never yields that slot, and holds no more.
	local savedHot = q.HotBonus
	q.HotBonus = function(base) return base == a and 1 or 0 end
	Fresh(false)
	all[4].Alive, rival, b.N = false, { { Alive = true } }, 1
	local before = recycled
	cmd.Reassign(a, s, Mine(), 700)
	check("yield: the hot zone holder keeps its extra slot", recycled == before)
	check("yield: the hot zone holder at its share plus the hot slot buys no more", q.AtCap(a, 3) == true)
	q.HotBonus = savedHot
	-- What the HUD shows as "Vehicles n/cap": the cap a base may field now, not its paper cap.
	cap, bases = 4, { a, b }
	a.GetMaxUnits, b.GetMaxUnits = function() return 8 end, function() return 8 end
	a.N, b.N = 4, 0
	PB.Units.All = function() return { 1, 2, 3, 4 } end
	check("cap now: a starved base shows its share, though the cap is full", q.CapNow(b, 0) == 2)
	check("cap now: a base over its share shows what it holds (it hands slots back)", q.CapNow(a, 4) == 4)
	a.N, b.N = 2, 2
	check("cap now: both at their share show it", q.CapNow(a, 2) == 2 and q.CapNow(b, 2) == 2)
	bases = { a }
	PB.Units.All = function() return { 1 } end
	check("cap now: one base may use the whole cap", q.CapNow(a, 1) == 4)
	a.GetMaxUnits = function() return 3 end
	check("cap now: never above the base's own cap", q.CapNow(a, 1) == 3)

	PB.ActiveBases, PB.Commander, PB.Vehicles, PB.Gov, PB.Sched.Every = saved.AB, saved.Cmd, saved.V, saved.Gov, saved.Every
	PB.Units.All, PB.Units.NearestHuman2 = saved.All, saved.NH
end
