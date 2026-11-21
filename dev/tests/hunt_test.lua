-- Hunt leash (sv_infantry_targets.lua Inf.Hunt): a hunt is anchored where it began; a target kited beyond the leash is
-- let go and the anchor cleared.
return function(check, root)
	PB.Infantry = PB.Infantry or {}
	local inf = PB.Infantry
	local saved = { Targets = inf.ATTargets, Hostile = inf.ATHostile, SetOrder = inf.SetOrder, Aim = PB.ATAim, CV = PB.CV }
	dofile(root .. "lua/pb/sv_infantry_targets.lua")
	local t = { P = Vector(2000, 0, 0), Value = 100, Escorts = 0, Role = "MBT" }
	inf.ATTargets = function() return { t } end
	inf.ATHostile = function() return true end
	inf.SetOrder = function(s, o) s.Order = o end
	PB.ATAim = { Standoff = function() return 1000 end }
	PB.CV = setmetatable({ ATRange = { GetFloat = function() return 3200 end } }, { __index = saved.CV })
	local s = { Pos = Vector(0, 0, 0), Members = {} }
	check(inf.Hunt(s, 1, 3000) == true and s.HuntAnchor.x == 0, "hunt: a lone vehicle in range is hunted, anchored where the hunt began")
	-- The target backs off and the squad follows: the anchor stays where it was.
	t.P, s.Pos = Vector(4000, 0, 0), Vector(2500, 0, 0)
	check(inf.Hunt(s, 2, 3000) == true and s.HuntAnchor.x == 0, "hunt: following inside the leash keeps the original anchor")
	t.P, s.Pos = Vector(6000, 0, 0), Vector(4000, 0, 0)
	check(inf.Hunt(s, 3, 3000) == false and s.HuntAnchor == nil, "hunt: kited beyond the leash, the target is let go and the anchor cleared")
	inf.ATTargets, inf.ATHostile, inf.SetOrder, PB.ATAim, PB.CV = saved.Targets, saved.Hostile, saved.SetOrder, saved.Aim, saved.CV
end
