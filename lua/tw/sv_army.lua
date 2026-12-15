-- The infantry army (dev/docs/GENERAL.md "Infantry army"): a side with no vehicle, and none to be had, gives its general
-- its rifle squads. He stages them, sends one ahead to look, masses and strikes or refuses as he does with vehicles; his
-- order reaches a squad as one more rung of its duties (Inf.AssignSpare): below holding a post or a building and the
-- side's defensive alarms, above the frontier and the pact's attack. Raiders (the doctrine's Raiders share) are not his.
TW = TW or {}
local A = TW.Army or {}
TW.Army = A
local floor, max, huge = math.floor, math.max, math.huge

if CreateConVar then CreateConVar("tw_infantry_command", "1", FCVAR_NONE, "In a war without vehicles each side's general commands its squads: scout, mass, strike or refuse (0: every squad on its own).") end

A.LOOK_S = 45 -- how long a look at a place stays good
A.UNIT = 100 -- what the general's thresholds (Gen.Cfg) take one fighting unit to cost: a full squad is one
-- Orders that take a squad somewhere now: it drops no work on the way (sv_infantry.lua Inf.Dig).
A.MARCHING = { assault = true, scout = true, pressure = true, evade = true, defend = true }

function A.Enabled() local cv = GetConVar and GetConVar("tw_infantry_command") return not cv or cv:GetBool() end

--- Whether the general of a side with Vehicles in the field commands its squads: it has none and none may be had (the
--- vehicle cap is 0, no mod builds vehicles, or the map is too small to drive on; sv_quota.lua).
function A.Commands(vehicles) return A.Enabled() and vehicles == 0 and TW.Quota.NoVehicles() end

--- The general's money per point of supply.
function A.Scale() return A.UNIT / max(TW.Infantry.Price(), 1) end

--- True for rifle squad number N of a side when the raiders' Share of squads includes it, spread evenly.
function A.IsRaider(n, share) return floor(n * share) > floor((n - 1) * share) end

--- True when Squad may be marched: it has men, and no other job that outranks its general.
function A.Free(squad, now)
	if squad.Role == "at" or squad.Guerrilla ~= "main" or #squad.Members == 0 or not squad.Pos then return false end
	if squad.Escort or squad.EscortPly or squad.Captive or squad.Work or squad.Tech or squad.Bailed or squad.Garrison then return false end
	if squad.Order and squad.Order.Place then return false end -- it holds a building (sv_garrison_send.lua)
	return (squad.StageUntil or 0) <= now and (squad.BrokenUntil or 0) <= now and not (squad.Errand and now < squad.Errand)
end

--- Before each think: every rifle squad is the general's ("main") or a raider, and one no longer free forgets its order.
function A.Prepare(base, now)
	local state, profile = base.TWState, TW.Doctrine and TW.Doctrine.Of(base)
	local share = profile and profile.Raiders or 0.25
	for _, squad in ipairs(TW.Infantry.ForBase(base)) do
		if squad.Role ~= "at" and not squad.ArmyN then
			state.ArmyN = (state.ArmyN or 0) + 1
			squad.ArmyN = state.ArmyN
		end
		if squad.ArmyN then squad.Guerrilla = A.IsRaider(squad.ArmyN, share) and "raid" or "main" end
		if squad.Directive and not A.Free(squad, now) then squad.Directive = nil end
	end
end

--- The general's view of a free squad: priced by the men standing, as he prices the enemy's (sv_intel.lua).
function A.Unit(squad, scale)
	return { Id = "s" .. squad.Id, Cost = scale * TW.Infantry.Price() * #squad.Members / max(TW.CV.SquadSize:GetInt(), 1),
		Class = "INF", Pos = squad.Pos, Ref = squad }
end

--- True when an eye of the side stood close enough to Pos to judge it (the same reach that clears a stale contact).
function A.Sees(pos, eyes, sight)
	local reach = (sight * 0.6) ^ 2
	for _, eye in ipairs(eyes) do
		if (eye.x - pos.x) ^ 2 + (eye.y - pos.y) ^ 2 < reach then return true end
	end
	return false
end

--- Completes the general's world for an army of squads: its money, the ground it has not looked at, and who never
--- falls back (a swarm). Eyes: where the side's own stand now.
function A.Brief(base, w, eyes, now, scale)
	local state = base.TWState
	state.Looked = state.Looked or {}
	for _, zone in ipairs(w.Zones) do
		if A.Sees(zone.Pos, eyes, TW.Intel.Cfg.Sight) then state.Looked[zone.Id] = now end
		zone.Unlooked = zone.Owner ~= 1 and now - (state.Looked[zone.Id] or -huge) > A.LOOK_S or nil
	end
	local squads, rifles, swarm = TW.Infantry.ForBase(base), 0, true
	for _, squad in ipairs(squads) do
		if squad.Role ~= "at" then rifles = rifles + 1 end
		swarm = swarm and squad.Swarm == true
	end
	w.ScoutClass, w.Relentless = "INF", swarm and #squads > 0 or nil
	w.AtCap = rifles >= TW.Infantry.RifleCap(base) -- waiting adds nothing once no more squads can be raised
	w.Income = w.Income * scale
	if w.Supply then w.Supply = w.Supply * scale end
end

--- The general's order for a squad of his (the commander translates, as for a vehicle).
function A.Give(squad, order)
	squad.Directive = { Type = order.Type, Zone = order.Zone and order.Zone.Ent or nil, Pos = Vector(order.X, order.Y, order.Z), Task = order.Task }
end

local function Commanded(squad)
	local base = squad.Base
	return squad.Directive ~= nil and base ~= nil and base.TWState ~= nil and base.TWState.Army == true
end

--- True while Squad is on its way somewhere for its general.
function A.Busy(squad) return Commanded(squad) and A.MARCHING[squad.Directive.Task] == true end

--- Puts the general's order on the squad (once; an unchanged order costs no new path). False: it has none.
function A.Follow(squad)
	if not Commanded(squad) then return false end
	local d, order = squad.Directive, squad.Order
	if not (order and order.Directive == d) then
		TW.Infantry.SetOrder(squad, { Type = d.Type, Zone = d.Zone, Pos = Vector(d.Pos.x, d.Pos.y, d.Pos.z), Task = d.Task, Directive = d })
	end
	return true
end

--- One side's plan in words, from its general.
function A.Describe(name, general, squads)
	local main = general.Main
	local tasks = {}
	for _, squad in ipairs(squads) do
		local task = squad.Directive and squad.Directive.Task or squad.Guerrilla == "raid" and "raiding" or squad.Order and squad.Order.Type or "waiting"
		tasks[task] = (tasks[task] or 0) + 1
	end
	local parts = {}
	for task, count in pairs(tasks) do parts[#parts + 1] = count .. " " .. task end
	table.sort(parts)
	local doing = not (main and main.Target) and "looking for an objective"
		or string.format("%s %s (gathered %.0f, needs %.0f, enemy there %.0f%s)", main.State == "go" and "ASSAULTING" or "staging for", tostring(main.Name or main.Target),
			main.Got or 0, main.Need or 0, main.Foe or 0, main.Blind and ", not yet scouted" or "")
	return string.format("%s: %s | squads: %s", name, doing, table.concat(parts, ", "))
end

if concommand then
	concommand.Add("tw_army", function(ply)
		if IsValid(ply) and not TW.Allowed(ply, "edit") then return end
		local say = function(text) if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, text .. "\n") else print(text) end end
		for _, base in ipairs(TW.ActiveBases()) do
			local state = base.TWState
			if state and state.Army and state.General then say(A.Describe(base:GetFactionName(), state.General, TW.Infantry.ForBase(base)))
			else say(base:GetFactionName() .. ": no infantry army (it has vehicles, or tw_infantry_command is 0)") end
		end
	end, nil, "Print each side's infantry plan: its objective, whether it is staging or assaulting, and what its squads do.")
end

return A
