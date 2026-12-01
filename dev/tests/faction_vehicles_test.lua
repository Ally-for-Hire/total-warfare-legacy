-- A faction's vehicles (sv_providers.lua P.Roster, the acf provider's Roster op): a faction's acf rows name a pack, a dupe path
-- or a vehicle name, and resolve to the vehicle-library ids a base of that faction may buy.
return function(check, root)
	local saved = { P = TW.Providers, F = TW.FactionData, V = TW.Vehicles, ACF = ACF, concommand = concommand }
	concommand = { Add = function() end }
	ACF = {}
	TW.Providers = nil
	dofile(root .. "lua/tw/sv_providers.lua")
	TW.FactionData = nil
	dofile(root .. "lua/tw/sh_factions.lua")
	TW.Vehicles = { Library = {
		["acf/clan_a/heavy.txt"] = { Pack = "clan_a", PackName = "Clan A", Name = "Heavy" },
		["acf/clan_a/light.txt"] = { Pack = "clan_a", PackName = "Clan A", Name = "Light" },
		["acf/clan_b/tank.txt"] = { Pack = "clan_b", PackName = "Clan B", Name = "Tank" },
		["tw_vehicles/mine.txt"] = { Name = "My Own" },
	} }
	dofile(root .. "lua/tw/sv_acf_provider.lua")
	local p, f = TW.Providers, TW.FactionData

	local function Count(set) local n = 0 for _ in pairs(set or {}) do n = n + 1 end return n end
	local none = f.Register({ Id = "plain", Name = "Plain", Roster = { { Provider = "soldier", Entry = "combine" } } })
	check(p.Roster(none) == nil, "faction vehicles: a faction that names no vehicle keeps the whole library")
	local pack = f.Register({ Id = "a", Name = "A", Roster = { { Provider = "acf", Entry = "Clan A" } } })
	local ids = p.Roster(pack)
	check(Count(ids) == 2 and ids["acf/clan_a/heavy.txt"] and ids["acf/clan_a/light.txt"], "faction vehicles: a pack name gives every vehicle in the pack")
	local mixed = f.Register({ Id = "m", Name = "M", Roster = { { Provider = "acf", Entry = "clan_b" }, { Provider = "acf", Entry = "my own" }, { Provider = "acf", Entry = "acf/clan_a/light.txt" } } })
	ids = p.Roster(mixed)
	check(Count(ids) == 3 and ids["acf/clan_b/tank.txt"] and ids["tw_vehicles/mine.txt"] and ids["acf/clan_a/light.txt"], "faction vehicles: a pack folder, a vehicle name (any case) and a dupe path each match")
	local miss = f.Register({ Id = "x", Name = "X", Roster = { { Provider = "acf", Entry = "nothing here" } } })
	check(p.Roster(miss) == nil, "faction vehicles: rows that match nothing leave the base its whole library")
	ACF = nil
	check(p.Roster(pack) == nil, "faction vehicles: without the mod its rows are skipped")

	TW.Providers, TW.FactionData, TW.Vehicles, ACF, concommand = saved.P, saved.F, saved.V, saved.ACF, saved.concommand
end
