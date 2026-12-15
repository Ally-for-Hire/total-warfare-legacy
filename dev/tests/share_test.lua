-- The global unit cap split evenly (sv_quota.lua; the hand-back in sv_commander.lua): each base fields at most
-- min(its own cap, ceil(cap / active bases)), never a rival's unused slots, and one over that hands back a calm,
-- unwatched vehicle.
return function(check, root)
	local saved = { AB = TW.ActiveBases, Cmd = TW.Commander, V = TW.Vehicles, Gov = TW.Gov, All = TW.Units.All, NH = TW.Units.NearestHuman2,
		Every = timer.Create }
	local function MkBase(name, count, max)
		return { N = count, TWState = {}, GetBaseActive = function() return true end, GetUnitCount = function(b) return b.N end,
			GetMaxUnits = function() return max or 8 end, GetFactionName = function() return name end }
	end
	local a, b = MkBase("Crimson", 0), MkBase("Azure", 0)
	local bases = { a, b }
	TW.ActiveBases = function() return bases end
	TW.Vehicles = TW.Vehicles or { Queue = {} }
	TW.Vehicles.Queue = TW.Vehicles.Queue or {}
	local cap = 6
	TW.Gov = { MaxUnits = function() return cap end }
	TW.Commander = nil
	timer.Create = function() end
	dofile(root .. "lua/tw/sv_quota.lua")
	dofile(root .. "lua/tw/sv_commander.lua")
	local outcome = TW.Commander.PurchaseOutcome
	check(outcome and outcome(60, 400, 200) > outcome(400, 0, 200), "purchase outcome: killing twice its price beats a long quiet life (ARSENAL A3)")
	check(outcome and outcome(400, 0, 200) > 0 and outcome(0, 0, 200) == 0 and outcome(999, 9999, 1) == 1, "purchase outcome: a survivor is not zero; bounded 0-1")
	local cmd, q = TW.Commander, TW.Quota
	TW.Units.All = function() return { 1 } end
	check("share: ceil(cap / bases)", q.Share(4, 2) == 2 and q.Share(5, 2) == 3 and q.Share(1, 3) == 1)
	-- Live gm_desertdriving_2017, tw_max_units 6: Azure held 1 and Crimson's HUD read 5 (it could borrow Azure's unused
	-- slots), 8 shown across the two sides.
	check("share: two sides on a cap of 6 may field 3 each, however few the rival holds", q.CapNow(a) == 3 and q.CapNow(b) == 3)
	check("share: a base at its share is at cap though the global cap has room", q.AtCap(a, 3) and not q.AtCap(b, 2))
	check("share: over the share is over", q.OverShare(a, 4) == true and q.OverShare(a, 3) == false)
	bases = { a }
	check("share: one base keeps the whole cap", q.CapNow(a) == 6 and not q.AtCap(a, 5))
	a.GetMaxUnits = function() return 3 end
	check("share: never above the base's own cap", q.CapNow(a) == 3)
	a.GetMaxUnits = function() return 8 end
	-- Live gm_marsh: two hordes saved with a vehicle limit of 0 still took shares of the 6, so each gun side got 1.
	local none = MkBase("Horde", 0, 0)
	bases = { a, b, none }
	check("share: a base that may field nothing takes no share of the cap", q.CapNow(a) == 3 and q.CapNow(none) == 0)
	cap, bases = 0, { a, b }
	check("share: a global cap of 0 gives every base 0, not the share's floor of 1", q.CapNow(a) == 0 and q.CapNow(b) == 0)

	-- Yield (Commander.Reassign): Crimson holds 4 of a cap of 4 shared by two (share 2). It hands back one a plan until it
	-- is at its share, and none of this is timed.
	cap = 4
	a.GetPoints = function() return 0 end
	local recycled, picked, all = 0, nil, {}
	local function Recycle(u) recycled, picked = recycled + 1, u.Tag u.Alive = false end
	local function Fresh()
		all = {}
		for i = 1, 4 do all[i] = { Alive = true, Pos = Vector(i, 0, 0), Recycle = Recycle, Tag = i } end
	end
	local function Mine() local o = {} for _, u in ipairs(all) do if u.Alive then o[#o + 1] = u end end return o end
	TW.Units.All = function() return Mine() end
	local near = math.huge
	TW.Units.NearestHuman2 = function() return near end
	local s = { Stats = {}, Pending = 0 }
	Fresh()
	cmd.Reassign(a, s, Mine(), 100)
	check("yield: an over-share base hands back one calm unit", recycled == 1 and s.Stats.Yielded == 1)
	cmd.Reassign(a, s, Mine(), 101)
	check("yield: and the next on the next plan, down to its share", recycled == 2)
	cmd.Reassign(a, s, Mine(), 102)
	check("yield: none once at its share", recycled == 2)
	Fresh()
	cap = 6
	cmd.Reassign(a, s, Mine(), 150)
	check("yield: over its share with room in the global cap still hands back", recycled == 3)
	cap = 4
	Fresh()
	near = 100 * 100
	cmd.Reassign(a, s, Mine(), 200)
	check("yield: never a unit a player is near", recycled == 3)
	near = math.huge
	-- War vehicles are rarely asleep: with none dormant, a calm one (Quota.Calm) is handed back, never one in a fight.
	Fresh()
	for _, u in ipairs(all) do u.Target = {} end
	all[3].Target = nil
	cmd.Reassign(a, s, Mine(), 500)
	check("yield: with none asleep, a calm unit is handed back", recycled == 4 and picked == 3)
	Fresh()
	for _, u in ipairs(all) do u.Target = {} end
	cmd.Reassign(a, s, Mine(), 600)
	check("yield: never a unit in a fight", recycled == 4)
	for _, u in ipairs(all) do u.Target, u.ThreatTime, u.ThreatPt, u.ThreatSpot, u.ThreatBy = nil, 605, Vector(900, 0, 0), u.Pos, false end
	all[2].ThreatTime = 608 -- just hit
	cmd.Reassign(a, s, Mine(), 610)
	check("yield: never one just hit or threatened", recycled == 4)

	TW.ActiveBases, TW.Commander, TW.Vehicles, TW.Gov, timer.Create = saved.AB, saved.Cmd, saved.V, saved.Gov, saved.Every
	TW.Units.All, TW.Units.NearestHuman2 = saved.All, saved.NH
end
