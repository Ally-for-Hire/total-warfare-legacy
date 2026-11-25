-- Dev only: why bases are not buying vehicles. Per library entry: which roster filter drops it. -> pb_live/buy.json
local vehicles, Units, out = PB.Vehicles, PB.Units, { Humans = #player.GetHumans(), NavReady = PB.Nav.Ready, Entries = {}, Bases = {} }
for id, entry in pairs(vehicles.Library or {}) do
	local record = PB.Brain and PB.Brain.Store and PB.Brain.Store["veh:" .. tostring(entry.ID or entry.Name)]
	out.Entries[#out.Entries + 1] = { Name = entry.Name, Enabled = entry.Enabled, Error = entry.Error and tostring(entry.Error) or nil, Paper = entry.Paper,
		Immobile = vehicles.Immobile(entry), Struck = Units.Struck and Units.Struck(entry) or nil, Air = entry.Mobility == "Aircraft",
		Drive = vehicles.Drive and vehicles.Drive:Estimate("drive", entry.ID, 0.5), Reach = record and record.reach and util.TableToJSON(record.reach) }
end
for _, base in ipairs(PB.ActiveBases()) do
	local state = base.PBState or {}
	out.Bases[#out.Bases + 1] = { Name = base:GetFactionName(), Pending = state.Pending, Backoff = (state.BackoffUntil or 0) - CurTime(), Restricted = next(state.Roster or {}) ~= nil,
		AtCap = PB.Quota.AtCap(base, #Units.ForBase(base) + (state.Pending or 0)), Want = base.PBGeneral and base.PBGeneral.Want, Free = state.FreeSlots }
end
file.Write("pb_live/buy.json", util.TableToJSON(out, true))
print("[PB smoke] wrote pb_live/buy.json")
