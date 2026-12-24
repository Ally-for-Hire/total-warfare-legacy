-- Infection: the zombie horde grows from its victims. A man a zombie kills rises as one of them (a Combine soldier as a
-- zombine) a few seconds later, in the killer's squad; a zombie that dies may let its headcrab go, which joins its squad.
-- Both go through Inf.AddMember, so the NPC cap holds and a wiped squad gets nothing. Event driven: TW_NPCKilled only.
TW = TW or {}
TW.Infection = TW.Infection or {}
local Ifx = TW.Infection

Ifx.RISE_DELAY, Ifx.HEADCRAB_CHANCE = 2.5, 0.35
-- Archetypes that turn their victims, and what a victim of each infantry look becomes.
Ifx.TURNS = { zombie = true, fastzombie = true, poisonzombie = true, zombine = true, headcrab = true }
Ifx.RISES_AS = { combine = "zombine" }
-- Archetypes that carry a headcrab to let go.
Ifx.CARRIES = { zombie = true, fastzombie = true, poisonzombie = true, zombine = true }

--- What a death leads to: "rise" (the victim turns, as the returned archetype), "crab" (a headcrab goes free), or nil.
function Ifx.Outcome(victimArch, victimKind, killerArch, roll)
	if not victimArch and killerArch and Ifx.TURNS[killerArch] then return "rise", Ifx.RISES_AS[victimKind] or "zombie" end
	if victimArch and Ifx.CARRIES[victimArch] and roll < Ifx.HEADCRAB_CHANCE then return "crab", "headcrab" end
end

hook.Add("TW_NPCKilled", "TW_Infection", function(victim, attacker)
	local killerArch = IsValid(attacker) and attacker.TWArch or nil
	local victimSquad = victim.TW_Squad
	local what, arch = Ifx.Outcome(victim.TWArch, victimSquad and victimSquad.Kind, killerArch, math.random())
	if not what then return end
	local squad = what == "rise" and attacker.TW_Squad or victimSquad
	local pos = victim:GetPos() + Vector(0, 0, 4)
	timer.Simple(what == "rise" and Ifx.RISE_DELAY or 0.1, function()
		local up = TW.Infantry and TW.Infantry.AddMember(squad, arch, pos)
		if up and what == "rise" and TW.Draw then TW.Draw.Take(squad.Base, 1) end -- one of the men it had still to come: free ones fed on big armies
	end)
end)
