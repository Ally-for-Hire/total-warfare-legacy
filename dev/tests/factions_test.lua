-- Faction data (sh_factions.lua) and the soldier provider (sv_soldier_provider.lua): factions are tables that name provider
-- entries; malformed ones are refused; a roster shows only what installed providers can field; a base takes its faction's look.
return function(check, root)
	local saved = { P = TW.Providers, F = TW.FactionData, Inf = TW.Infantry, Kinds = TW.InfantryKinds }
	dofile(root .. "lua/tw/sv_providers.lua")
	dofile(root .. "lua/tw/sh_factions.lua")
	local f = TW.FactionData
	check(f.Get("combine") and f.Get("combine").Look == "combine" and f.ByName("Resistance").Id == "resistance", "factions: the shipped sides are found by id and by display name")
	check(#f.List >= 3, "factions: Combine, Resistance and Civil Protection ship")

	check(f.Register({ Name = "x" }) == nil and f.Register({ Id = "x" }) == nil, "factions: an Id and a Name are required")
	local bad, why = f.Register({ Id = "bad", Name = "Bad", Roster = { { Provider = "soldier" } } })
	check(bad == nil and why:find("Provider and Entry", 1, true) ~= nil, "factions: a roster row needs a provider and an entry (" .. tostring(why) .. ")")
	check(f.Register({ Id = "bad", Name = "Bad", Roster = { { Provider = "soldier", Entry = "combine", Role = "wizard" } } }) == nil, "factions: an unknown role is refused")
	check(f.Get("bad") == nil, "factions: a refused faction is not registered")

	local n = #f.List
	f.Register({ Id = "combine", Name = "Combine Overwatch", Look = "combine", Roster = {} })
	check(#f.List == n and #f.Get("combine").Roster == 0, "factions: registering an id again replaces it (a Lua refresh) instead of adding a second")

	-- availability follows the installed providers
	TW.Infantry = { Kinds = { combine = {}, rebels = {} } }
	TW.InfantryKinds = { { Id = "combine", Label = "Combine soldiers" }, { Id = "rebels", Label = "Rebels" } }
	dofile(root .. "lua/tw/sv_soldier_provider.lua")
	local soldier = TW.Providers.Get("soldier")
	check(soldier and soldier.Has("combine") and not soldier.Has("police") and #soldier.Catalog() == 2, "provider: the soldier provider lists the infantry kinds it has")
	f.Register({ Id = "mixed", Name = "Mixed", Roster = { { Provider = "soldier", Entry = "rebels" }, { Provider = "soldier", Entry = "police" }, { Provider = "nonexistent", Entry = "z" } } })
	local rows = f.Available(f.Get("mixed"))
	check(#rows == 1 and rows[1].Entry == "rebels", "factions: only roster rows an installed provider can field are available")

	TW.Providers, TW.FactionData, TW.Infantry, TW.InfantryKinds = saved.P, saved.F, saved.Inf, saved.Kinds
end
