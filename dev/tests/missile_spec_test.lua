-- One source per missile number (review P2-4): a kind's speed, turn rate and aim error live in KINDS; the anti-tank kind
-- names its pb_at_* convars there instead of copying their defaults, and Inf.ATSpec reads either at launch.
return function(check, root)
	local savedCV, savedEvery, savedPre = PB.CV, PB.Sched.Every, util.PrecacheModel
	local function F(v) return { GetFloat = function() return v end } end
	PB.CV = setmetatable({ ATSpeed = F(1234), ATTurn = F(21), ATAimError = F(2.5) }, { __index = savedCV })
	PB.Sched.Every, util.PrecacheModel, MASK_SHOT = function() end, function() end, MASK_SHOT or 0
	dofile(root .. "lua/pb/sv_infantry_missile.lua")
	local inf = PB.Infantry
	local at, aa = inf.ATKinds.at, inf.ATKinds.aa
	check(inf.ATSpec(at, "Speed") == 1234 and inf.ATSpec(at, "Turn") == 21 and inf.ATSpec(at, "AimError") == 2.5,
		"missile spec: anti-tank speed, turn and aim error come from their convars")
	check(inf.ATSpec(aa, "Speed") == aa.Speed and inf.ATSpec(aa, "Turn") == aa.Turn and inf.ATSpec(aa, "AimError") == 0,
		"missile spec: the Stinger keeps its own numbers and aims true")
	check(at.Speed == nil and at.Turn == nil and inf.ATReach() == 1234 * 30, "missile spec: no copied anti-tank default; reach follows the speed")
	PB.CV, PB.Sched.Every, util.PrecacheModel = savedCV, savedEvery, savedPre
end
