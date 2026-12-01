-- One anti-tank composition (owner STATE 155, review P1-7): how many of a squad carry launchers is one number,
-- Inf.ATCount. An anti-tank team arms its first tw_at_launchers; a rifle squad none, or with tw_squad_mixed_at one, then
-- one or two once the enemy's vehicle mix is known (Inf.CompSelect). Spawn arms the first N; first contact composes
-- once and arms riflemen up to N (an AT soldier out of missiles is never handed a fresh launcher).
return function(check, root)
	local savedCV = TW.CV
	local mixed, launchers = true, 2
	TW.CV = setmetatable({ MixedAT = { GetBool = function() return mixed end }, ATLaunchers = { GetInt = function() return launchers end },
		ATAmmo = { GetInt = function() return 3 end } }, { __index = savedCV })
	TW.Infantry = TW.Infantry or {}
	dofile(root .. "lua/tw/sv_infantry.lua")
	local inf = TW.Infantry
	inf.ATWeapons = function() return { "at_a" } end
	local function Npc() return { IsValid = function() return true end, Give = function() end, SelectWeapon = function() end } end

	check(inf.ATCount and inf.ATCount({ Role = "at" }) == 2, "at comp: an anti-tank team arms tw_at_launchers")
	mixed = false
	check(inf.ATCount({ Role = "rifle" }) == 0, "at comp: a rifle squad carries none without tw_squad_mixed_at")
	mixed = true
	check(inf.ATCount({ Role = "rifle" }) == 1, "at comp: a mixed squad spawns with one before the enemy is known")
	check(inf.ATCount({ Role = "rifle", Comp = "2at" }) == 2 and inf.ATCount({ Role = "rifle", Comp = "1at" }) == 1, "at comp: then one or two by its composition")
	check(inf.ATCount({ Role = "rifle", ATCount = 0, Comp = "2at" }) == 2, "at comp: the count follows the composition")

	local savedChoose = inf.CompSelect.Choose
	inf.CompSelect.Choose = function() return "2at" end
	local a, b, c = Npc(), Npc(), Npc()
	a.TW_AT = true
	local squad = { Role = "rifle", Members = { a, b, c } }
	inf.ComposeAT(squad, "light")
	local armed = (a.TW_AT and 1 or 0) + (b.TW_AT and 1 or 0) + (c.TW_AT and 1 or 0)
	check(squad.Comp == "2at" and armed == 2, "at comp: first contact arms riflemen up to the composed count (" .. armed .. ")")
	a.TW_AT, b.TW_AT = nil, nil -- both ran dry (Inf.DisarmAT)
	inf.ComposeAT(squad, "armor")
	check(not a.TW_AT and not b.TW_AT and not c.TW_AT, "at comp: composed once; a soldier out of missiles gets no fresh launcher")
	local team = { Role = "at", Members = { Npc() } }
	inf.ComposeAT(team, "light")
	check(team.Comp == nil and not team.Members[1].TW_AT, "at comp: an anti-tank team is not recomposed")
	inf.CompSelect.Choose = savedChoose
	TW.CV = savedCV
	-- Review P2-4: without the SWEP pack AT soldiers fire TW's guided missile, so the boot message must not say otherwise.
	local h = io.open(root .. "lua/tw/sv_infantry.lua", "rb") local src = h:read("*a") h:close()
	check(not src:find("cannot hurt armour", 1, true) and src:find("guided missile", 1, true), "at comp: the no-SWEP boot message tells the truth")
	-- The pack is optional (the README, the Alerts list and the Systems page say so): the console must not call it required.
	check(not src:find("REQUIRED", 1, true) and not src:find("required component", 1, true) and src:find("Optional: ACF SWEPs", 1, true) ~= nil,
		"at comp: the SWEP pack is called optional everywhere")
end
