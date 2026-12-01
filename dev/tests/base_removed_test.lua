-- A removed base takes its state with it through one event (review P1-6, owner STATE 154): tw_base OnRemove fires
-- TW_BaseRemoved and each module clears what it keys by base (weak keys alone kept dead bases' tables alive:
-- tw_debug_mem 2 MB, 953 dead-entity keys after wars). The commander no longer reaches into everyone's tables.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	dofile(root .. "lua/tw/sv_infantry.lua")
	dofile(root .. "lua/tw/sv_infantry_brain.lua")
	local savedRead = file.Read
	file.Read = file.Read or function() return nil end -- no saved roster cache in the harness
	local vok, verr = pcall(dofile, root .. "lua/tw/sv_vehicles.lua")
	file.Read = savedRead
	check(vok, "base removed: sv_vehicles loads in the harness (" .. tostring(verr) .. ")")
	if vok then -- strikes are per session (TW.Units.Struck): a saved library forgets them on load
		util = util or {}
		local lib, read, json = TW.Vehicles.Library, file.Read, util.JSONToTable
		util.JSONToTable = function() return { x = { ID = "x", File = "advdupe2/x.txt", Root = "DATA", Enabled = true, NeverMoved = 2, Wedged = 2 } } end
		file.Read = function() return '{"x":{"ID":"x","Enabled":true,"NeverMoved":2,"Wedged":2}}' end
		TW.Vehicles.Load()
		local e = TW.Vehicles.Library.x
		file.Read, TW.Vehicles.Library, util.JSONToTable = read, lib, json
		check(e and e.NeverMoved == nil and e.Wedged == nil, "vehicle library: never-moved and wedged strikes do not outlive the session")
	end
	local src = io.open(root .. "lua/entities/tw_base/init.lua"):read("*a")
	check(src:find('hook.Run("TW_BaseRemoved", self)', 1, true) ~= nil, "base removed: tw_base OnRemove fires TW_BaseRemoved")
	check(not src:find("OnBaseRemoved", 1, true), "base removed: OnRemove no longer calls each module by hand")
	local a, b = { Valid = true }, { Valid = true }
	local inf, intel, units, v = TW.Infantry, TW.Intel, TW.Units, TW.Vehicles
	inf.Pinners[a], inf.Pinners[b] = { x = 1 }, { y = 1 }
	intel.ByBase[a], intel.ByBase[b] = {}, {}
	units.LastRelease[a], units.LastRelease[b] = 5, 6
	if vok then
		v.LastByBase[a], v.LastByBase[b] = 1, 2
		v.Queue[#v.Queue + 1] = { Base = a }
		v.Queue[#v.Queue + 1] = { Base = b }
	end
	hook.Run("TW_BaseRemoved", a)
	check(inf.Pinners[a] == nil and intel.ByBase[a] == nil and units.LastRelease[a] == nil, "base removed: its pinners, intel and release time are dropped")
	check(inf.Pinners[b] ~= nil and intel.ByBase[b] ~= nil and units.LastRelease[b] == 6, "base removed: other bases keep theirs")
	if vok then
		local left = 0
		for _, r in ipairs(v.Queue) do if r.Base == a then left = left + 1 end end
		check(v.LastByBase[a] == nil and v.LastByBase[b] == 2 and left == 0 and #v.Queue >= 1, "base removed: its spawn time and queued pastes go too")
		for i = #v.Queue, 1, -1 do if v.Queue[i].Base == b then table.remove(v.Queue, i) end end
	end
	inf.Pinners[b], intel.ByBase[b], units.LastRelease[b] = nil, nil, nil
	if vok then v.LastByBase[b] = nil end
end
