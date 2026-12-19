-- Capabilities: what a spawned unit of an unknown mod can be made to do, found by looking at the entity, never by knowing
-- the mod. Every unit is at least Spawned (it exists); each higher rung is used only when detected, and the war degrades
-- gracefully when it is missing (dev/docs/CONTRACTS.md): no move means the unit holds the ground it stands on, no
-- hostility control means it is left to its own relationships, no health access means it is priced by results alone.
--   Moves    the engine can send it to a point (a stock NPC: last position + a forced-go schedule; a nextbot that offers GoTo)
--   Hostile  its relationship to another entity can be set (stock NPC AddEntityRelationship)
--   Health   Health / GetMaxHealth work
-- A provider that fields a mod's own kind of unit can say more than the entity shows: a unit tagged with its provider's
-- name (TW_Provider, set by the provider's Spawn) is asked through the provider's optional operations
--   Caps(ent)         a table of rungs that replaces what looking found (a stationary unit that cannot move)
--   MoveTo(ent, pos)  the mod's own way to send the unit; true when an order was given (it replaces the stock ways)
TW = TW or {}
TW.Caps = TW.Caps or {}
local C = TW.Caps

local function ProviderOf(ent)
	local name = ent.TW_Provider
	return name and TW.Providers and TW.Providers.Get(name) or nil
end

--- The capabilities of a live entity: { Spawned, Moves, Hostile, Health }.
function C.Of(ent)
	local caps = { Spawned = IsValid(ent), Moves = false, Hostile = false, Health = false }
	if not caps.Spawned then return caps end
	local isNpc = ent.IsNPC and ent:IsNPC() or false
	caps.Moves = (isNpc and ent.SetLastPosition ~= nil and ent.SetSchedule ~= nil) or type(ent.GoTo) == "function"
	caps.Hostile = isNpc and ent.AddEntityRelationship ~= nil
	caps.Health = ent.Health ~= nil and ent.GetMaxHealth ~= nil
	local provider = ProviderOf(ent)
	if provider and provider.Caps then
		for rung, value in pairs(provider.Caps(ent) or {}) do caps[rung] = value end
	end
	return caps
end

--- Sends a unit to a point by the best means it has. Returns true when an order was given.
function C.MoveTo(ent, pos)
	if not IsValid(ent) then return false end
	local provider = ProviderOf(ent)
	if provider and provider.MoveTo then return provider.MoveTo(ent, pos) == true end
	if ent.IsNPC and ent:IsNPC() and ent.SetLastPosition and ent.SetSchedule then
		ent:SetLastPosition(pos)
		ent:SetSchedule(SCHED_FORCED_GO_RUN)
		return true
	end
	if type(ent.GoTo) == "function" then ent:GoTo(pos) return true end
	return false
end

--- Makes `from` hostile to `to` (and the reverse) where the unit allows it. Returns true when any relationship was set.
function C.SetHostile(from, to)
	if not (IsValid(from) and IsValid(to)) then return false end
	local done = false
	if from.AddEntityRelationship and from.IsNPC and from:IsNPC() then from:AddEntityRelationship(to, D_HT, 99) done = true end
	if to.AddEntityRelationship and to.IsNPC and to:IsNPC() then to:AddEntityRelationship(from, D_HT, 99) done = true end
	return done
end

--- The compatibility report line for a probed entry: "spawns yes, moves no, hostile yes, health yes".
function C.Report(caps)
	local function yn(v) return v and "yes" or "no" end
	return string.format("spawns %s, moves %s, hostile %s, health %s", yn(caps.Spawned), yn(caps.Moves), yn(caps.Hostile), yn(caps.Health))
end

--- The lowest rung that still fights: a unit that spawns can be fielded at least as a garrison.
function C.Rung(caps)
	if not caps.Spawned then return "none" end
	if caps.Moves and caps.Hostile then return "full" end
	if caps.Hostile then return "garrison" end
	return "present"
end
