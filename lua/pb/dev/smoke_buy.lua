-- Dev only: why bases are not buying vehicles. Per library entry: which roster filter drops it. -> pb_live/buy.json
local V, Units, out = PB.Vehicles, PB.Units, { Humans = #player.GetHumans(), NavReady = PB.Nav.Ready, Entries = {}, Bases = {} }
for id, e in pairs(V.Library or {}) do
	local rec = PB.Brain and PB.Brain.Store and PB.Brain.Store["veh:" .. tostring(e.ID or e.Name)]
	out.Entries[#out.Entries + 1] = { Name = e.Name, Enabled = e.Enabled, Error = e.Error and tostring(e.Error) or nil, Paper = e.Paper,
		Immobile = V.Immobile(e), Struck = Units.Struck and Units.Struck(e) or nil, Air = e.Mobility == "Aircraft",
		Drive = V.Drive and V.Drive:Estimate("drive", e.ID, 0.5), Reach = rec and rec.reach and util.TableToJSON(rec.reach) }
end
for _, b in ipairs(PB.ActiveBases()) do
	local s = b.PBState or {}
	out.Bases[#out.Bases + 1] = { Name = b:GetFactionName(), Pending = s.Pending, Backoff = (s.BackoffUntil or 0) - CurTime(), Restricted = next(s.Roster or {}) ~= nil,
		AtCap = PB.Quota.AtCap(b, #Units.ForBase(b) + (s.Pending or 0)), Want = b.PBGeneral and b.PBGeneral.Want, Free = s.FreeSlots }
end
file.Write("pb_live/buy.json", util.TableToJSON(out, true))
print("[PB smoke] wrote pb_live/buy.json")
