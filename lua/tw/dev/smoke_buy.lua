-- Dev only: why bases are not buying vehicles. Per library entry: which roster filter drops it. -> tw_live/buy.json
local vehicles, Units, out = TW.Vehicles, TW.Units, { Humans = #player.GetHumans(), NavReady = TW.Nav.Ready, Entries = {}, Bases = {} }
for id, entry in pairs(vehicles.Library or {}) do
	local record = TW.Brain and TW.Brain.Store and TW.Brain.Store["veh:" .. tostring(entry.ID or entry.Name)]
	out.Entries[#out.Entries + 1] = { Name = entry.Name, Enabled = entry.Enabled, Error = entry.Error and tostring(entry.Error) or nil, Paper = entry.Paper,
		Immobile = vehicles.Immobile(entry), Struck = Units.Struck and Units.Struck(entry) or nil, Air = entry.Mobility == "Aircraft",
		Drive = vehicles.Drive and vehicles.Drive:Estimate("drive", entry.ID, 0.5), Reach = record and record.reach and util.TableToJSON(record.reach) }
end
for _, base in ipairs(TW.ActiveBases()) do
	local state = base.TWState or {}
	out.Bases[#out.Bases + 1] = { Name = base:GetFactionName(), Pending = state.Pending, Backoff = (state.BackoffUntil or 0) - CurTime(), Restricted = next(state.Roster or {}) ~= nil,
		AtCap = TW.Quota.AtCap(base, #Units.ForBase(base) + (state.Pending or 0)), Want = base.TWGeneral and base.TWGeneral.Want, Free = state.FreeSlots }
end
file.Write("tw_live/buy.json", util.TableToJSON(out, true))
print("[TW smoke] wrote tw_live/buy.json")
