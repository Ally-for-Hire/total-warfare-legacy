-- Griefing props near bases (PLAN Phase 6: "griefing props near a base are reported, not fought"). A player can box a
-- base in with props so nothing can be pasted or drive out. PB does not shoot at props or delete them on its own: every
-- SCAN_DT s it lists player-owned props (prop protection owner, CPPI) within SPAWN_R of each active base, and the PB Menu
-- problem list names the base, how many and whose, with an admin-only button that removes exactly those props.
-- Cost: one sphere query per active base per SCAN_DT s.
PB.Grief = PB.Grief or {}
local grief = PB.Grief

local SCAN_DT, SPAWN_R, MAX_NAMES = 10, 1600, 3
grief.ByBase = grief.ByBase or {} -- [base] = { Name, N, Owners = { nick, ... }, Props = { ent, ... } }

--- Player-owned props that sit where this base pastes and drives out. Pure in its inputs, so it is testable.
function grief.Scan(base, found)
	local props, owners, seen = {}, {}, {}
	for _, ent in ipairs(found) do
		if IsValid(ent) and not PB.IsWarEntity(ent) and ent.CPPIGetOwner then
			local owner = ent:CPPIGetOwner()
			if IsValid(owner) and owner:IsPlayer() then
				props[#props + 1] = ent
				local nick = owner:Nick()
				if not seen[nick] then seen[nick] = true owners[#owners + 1] = nick end
			end
		end
	end
	if #props == 0 then return nil end
	return { Name = base:GetFactionName(), N = #props, Owners = owners, Props = props }
end

--- One problem row per boxed-in base (NC.Diagnose rows; the fix "grief_clear" removes the listed props).
function grief.Problems()
	local out = {}
	for base, record in pairs(grief.ByBase) do
		if IsValid(base) then
			local names = {}
			for i = 1, math.min(#record.Owners, MAX_NAMES) do names[i] = record.Owners[i] end
			local who = table.concat(names, ", ") .. (#record.Owners > MAX_NAMES and (" and " .. (#record.Owners - MAX_NAMES) .. " more") or "")
			out[#out + 1] = { Id = "grief_" .. base:EntIndex(), Sev = 2,
				Text = string.format("%d player prop%s inside %s's spawn area (%s). New vehicles may not fit or may not be able to drive out.",
					record.N, record.N == 1 and "" or "s", record.Name, who),
				Fix = "grief_clear", FixLabel = "Remove them", Admin = true }
		end
	end
	return out
end

--- Removes the props last reported for every base (admin fix). Returns how many were removed.
function grief.Clear()
	local removed = 0
	for base, record in pairs(grief.ByBase) do
		for _, ent in ipairs(record.Props) do
			if IsValid(ent) and not PB.IsWarEntity(ent) then ent:Remove() removed = removed + 1 end
		end
		grief.ByBase[base] = nil
	end
	return removed
end

timer.Create("PB_GriefScan", SCAN_DT, 0, function()
	if not PB.CV.Enabled:GetBool() then return end
	local live = {}
	for _, base in ipairs(PB.ActiveBases()) do
		live[base] = true
		grief.ByBase[base] = grief.Scan(base, ents.FindInSphere(base:GetPos(), SPAWN_R))
	end
	for base in pairs(grief.ByBase) do if not live[base] then grief.ByBase[base] = nil end end
end)
