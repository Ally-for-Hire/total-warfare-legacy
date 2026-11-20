-- Hunt leash (sv_infantry_targets.lua Inf.Hunt): a hunt is anchored where it began; a target kited beyond the leash is
-- let go and the anchor cleared.
return function(Check, Root)
	PB.Infantry = PB.Infantry or {}
	local Inf = PB.Infantry
	local Saved = { Targets = Inf.ATTargets, Hostile = Inf.ATHostile, SetOrder = Inf.SetOrder, Aim = PB.ATAim, CV = PB.CV }
	dofile(Root .. "lua/pb/sv_infantry_targets.lua")
	local T = { P = Vector(2000, 0, 0), Value = 100, Escorts = 0, Role = "MBT" }
	Inf.ATTargets = function() return { T } end
	Inf.ATHostile = function() return true end
	Inf.SetOrder = function(S, O) S.Order = O end
	PB.ATAim = { Standoff = function() return 1000 end }
	PB.CV = setmetatable({ ATRange = { GetFloat = function() return 3200 end } }, { __index = Saved.CV })
	local S = { Pos = Vector(0, 0, 0), Members = {} }
	Check(Inf.Hunt(S, 1, 3000) == true and S.HuntAnchor.x == 0, "hunt: a lone vehicle in range is hunted, anchored where the hunt began")
	-- The target backs off and the squad follows: the anchor stays where it was.
	T.P, S.Pos = Vector(4000, 0, 0), Vector(2500, 0, 0)
	Check(Inf.Hunt(S, 2, 3000) == true and S.HuntAnchor.x == 0, "hunt: following inside the leash keeps the original anchor")
	T.P, S.Pos = Vector(6000, 0, 0), Vector(4000, 0, 0)
	Check(Inf.Hunt(S, 3, 3000) == false and S.HuntAnchor == nil, "hunt: kited beyond the leash, the target is let go and the anchor cleared")
	Inf.ATTargets, Inf.ATHostile, Inf.SetOrder, PB.ATAim, PB.CV = Saved.Targets, Saved.Hostile, Saved.SetOrder, Saved.Aim, Saved.CV
end
