-- Hunt leash (sv_infantry_targets.lua Inf.Hunt): a hunt is anchored where it began; a target kited beyond the leash is
-- let go and the anchor cleared.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	local inf = TW.Infantry
	local saved = { Targets = inf.ATTargets, Hostile = inf.ATHostile, SetOrder = inf.SetOrder, Aim = TW.ATAim, CV = TW.CV }
	dofile(root .. "lua/tw/sv_infantry_targets.lua")
	local t = { P = Vector(2000, 0, 0), Value = 100, Escorts = 0, Role = "MBT" }
	inf.ATTargets = function() return { t } end
	inf.ATHostile = function() return true end
	inf.SetOrder = function(s, o) s.Order = o end
	TW.ATAim = { Standoff = function() return 1000 end }
	TW.CV = setmetatable({ ATRange = { GetFloat = function() return 3200 end } }, { __index = saved.CV })
	local s = { Pos = Vector(0, 0, 0), Members = {} }
	check(inf.Hunt(s, 1, 3000) == true and s.HuntAnchor.x == 0, "hunt: a lone vehicle in range is hunted, anchored where the hunt began")
	-- The target backs off and the squad follows: the anchor stays where it was.
	t.P, s.Pos = Vector(4000, 0, 0), Vector(2500, 0, 0)
	check(inf.Hunt(s, 2, 3000) == true and s.HuntAnchor.x == 0, "hunt: following inside the leash keeps the original anchor")
	t.P, s.Pos = Vector(6000, 0, 0), Vector(4000, 0, 0)
	check(inf.Hunt(s, 3, 3000) == false and s.HuntAnchor == nil, "hunt: kited beyond the leash, the target is let go and the anchor cleared")
	-- Two squads of an alliance go after one vehicle, no more.
	local squads, sectors, pack = inf.Squads, TW.Sectors, {}
	TW.Sectors = { Eyes = function(side) return side.Pact end }
	t.P, t.Key = Vector(1000, 0, 0), "tank"
	for i = 1, 4 do pack[i] = { Pos = Vector(0, 0, 0), Members = {}, Base = { Pact = i < 4 and "a1" or "a2" } } end
	inf.Squads = pack
	check(inf.Hunt(pack[1], 4, 3000) and inf.Hunt(pack[2], 4, 3000), "hunt: two squads of an alliance go after a lone vehicle")
	check(not inf.Hunt(pack[3], 4, 3000), "hunt: the third keeps to its own work")
	check(inf.Hunt(pack[1], 5, 3000), "hunt: the hunters stay on it")
	check(inf.Hunt(pack[4], 5, 3000), "hunt: another side's squads are not counted")
	inf.Squads = {}
	check(not inf.Hunt({ Pos = Vector(0, 0, 0), Members = {}, Swarm = true }, 6, 3000), "hunt: creatures, who cannot hurt a hull, follow none")
	inf.Squads, TW.Sectors = squads, sectors
	inf.ATTargets, inf.ATHostile, inf.SetOrder, TW.ATAim, TW.CV = saved.Targets, saved.Hostile, saved.SetOrder, saved.Aim, saved.CV
end
