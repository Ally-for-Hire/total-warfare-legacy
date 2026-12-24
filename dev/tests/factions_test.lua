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
	check(f.Register({ Id = "b1", Name = "B1", Build = "blufor" }).Build == "blufor" and f.Register({ Id = "b2", Name = "B2", Build = 5 }).Build == nil
		and f.Register({ Id = "b3", Name = "B3", Build = string.rep("x", 17) }).Build == nil, "factions: a build style is a short name or nothing")
	local bad, why = f.Register({ Id = "bad", Name = "Bad", Roster = { { Provider = "soldier" } } })
	check(bad == nil and why:find("Provider and Entry", 1, true) ~= nil, "factions: a roster row needs a provider and an entry (" .. tostring(why) .. ")")
	check(f.Register({ Id = "bad", Name = "Bad", Roster = { { Provider = "soldier", Entry = "combine", Role = "wizard" } } }) == nil, "factions: an unknown role is refused")
	check(f.Get("bad") == nil, "factions: a refused faction is not registered")

	local n = #f.List
	f.Register({ Id = "combine", Name = "Combine Overwatch", Look = "combine", Color = { r = 60, g = 140, b = 255, a = 255 }, Roster = {} })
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

	-- a new base becomes the first shipped faction no base uses
	local used = { { GetFactionName = function() return "Combine Overwatch" end } }
	check(f.Unused(used).Id == "resistance" and f.Unused({}).Id == "combine", "factions: a new base takes the first shipped faction not already fielded")

	-- faction files: saved and loaded, clamped, refused when malformed or oversized
	local disk, savedFile, savedUtil, savedColor = {}, file, util, Color
	Color = Color or function(r, g, b) return { r = r, g = g, b = b, a = 255 } end
	file = { CreateDir = function() end, Write = function(path, data) disk[path] = data end, Read = function(path) return disk[path] end,
		Find = function() local out = {} for path in pairs(disk) do out[#out + 1] = path:match("[^/]+$") end table.sort(out) return out end }
	util = { TableToJSON = function(t) return "J" .. tostring(t.Id) end, JSONToTable = function(text) return text == "J" and nil or TW._decode end }
	dofile(root .. "lua/tw/sv_faction_files.lua")
	check(f.Path("My Fac!") == "tw_bases/factions/myfac.json" and f.Path("!!!") == nil, "faction files: the id is reduced to safe characters")
	check(f.Save("combine") == true and disk["tw_bases/factions/combine.json"] ~= nil and f.Save("nope") == false, "faction files: a registered faction is saved, an unknown one is not")
	TW._decode = { Id = "Zed Corp!", Name = "Zed", Look = "rebels", Color = { r = 999, g = -5, b = 20 }, Roster = { { Provider = "soldier", Entry = "rebels", Role = "heavy" } } }
	local zed = f.LoadText("x")
	check(zed and zed.Id == "zedcorp" and zed.Color.r == 255 and zed.Color.g == 0 and f.Get("zedcorp") == zed, "faction files: a file loads, its id sanitised and colour clamped")
	-- Assign from the menu: toggling a row adds it, toggling again removes it, a full roster refuses.
	local added, result = f.ToggleRow(zed, "soldier", "combine", "heavy")
	check(added and result == "added" and #added.Roster == 2 and added.Roster[2].Entry == "combine", "faction toggle: a new row is added")
	local removed, again = f.ToggleRow(added, "soldier", "combine", "heavy")
	check(removed and again == "removed" and #removed.Roster == 1 and removed.Roster[1].Entry == "rebels", "faction toggle: the same row again is removed")
	local full = { Id = "zedcorp", Name = "Zed", Roster = {} }
	for i = 1, f.MAX_ROSTER do full.Roster[i] = { Provider = "soldier", Entry = "rebels" } end
	local none, whyFull = f.ToggleRow(full, "soldier", "combine", "heavy")
	check(none == nil and whyFull == "its roster is full", "faction toggle: a full roster refuses a new row")
	-- The console builder: row lookup, and one field at a time with its value checked.
	check(f.HasRow(zed, "soldier", "rebels") and not f.HasRow(zed, "soldier", "combine"), "faction builder: a row is found by provider and entry")
	local renamed = f.SetField(zed, "name", { "Zed_Corp" })
	check(renamed and renamed.Name == "Zed Corp" and #renamed.Roster == 1, "faction builder: a name takes underscores for spaces and keeps the roster")
	local tinted = f.SetField(renamed, "color", { "10", "300", "x" })
	check(tinted and tinted.Color.r == 10 and tinted.Color.g == 255 and tinted.Color.b == 0, "faction builder: a colour is clamped to bytes")
	local swarm = f.SetField(tinted, "doctrine", { "swarm" })
	check(swarm and swarm.Doctrine == "swarm" and f.SetField(swarm, "doctrine", { "banana" }) == nil, "faction builder: a known doctrine is set, an unknown one refused")
	local savedKinds = TW.InfantryKinds
	TW.InfantryKinds = { { Id = "combine" }, { Id = "rebels" } }
	check(f.SetField(swarm, "look", { "combine" }) and f.SetField(swarm, "look", { "pirates" }) == nil, "faction builder: a known infantry look is set, an unknown one refused")
	TW.InfantryKinds = savedKinds
	check(f.SetField(swarm, "hp", { "5" }) == nil and f.SetField(swarm, "name", {}) == nil, "faction builder: an unknown field or a missing value is refused")
	-- Make and AddRow (the menu's faction_make and faction_row): a new id only, a known provider, no duplicate row.
	local savedProviders = TW.Providers
	TW.Providers = { ByName = { soldier = {}, spawnmenu = {} }, Get = function(name) return TW.Providers.ByName[name] end }
	local made = f.Make("Pirates!", "Pirates", "rebels", "guerrilla", nil)
	check(made and made.Id == "pirates" and made.Doctrine == "guerrilla" and #made.Roster == 1 and disk["tw_bases/factions/pirates.json"],
		"faction builder: a new faction is made from a look with one line row, and saved")
	check(f.Make("pirates", "Again", "rebels") == nil and f.Make("", "x", "rebels") == nil and f.Make("navy", "Navy", "rebels", "banana") == nil,
		"faction builder: a taken id, an empty id or an unknown doctrine is refused")
	local withNpc = f.AddRow(made, "spawnmenu", "npc_vortigaunt", "support")
	check(withNpc and #withNpc.Roster == 2 and f.AddRow(withNpc, "spawnmenu", "npc_vortigaunt") == nil and f.AddRow(withNpc, "nosuch", "x") == nil,
		"faction builder: a spawn-menu unit is added once; a duplicate or an unknown provider is refused")
	TW.Providers = savedProviders
	TW._decode = { Id = "big", Name = "Big", Roster = {} }
	for i = 1, 65 do TW._decode.Roster[i] = { Provider = "soldier", Entry = "rebels" } end
	local big, why = f.LoadText("x")
	check(big == nil and why:find("too long", 1, true) ~= nil and f.LoadText(string.rep("x", 70000)) == nil, "faction files: an oversized roster or file is refused")
	TW._decode = { Id = "bad", Roster = {} }
	check(f.LoadText("x") == nil, "faction files: a file with no name is refused")
	TW._decode = nil
	file, util, Color = savedFile, savedUtil, savedColor

	-- identity: plain HL2 names (old ones still match), a second base numbered, own uniforms untinted, a force label
	TW.FactionData = nil
	dofile(root .. "lua/tw/sh_factions.lua")
	local fd = TW.FactionData
	local function Base(name) return { GetFactionName = function() return name end, GetColorObj = function() return "tint" end } end
	check(fd.Get("combine").Name == "Combine" and fd.Get("resistance").Name == "Rebels" and fd.ByName("Combine Overwatch") == fd.Get("combine")
		and fd.ByName("Resistance 2") == fd.Get("resistance") and fd.ByName("Combine 3") == fd.Get("combine")
		and fd.ByName("Combine 2 Splinter") == fd.Get("combine") and fd.ByName("The Splinter") == fd.Get("resistance"),
		"identity: the HL2 sides are Combine and Rebels; bases saved under the old names, or numbered, keep their faction")
	local first, firstName = fd.Next({})
	local all = { Base("Combine"), Base("Rebels"), Base("Civil Protection") }
	local again, againName = fd.Next(all)
	check(first == fd.Get("combine") and firstName == "Combine" and again and againName == again.Name .. " 2",
		"identity: a new base takes an unused faction, then a numbered second base of one, never an invented colour name")
	local picked, pickedName = fd.Pick(all, "combine")
	local fresh, freshName = fd.Pick({}, "resistance")
	check(picked == fd.Get("combine") and pickedName == "Combine 2" and fresh == fd.Get("resistance") and freshName == "Rebels"
		and fd.Pick(all, "no_such_faction") == nil and fd.Pick(all, 7) == nil,
		"identity: a base placed for a chosen faction takes it, numbered when that name is taken; an unknown faction is refused")
	check(fd.Tint(Base("Combine")) == nil and fd.Tint(Base("My Team")) == "tint", "identity: a faction in its own uniforms is not tinted")
	local d = TW.Doctrine
	check(d.ForceOf({}) == "Light Infantry" and d.ForceOf({ IFV = 2, Transport = 1, MBT = 1, Logistics = 3 }) == "Mechanized Infantry"
		and d.ForceOf({ Air = 2, MBT = 2 }) == "Airborne" and d.ForceOf({ MBT = 3, IFV = 1 }) == "Armoured"
		and d.ForceOf({ SPG = 2, MBT = 1, IFV = 1 }) == "Artillery Group" and d.ForceOf({ MBT = 1, IFV = 1, AA = 1 }) == "Combined Arms",
		"identity: a side's force is read from its vehicle set (logistics not counted)")

	TW.Providers, TW.FactionData, TW.Infantry, TW.InfantryKinds = saved.P, saved.F, saved.Inf, saved.Kinds
end
