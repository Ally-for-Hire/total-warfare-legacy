-- Player escort (sv_escort.lua): the nearest free friendly squad comes and follows; toggle, death and leaving end it.
return function(check, root)
	local saved = { Inf = TW.Infantry, TW = TW.PlayerBase, Hostile = TW.BasesHostile, Notify = TW.NotifyPlayer }
	dofile(root .. "lua/tw/sv_escort.lua")
	local e = TW.Escort
	local mine, theirs = { Valid = true }, { Valid = true }
	local alive = true
	local pos = Vector(0, 0, 0)
	local ply = { Valid = true, IsPlayer = function() return true end, Alive = function() return alive end, GetPos = function() return pos end }
	local near, far, enemy = { Base = mine, Pos = Vector(1000, 0, 0), Members = { 1 } }, { Base = mine, Pos = Vector(5000, 0, 0), Members = { 1 } },
		{ Base = theirs, Pos = Vector(100, 0, 0), Members = { 1 } }
	TW.Infantry = { Squads = { far, enemy, near }, Attach = function() end, SetOrder = function(s, o) s.Order = o end }
	TW.BasesHostile = function(a, b) return a ~= b end
	TW.NotifyPlayer = function() end
	TW.PlayerBase = function() return nil end
	check(e.Request(ply) == false, "escort: needs a side")
	TW.PlayerBase = function() return mine end
	local ok, s = e.Request(ply)
	check(ok and s == near and near.EscortPly == ply and near.Order.Type == "escort_player", "escort: the nearest friendly squad comes (never an enemy one)")
	pos = Vector(300, 300, 0)
	check(e.Think(near) == true and near.Order.Pos.x == 300, "escort: its goal follows the player")
	check(e.Request(ply) == false and near.EscortPly == nil, "escort: asking again dismisses it")
	e.Request(ply)
	alive = false
	check(e.Think(near) == false and near.EscortPly == nil, "escort: ends when the player falls")
	-- The side sends its best: an elite squad a bit further off beats a green one close by; a bailed crew going home is
	-- left to go.
	alive, pos = true, Vector(0, 0, 0)
	local elite, crew = { Base = mine, Pos = Vector(2500, 0, 0), Members = { 1 }, Vet = 2 }, { Base = mine, Pos = Vector(200, 0, 0), Members = { 1 }, Bailed = true }
	local squads = TW.Infantry.Squads
	squads[#squads + 1], squads[#squads + 2] = elite, crew
	local _, got = e.Request(ply)
	check(got == elite, "escort: a veteran squad comes before a green one close by, never a crew heading home")
	e.Request(ply)
	squads[#squads], squads[#squads - 1] = nil, nil
	-- Ping: the region under (or nearest) the crosshair becomes the side's objective for a while.
	local savedRegions, savedIntel = TW.Regions, TW.Intel
	local meta = { __index = { IsValid = function() return true end } }
	local za = setmetatable({ GetPos = function() return Vector(500, 0, 0) end, GetName = function() return "A1" end }, meta)
	local zb = setmetatable({ GetPos = function() return Vector(9000, 0, 0) end, GetName = function() return "D1" end }, meta)
	local under
	TW.Regions = { Meta = meta, List = { za, zb }, All = function() return { zb, za } end, At = function() return under end }
	dofile(root .. "lua/tw/sv_intel.lua")
	ply.GetEyeTrace = function() return { Hit = true, HitPos = Vector(400, 0, 0) } end
	alive = true
	local okp, z = e.Ping(ply)
	check(okp and z == za and TW.Intel.PingedZone(mine, CurTime()) == za, "ping: the region nearest the crosshair is the side's objective")
	check(TW.Intel.PingedZone(mine, CurTime() + 200) == nil and TW.Intel.PingedZone(theirs, CurTime()) == nil, "ping: it lapses after 2 minutes and only counts for that side")
	ply.GetEyeTrace = function() return { Hit = true, HitPos = Vector(5000, 5000, 0) } end
	check(e.Ping(ply) == false, "ping: nothing within 3000 u of the crosshair, nothing pinged")
	under = zb
	local oku, zu = e.Ping(ply)
	check(oku and zu == zb, "ping: the region under the crosshair, however far its heart")
	under = nil
	-- The war map names the region outright: no aim needed, but only a region counts.
	local okm, zm = e.Ping(ply, zb)
	check(okm and zm == zb and TW.Intel.PingedZone(mine, CurTime()) == zb, "ping: a region clicked on the war map is pinged without aiming")
	check(e.Ping(ply, { Valid = true }) == false, "ping: something that is not a region falls back to the crosshair")
	-- Commander marks: push and ignore stand per region, side by side; the general's value of each region follows them.
	local okI = e.Ping(ply, za, "ignore")
	check(okI and TW.Intel.MarkValue(mine, za, CurTime()) < 1 and TW.Intel.MarkValue(mine, zb, CurTime()) > 1,
		"commander: one region written off while another is pushed")
	check(TW.Intel.MarkValue(theirs, za, CurTime()) == 1 and TW.Intel.MarkValue(mine, za, CurTime() + 200) == 1, "commander: marks are per side and lapse")
	check(TW.Intel.PingedZone(mine, CurTime()) == zb, "commander: the pushed region is still the side's objective")
	-- Spotting: the hostile vehicle closest to the player's crosshair, inside the cone and in range.
	local hostile = function(x, y) return x ~= y end
	local eye, dir = { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 }
	local ahead = { Alive = true, Base = theirs, Pos = { x = 3000, y = 150, z = 0 } }
	local centre = { Alive = true, Base = theirs, Pos = { x = 5000, y = 20, z = 0 } }
	local friend = { Alive = true, Base = mine, Pos = { x = 2000, y = 0, z = 0 } }
	local behind = { Alive = true, Base = theirs, Pos = { x = -2000, y = 0, z = 0 } }
	local dead = { Alive = false, Base = theirs, Pos = { x = 1000, y = 0, z = 0 } }
	local farOff = { Alive = true, Base = theirs, Pos = { x = 90000, y = 0, z = 0 } }
	check(e.SpotPick(eye, dir, { ahead, centre, friend, behind, dead, farOff }, mine, hostile) == centre, "spot: the enemy nearest the crosshair is spotted")
	check(e.SpotPick(eye, dir, { friend, behind, dead, farOff }, mine, hostile) == nil, "spot: never a friend, a wreck, one behind or out of range")
	local squad = { Base = theirs, Pos = { x = 4000, y = 0, z = 0 }, Members = { 1 } }
	check(e.SpotPick(eye, dir, { ahead, squad }, mine, hostile) == squad, "spot: an enemy squad can be spotted too")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/tw/sv_net.lua"):find("Mk.Spot[n]", 1, true) and Src("lua/tw/cl_hud.lua"):find("local spotted = net.ReadBool()", 1, true)
		and Src("lua/tw/sv_escort.lua"):find('concommand.Add("tw_spot"', 1, true), "spot: tw_spot marks it for every HUD")
	check(Src("lua/tw/sv_escort.lua"):find('"PlayerButtonDown"', 1, true) and Src("lua/tw/sh_config.lua"):find('ClientVar("spot_key"', 1, true), "spot: a key (middle mouse by default) spots without binding")
	-- Wingman: the nearest free friendly vehicle follows the player.
	local here = Vector(0, 0, 0)
	local w1 = { Alive = true, Activated = true, Base = mine, Pos = Vector(3000, 0, 0) }
	local w2 = { Alive = true, Activated = true, Base = mine, Pos = Vector(1500, 0, 0), Order = { Type = "retreat" } }
	local w3 = { Alive = true, Activated = true, Base = theirs, Pos = Vector(500, 0, 0) }
	local w4 = { Alive = true, Activated = false, Base = mine, Pos = Vector(400, 0, 0) }
	local w5 = { Alive = true, Activated = true, Base = mine, Pos = Vector(200, 0, 0), WingPly = {} }
	check(e.WingPick(here, { w1, w2, w3, w4, w5 }, mine, hostile) == w1, "wingman: the nearest free, active, unhurt friendly vehicle comes")
	check(e.WingPick(here, { w2, w3, w4, w5 }, mine, hostile) == nil, "wingman: none when every vehicle is busy, hostile or retreating")
	local gx, gy = e.WingGoal({ x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 0 })
	check(gx < 0 and math.abs(gy) > 100, "wingman: it keeps behind and beside the player")
	check(Src("lua/tw/sv_intel.lua"):find("u.WingPly", 1, true) and Src("lua/tw/sv_commander.lua"):find("Commandable", 1, true)
		and Src("lua/tw/cl_warmap.lua"):find('"tw_request_armor"', 1, true), "wingman: the general leaves it alone and the war map asks for it")
	-- A spotted enemy is the escort's target for ATTACK_LIFE s while it lives; then it follows again.
	local tgt = { Alive = true, Pos = Vector(900, 0, 0) }
	local wing = { SpotTarget = tgt, SpotTargetUntil = 130 }
	check(e.AttackGoal(wing, 100) == tgt.Pos, "spot orders: the wingman goes for the spotted enemy")
	check(e.AttackGoal(wing, 131) == nil and wing.SpotTarget == nil, "spot orders: after a while it comes back to the player")
	wing.SpotTarget, wing.SpotTargetUntil, tgt.Alive = tgt, 130, false
	check(e.AttackGoal(wing, 100) == nil, "spot orders: a dead target ends the attack")
	local sq = { SpotTarget = { Members = { 1 }, Pos = Vector(5, 5, 0) }, SpotTargetUntil = 50 }
	check(e.AttackGoal(sq, 10) == sq.SpotTarget.Pos, "spot orders: a squad target counts while it has soldiers")
	-- Hold orders (BF5/BF14): the spot key at open ground sends the escort to hold there; at the player's feet it follows again.
	local hw, hs = {}, {}
	check(e.HoldOrder({ hw, hs }, Vector(2000, 0, 0), Vector(0, 0, 0)) == "hold" and hw.HoldPos and hs.HoldPos and hw.HoldPos.x == 2000, "hold orders: the escort holds where its player points")
	check(e.AttackGoal(hw, 0) == nil and (e.AttackGoal(hw, 0) or hw.HoldPos) == hw.HoldPos, "hold orders: the hold spot is the goal when nothing was spotted")
	check(e.HoldOrder({ hw, hs }, Vector(100, 0, 0), Vector(0, 0, 0)) == "follow" and not hw.HoldPos and not hs.HoldPos, "hold orders: pointing at your own feet calls them back")
	check(e.HoldOrder({}, Vector(2000, 0, 0), Vector(0, 0, 0)) == nil, "hold orders: no escort, no order")
	check(Src("lua/tw/sv_escort.lua"):find("s.HoldPos or ply:GetPos()", 1, true) and Src("lua/tw/sv_escort.lua"):find("u.HoldPos", 1, true), "hold orders: wingman and squad drive to the hold spot")
	TW.Regions = savedRegions
	TW.Infantry, TW.PlayerBase, TW.BasesHostile, TW.NotifyPlayer = saved.Inf, saved.TW, saved.Hostile, saved.Notify
	-- Riding with the player: the escort climbs onto the player's vehicle when it drives off, gets down when it stops,
	-- the player gets out, or the squad fights.
	local r = TW.Escort.RideWant
	check(r(true, 200, false, false) and not r(true, 100, false, false), "escort ride: they climb on once the player drives off")
	check(r(true, 60, false, true) and not r(true, 10, false, true), "escort ride: riders stay on through slow driving, get down when it stops")
	check(not r(false, 300, false, true) and not r(true, 300, true, true), "escort ride: off when the player gets out or the squad is in a fight")
	local esc = Src("lua/tw/sv_escort.lua")
	check(esc:find(".Mount(s,", 1, true) and esc:find(".Dismount(s,", 1, true), "escort ride: uses the tank riders' mount and dismount")
	-- Captured orders: a player who kills an enemy officer learns where that side's vehicles and squads near him are.
	local foeBase, otherBase = { Valid = true }, { Valid = true }
	local tank, squadNear, far2, other, wreck = { Base = foeBase, Pos = Vector(1000, 0, 0) }, { Base = foeBase, Pos = Vector(0, 2000, 0), Members = { 1 } },
		{ Base = foeBase, Pos = Vector(9000, 0, 0) }, { Base = otherBase, Pos = Vector(500, 0, 0) }, { Base = foeBase, Pos = Vector(100, 0, 0), Alive = false }
	local got2 = e.OrdersReveal and e.OrdersReveal({ tank, squadNear, far2, other, wreck, { Base = foeBase, Pos = Vector(50, 0, 0), Members = {} } }, foeBase, Vector(0, 0, 0)) or {}
	check(#got2 == 2 and got2[1] == tank and got2[2] == squadNear, "orders: the officer's side's forces near him are revealed (not far ones, other sides, wrecks or empty squads)")
	check(esc:find('"TW_Orders"', 1, true) and esc:find("TW_Officer", 1, true), "orders: taken off a dead officer")
	-- Spotting is a living soldier's call: a dead player's death camera reveals nothing.
	do
		local sPB = TW.PlayerBase
		TW.PlayerBase = function() return mine end
		local dead = { Valid = true, IsPlayer = function() return true end, Alive = function() return false end }
		local ok, why = e.Spot(dead, 1e6)
		check(ok == false and type(why) == "string", "spot: a dead player cannot spot (" .. tostring(why) .. ")")
		TW.PlayerBase = sPB
	end
end
