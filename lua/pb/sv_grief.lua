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
function G.Scan(Base, Found)
	local Props, Owners, Seen = {}, {}, {}
	for _, E in ipairs(Found) do
		if IsValid(E) and not PB.IsWarEntity(E) and E.CPPIGetOwner then
			local O = E:CPPIGetOwner()
			if IsValid(O) and O:IsPlayer() then
				Props[#Props + 1] = E
				local Nick = O:Nick()
				if not Seen[Nick] then Seen[Nick] = true Owners[#Owners + 1] = Nick end
			end
		end
	end
	if #Props == 0 then return nil end
	return { Name = Base:GetFactionName(), N = #Props, Owners = Owners, Props = Props }
end

--- One problem row per boxed-in base (NC.Diagnose rows; the fix "grief_clear" removes the listed props).
function G.Problems()
	local Out = {}
	for Base, R in pairs(G.ByBase) do
		if IsValid(Base) then
			local Names = {}
			for I = 1, math.min(#R.Owners, MAX_NAMES) do Names[I] = R.Owners[I] end
			local Who = table.concat(Names, ", ") .. (#R.Owners > MAX_NAMES and (" and " .. (#R.Owners - MAX_NAMES) .. " more") or "")
			Out[#Out + 1] = { Id = "grief_" .. Base:EntIndex(), Sev = 2,
				Text = string.format("%d player prop%s inside %s's spawn area (%s). New vehicles may not fit or may not be able to drive out.",
					R.N, R.N == 1 and "" or "s", R.Name, Who),
				Fix = "grief_clear", FixLabel = "Remove them", Admin = true }
		end
	end
	return Out
end

--- Removes the props last reported for every base (admin fix). Returns how many were removed.
function G.Clear()
	local N = 0
	for Base, R in pairs(G.ByBase) do
		for _, E in ipairs(R.Props) do
			if IsValid(E) and not PB.IsWarEntity(E) then E:Remove() N = N + 1 end
		end
		G.ByBase[Base] = nil
	end
	return N
end

if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("grief_scan", SCAN_DT, function()
		local Live = {}
		for _, Base in ipairs(PB.ActiveBases()) do
			Live[Base] = true
			G.ByBase[Base] = G.Scan(Base, ents.FindInSphere(Base:GetPos(), SPAWN_R))
		end
		for Base in pairs(G.ByBase) do if not Live[Base] then G.ByBase[Base] = nil end end
	end)
end
