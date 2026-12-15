-- HE for solid-shot guns (lua/tw/sv_rounds.lua, sv_chassis.lua, sv_unit_rounds.lua). Live: tanks and carriers carried
-- only solid shot, so they had nothing to kill infantry with.
return function(check, root)
	if not TW.Rounds then dofile(root .. "lua/tw/sv_rounds.lua") end
	dofile(root .. "lua/tw/sv_rounds.lua")
	local pick = TW.Rounds.Pick("ACF.Guns.Cannon", 100, "blast")
	check(pick ~= nil and pick.type == "ACF.Ammunition.HE", "he: a cannon has a blast round")
	check(TW.Rounds.Pick("ACF.Guns.Machinegun", 7.62, "blast") == nil, "he: a machine gun has none (ACF refuses it)")

	local main = { Type = "ACF.Ammunition.APDS", Data = { RoundLength = 80 } }
	local rounds = TW.Chassis and TW.Chassis.CrateRounds or function() return {}, {} end
	local list, counts = rounds({ weapon = "ACF.Guns.Cannon", caliber = 100, round = main.Type }, main, 30, 40)
	check(#list == 2 and list[1] == main and list[2].Type == "ACF.Ammunition.HE" and counts[1] + counts[2] == 40 and counts[2] == 12,
		"he: a solid-shot cannon carries HE in the same crate, after its main round")
	check(#rounds({ weapon = "ACF.Guns.Howitzer", caliber = 155, round = "ACF.Ammunition.HE" }, main, 30, 40) == 1, "he: a howitzer is already HE")
	check(#rounds({ weapon = "ACF.Guns.Autocannon", caliber = 25, round = main.Type }, main, 30, 300) == 2, "he: an autocannon carries HE as real ones do")
	check(#rounds({ weapon = "ACF.Guns.Machinegun", caliber = 7.62, round = main.Type }, main, 30, 300) == 1, "he: a machine gun needs none")

	local savedValid, savedStep = IsValid, nil
	IsValid = function(x) return type(x) == "table" and x.Valid == true end
	dofile(root .. "lua/tw/sv_unit_rounds.lua")
	local units = TW.Units
	local said = {}
	local gun = { Valid = true, State = "Loaded", BulletData = { AmmoType = "ACF.Ammunition.APDS" },
		TriggerInput = function(_, name, v) said[#said + 1] = name .. "=" .. v end }
	local crate = { Valid = true, RoundKinds = { { Count = 20, BulletData = { AmmoType = "ACF.Ammunition.APDS" } }, { Count = 9, BulletData = { AmmoType = "ACF.Ammunition.HE" } } },
		TriggerInput = function(_, name, v) said[#said + 1] = name .. "=" .. v end }
	local savedEach = TW.ACFEach
	TW.ACFEach = function(_, _, fn) fn(crate) end
	local me = setmetatable({ Gun1 = gun }, units.Meta)
	check(me:HasBlast(100) == true, "he: the crate's HE is found")
	me:ChooseRound({ Unit = {} }, 90)
	check(table.concat(said, " ") == "Round Select=1", "he: the first target settles the crate on solid shot, so a belt does not alternate (" .. table.concat(said, " ") .. ")")
	said = {}
	me:ChooseRound({ Npc = {} }, 100)
	check(table.concat(said, " ") == "Round Select=2 Reload=1", "he: a soldier gets HE loaded (" .. table.concat(said, " ") .. ")")
	said, gun.BulletData = {}, { AmmoType = "ACF.Ammunition.HE" }
	me:ChooseRound({ Npc = {} }, 101)
	check(#said == 0, "he: nothing to do while HE is in the breech")
	me:ChooseRound({ Unit = {} }, 102)
	check(table.concat(said, " ") == "Round Select=1 Reload=1", "he: a vehicle gets solid shot back at once (" .. table.concat(said, " ") .. ")")
	said, gun.BulletData = {}, { AmmoType = "ACF.Ammunition.APDS" }
	me:ChooseRound({ Npc = {} }, 103)
	check(#said == 0, "he: not swapped back and forth within a few seconds")
	crate.RoundKinds[2].Count, said = 0, {}
	me:ChooseRound({ Npc = {} }, 130)
	check(me:HasBlast(130) == false and #said == 0, "he: out of HE, the breech is left alone")
	TW.ACFEach, IsValid = savedEach, savedValid
end
