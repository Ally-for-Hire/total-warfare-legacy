-- Feeds the equipment ledger (sv_ledger.lua) from the vehicle provider and from infantry squads: a vehicle that reaches
-- ready is fielded, a vehicle death is a loss (and a kill for the vehicle that killed it); a squad spawned is a soldier
-- kind fielded. Keys are "acf:<library id>" and "soldier:<kind>" so every roster entry has one record.
TW = TW or {}

local function VehicleKey(unit)
	local entry = unit and unit.Entry
	return entry and entry.ID and ("acf:" .. tostring(entry.ID)) or nil
end

hook.Add("TW_UnitReady", "TW_LedgerVehicles", function(unit)
	local key = VehicleKey(unit)
	if key and TW.Ledger then TW.Ledger.Fielded(key) end
end)

hook.Add("TW_UnitDied", "TW_LedgerVehicles", function(unit, killer)
	local key = VehicleKey(unit)
	if key and TW.Ledger then TW.Ledger.Died(key, unit.Price or 100, VehicleKey(killer)) end
end)

hook.Add("TW_SquadSpawned", "TW_LedgerSquads", function(squad)
	if squad and squad.Kind and TW.Ledger then TW.Ledger.Fielded("soldier:" .. squad.Kind) end
end)
