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
	b.GetMaxUnits = function() return 0 end
	b.N = 0
	check("share: a rival with no cap of its own is not starved", q.OverShare(a, 4) == false)
	bases = { a }
	check("share: one base keeps the whole cap", q.OverShare(a, 4) == false)
	local savedCap, savedBases = cap, bases
	cap, bases = 0, { a, b }
	check("share: a global cap of 0 gives every base 0, not the share's floor of 1", q.CapNow(a, 0) == 0 and q.CapNow(b, 0) == 0)
	cap, bases = savedCap, savedBases

	-- Yield: Crimson holds the whole cap of 4, Azure is on 0.
	b.GetMaxUnits, b.N, bases = function() return 8 end, 0, { a, b }
	local recycled, mine = 0, {}
	for i = 1, 4 do mine[i] = { Alive = true, Dormant = i > 1, Pos = Vector(i, 0, 0), Recycle = function() recycled = recycled + 1 end } end
	PB.Units.All = function() return mine end
	local near = math.huge
	PB.Units.NearestHuman2 = function() return near end
	local s = { Stats = {} }
	cmd.Yield(a, s, mine, 100)
	check("yield: an over-share base hands back one dormant unit", recycled == 1 and s.Stats.Yielded == 1)
	cmd.Yield(a, s, mine, 110)
	check("yield: at most one per 30 s", recycled == 1)
	near = 100 * 100
	cmd.Yield(a, s, mine, 200)
	check("yield: never a unit a player is near", recycled == 1)
	near = math.huge
	b.N = 2
	cmd.Yield(a, s, mine, 300)
	check("yield: none once the rival has its share", recycled == 1)
	b.N = 0
	cap = 8
	cmd.Yield(a, s, mine, 400)
	check("yield: none while the cap has room", recycled == 1)
	-- War vehicles are rarely asleep (live ws71 gm_construct, 900 s: Crimson yielded twice; Azure, under its share, sat on
	-- 1646 supply with two vehicles): with none dormant, a calm one (Quota.Calm) is handed back, never one in a fight.
	cap = 4
	for _, u in ipairs(mine) do u.Dormant, u.Target = false, {} end
	local picked
	mine[3].Target = nil
	mine[3].Recycle = function() recycled = recycled + 1 picked = 3 end
	cmd.Yield(a, s, mine, 500)
	check("yield: with none asleep, a calm unit is handed back", recycled == 2 and picked == 3)
	for _, u in ipairs(mine) do u.Target = {} end
	cmd.Yield(a, s, mine, 600)
	check("yield: never a unit in a fight", recycled == 2)
	for _, u in ipairs(mine) do u.Target = nil end
	mine[2].LastHit = 595
	mine[2].Recycle = function() recycled = recycled + 1 picked = 2 end
	mine[3].ThreatTime, mine[4].ThreatTime, mine[1].ThreatTime = 598, 598, 598
	cmd.Yield(a, s, mine, 610)
	check("yield: never one just hit or threatened", recycled == 2)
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
