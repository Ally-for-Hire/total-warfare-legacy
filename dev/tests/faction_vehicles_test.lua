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
	-- the ACF clans (sv_acf_clans.lua): OPFOR and BLUFOR armed from opposite bundled packs, doctrine read from the arsenal
	local d = TW.Doctrine
	check(d.FromTypes({ IFV = 4, LT = 2, Transport = 2, AA = 1, SPG = 1 }) == "blitz" and d.FromTypes({ MBT = 2, LT = 1, SPG = 1 }) == "standard"
		and d.FromTypes({ SPG = 2, MBT = 2 }) == "fortress" and d.FromTypes({}) == "standard",
		"clans: an arsenal of mostly light vehicles fights as a blitz, one heavy with guns as a fortress, else standard")
	check(d.Valid("arsenal") and d.Valid("blitz") and not d.Valid("nonsense"), "clans: arsenal is a doctrine a faction may name")
	TW.Vehicles.Library["acf/clan_a/heavy.txt"].Type, TW.Vehicles.Library["acf/clan_a/light.txt"].Type = "LT", "IFV"
	local reader = f.Register({ Id = "r", Name = "R", Doctrine = "arsenal", Roster = { { Provider = "acf", Entry = "clan_a" } } })
	check(d.NameOf(reader) == "blitz" and d.NameOf(pack) == "standard", "clans: an arsenal faction's doctrine is read from the vehicles it fields")
	TW.Vehicles.Library["acf/clan_a/new.txt"] = { Pack = "clan_a", Name = "New", Type = "MBT" }
	check(Count(p.Roster(reader)) == 3, "clans: a dupe added to a bound pack joins the faction's arsenal")
	dofile(root .. "lua/tw/sv_acf_clans.lua")
	local opfor, blufor = f.Get("opfor"), f.Get("blufor")
	local function Packs(faction) local n = 0 for _, row in ipairs(faction.Roster) do if row.Provider == "acf" then n = n + 1 end end return n end
	local red, blue = opfor.Works, blufor.Works
	check(opfor.Doctrine == "arsenal" and Packs(opfor) == 0 and Packs(blufor) == 0 and red and blue and red.Livery ~= blue.Livery and red.Schools[1] ~= blue.Schools[1],
		"clans: OPFOR and BLUFOR field their own generated vehicles in different styles, no bundled dupes")
	local stale = TW.ACFClans.Stale
	check(stale ~= nil and stale(opfor, { ["acf:norinco_ground/lt85"] = true, ["acf:norinco_ground/aa15#raider#26"] = true }) == true
		and stale(opfor, { ["acf:norinco_ground/lt85"] = true, ["tw_vehicles/mine.txt"] = true }) == false and stale(opfor, {}) == false
		and stale(f.Get("clan_x") or none, { ["acf:norinco_ground/lt85"] = true }) == false,
		"clans: a saved base still listing only the old pack is stale; a player's own pick is kept")
	check(f.Ready(opfor) and f.Ready(none), "clans: with the vehicle mod installed the clans can be fielded")
	local terrorist, counter = opfor.Troops.Models, blufor.Troops.Models
	check(#terrorist == 4 and #counter == 4 and terrorist[1]:find("^models/player/") and counter[1]:find("^models/player/") and terrorist[1] ~= counter[1],
		"clans: OPFOR and BLUFOR wear Counter-Strike player models, terrorists against counter-terrorists")
	local body = io.open(root .. "lua/entities/tw_soldier.lua"):read("*a")
	check(body:find("ACT_HL2MP_RUN_AR2", 1, true) and body:find("table.insert(list, math.max(#list, 1), act)", 1, true),
		"clans: a soldier in a player model plays the player animation set (before the generic fallback)")
	local commander = io.open(root .. "lua/tw/sv_commander.lua"):read("*a")
	check(commander:find("if next(allowed) == nil then", 1, true) and commander:find("allowed = FactionRoster(base) or allowed", 1, true),
		"faction vehicles: a base with no roster of its own buys its faction's vehicles (read live), never every vehicle")
	ACF = nil
	check(p.Roster(pack) == nil, "faction vehicles: without the mod its rows are skipped")
	check(not f.Ready(opfor) and not f.Ready(blufor) and f.Ready(none), "clans: without the vehicle mod no base takes OPFOR or BLUFOR")

	TW.Providers, TW.FactionData, TW.Vehicles, ACF, concommand = saved.P, saved.F, saved.V, saved.ACF, saved.concommand
end
