-- Griefing props near bases (PLAN Phase 6: "griefing props near a base are reported, not fought"). A player can box a
-- base in with props so nothing can be pasted or drive out. PB does not shoot at props or delete them on its own: every
-- SCAN_DT s it lists player-owned props (prop protection owner, CPPI) within SPAWN_R of each active base, and the PB Menu
-- problem list names the base, how many and whose, with an admin-only button that removes exactly those props.
-- Cost: one sphere query per active base per SCAN_DT s.
PB.Grief = PB.Grief or {}
local G = PB.Grief

local SCAN_DT, SPAWN_R, MAX_NAMES = 10, 1600, 3
G.SpawnR = SPAWN_R
G.ByBase = G.ByBase or {} -- [base] = { Name, N, Owners = { nick, ... }, Props = { ent, ... } }

--- Player-owned props that sit where this base pastes and drives out. Pure in its inputs, so it is testable.
function G.Scan(base, found)
	local props, owners, seen = {}, {}, {}
	for _, e in ipairs(found) do
		if IsValid(e) and not PB.IsWarEntity(e) and e.CPPIGetOwner then
			local o = e:CPPIGetOwner()
			if IsValid(o) and o:IsPlayer() then
				props[#props + 1] = e
				local nick = o:Nick()
				if not seen[nick] then seen[nick] = true owners[#owners + 1] = nick end
			end
		end
	end
	if #props == 0 then return nil end
	return { Name = base:GetFactionName(), N = #props, Owners = owners, Props = props }
end

--- One problem row per boxed-in base (NC.Diagnose rows; the fix "grief_clear" removes the listed props).
function G.Problems()
	local out = {}
	for base, r in pairs(G.ByBase) do
		if IsValid(base) then
			local names = {}
			for i = 1, math.min(#r.Owners, MAX_NAMES) do names[i] = r.Owners[i] end
			local who = table.concat(names, ", ") .. (#r.Owners > MAX_NAMES and (" and " .. (#r.Owners - MAX_NAMES) .. " more") or "")
			out[#out + 1] = { Id = "grief_" .. base:EntIndex(), Sev = 2,
				Text = string.format("%d player prop%s inside %s's spawn area (%s). New vehicles may not fit or may not be able to drive out.",
					r.N, r.N == 1 and "" or "s", r.Name, who),
				Fix = "grief_clear", FixLabel = "Remove them", Admin = true }
		end
	end
	return out
end

--- Removes the props last reported for every base (admin fix). Returns how many were removed.
function G.Clear()
	local n = 0
	for base, r in pairs(G.ByBase) do
		for _, e in ipairs(r.Props) do
			if IsValid(e) and not PB.IsWarEntity(e) then e:Remove() n = n + 1 end
		end
		G.ByBase[base] = nil
	end
	return n
end

if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("grief_scan", SCAN_DT, function()
		local live = {}
		for _, base in ipairs(PB.ActiveBases()) do
			live[base] = true
			G.ByBase[base] = G.Scan(base, ents.FindInSphere(base:GetPos(), SPAWN_R))
		end
		for base in pairs(G.ByBase) do if not live[base] then G.ByBase[base] = nil end end
	end)
end
