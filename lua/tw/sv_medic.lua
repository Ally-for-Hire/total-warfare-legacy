-- Medics (Inf.Kinds[kind].Special with Medic): every PERIOD s a living medic heals the most hurt squadmate within REACH by
-- HEAL, never past its maximum. Cost per period: O(soldiers in squads that have a medic); no per-tick work.
TW = TW or {}
TW.Medic = TW.Medic or {}
local Med = TW.Medic
Med.PERIOD, Med.REACH, Med.HEAL = 2, 220, 12

--- The squadmate a medic at Pos should heal: the lowest health fraction below full within REACH (not the medic). Pure.
function Med.Patient(medic, members, pos)
	local best, bestFrac = nil, 1
	for _, member in ipairs(members) do
		if member ~= medic and member:IsValid() and member:Health() > 0 then
			local frac = member:Health() / math.max(1, member:GetMaxHealth())
			if frac < bestFrac and member:GetPos():DistToSqr(pos) <= Med.REACH * Med.REACH then best, bestFrac = member, frac end
		end
	end
	return best
end

timer.Create("TW_Medics", Med.PERIOD, 0, function()
	local inf = TW.Infantry
	if not (inf and inf.Squads) then return end
	for _, squad in ipairs(inf.Squads) do
		for _, medic in ipairs(squad.Members) do
			if medic.TW_Medic and medic:IsValid() and medic:Health() > 0 then
				local patient = Med.Patient(medic, squad.Members, medic:GetPos())
				if patient then patient:SetHealth(math.min(patient:GetMaxHealth(), patient:Health() + Med.HEAL)) end
			end
		end
	end
end)
