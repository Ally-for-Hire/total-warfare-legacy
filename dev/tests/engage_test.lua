-- Matchup and engage (lua/tw/sv_matchup.lua, sv_unit_engage.lua). Live: vehicles held with an enemy they could not see
-- and drove up to ones they could not hurt.
return function(check, root)
	local savedMatchup, savedServer, savedAll, savedHostile, savedLine, savedWet = TW.Matchup, SERVER, TW.Units.All, TW.BasesHostile, util.TraceLine, TW.Units.Wet
	local savedStep, savedQuarry = TW.Units.Meta.EngageStep, TW.Units.Meta.Quarry
	SERVER, TW.Matchup = true, nil
	dofile(root .. "lua/tw/sv_matchup.lua")
	dofile(root .. "lua/tw/sv_unit_engage.lua")
	local m = TW.Matchup

	check(m.Judge(300, 100, 60, 50, 120) == "press", "matchup: I get through it and it cannot get through me")
	check(m.Judge(300, 100, 60, 200, 120) == "fight", "matchup: both can")
	check(m.Judge(80, 200, 50, 300, 50) == "flank", "matchup: only its sides give way")
	check(m.Judge(30, 200, 80, 300, 50) == "avoid", "matchup: it kills me and nothing of mine kills it")
	check(m.Judge(30, 200, 80, 20, 120) == "shrug", "matchup: neither can")
	check(m.Judge(nil, 200, 80, 300, 50) == "fight" and m.Judge(30, nil, nil, 300, 50) == "fight", "matchup: unknown numbers change nothing")
	local at, fwd = { x = 0, y = 0 }, { x = 1, y = 0 }
	check(m.Face(at, fwd, { x = 500, y = 100 }) == "front" and m.Face(at, fwd, { x = 0, y = 500 }) == "side"
		and m.Face(at, fwd, { x = -500, y = 0 }) == "rear", "matchup: which face a shot meets")

	local base, foeBase = {}, {}
	local verdict = "fight"
	m.Verdict = function() return verdict end
	TW.BasesHostile = function(a, b) return a ~= b end
	TW.Units.Wet = function() return false end
	-- A wall along y: nothing sees across x = 1000 unless it looks from |y| > 600.
	util.TraceLine = function(tr)
		local blocked = tr.start.y < 600 and tr.start.y > -600
		if tr.output then tr.output.Fraction = blocked and 0.5 or 1 end
		return tr.output
	end
	local function Make()
		local orders = {}
		local unit = setmetatable({ Id = 1, Alive = true, Base = base, Pos = Vector(0, 0, 0), Diff = { Angling = true }, InHold = true, Gun1 = { IsValid = function() return true end },
			Muzzle = function() return Vector(0, 0, 100) end, ClearAt = function() return 0 end, PopSmoke = function(self) self.Smoked = true end }, { __index = TW.Units.Meta })
		unit.SetOrder = function(self, order) orders[#orders + 1] = order self.Order = order end
		return unit, orders
	end
	local foe = { Id = 2, Alive = true, Base = foeBase, Pos = Vector(3000, 0, 0), Baseplate = { IsValid = function() return true end, GetForward = function() return Vector(1, 0, 0) end } }
	TW.Units.All = function() return { foe } end

	local unit, orders = Make()
	for step = 0, 11 do unit:EngageStep(step * 0.5) end
	check(#orders == 0, "engage: a few seconds without a line is not yet a reason to move")
	for step = 12, 30 do unit:EngageStep(step * 0.5) end
	local order = orders[1]
	check(order and order.Engage == "fire" and math.abs(order.Pos.y) >= 600, "engage: held with an unseen enemy near, it drives to a spot with a line ("
		.. tostring(order and order.Engage) .. " " .. tostring(order and order.Pos.y) .. ")")
	check(#orders == 1, "engage: one move, then it gets time to make it")

	unit, orders = Make()
	verdict = "avoid"
	for step = 0, 12 do unit:EngageStep(step * 0.5) end
	order = orders[1]
	check(order and order.Engage == "withdraw" and math.abs(order.Pos.y) < 600, "engage: outmatched, it gets out of sight instead of driving up")
	check(unit.Smoked, "engage: outmatched, it pops smoke")
	check((m.Calls[base] or {})[2] ~= nil, "engage: outmatched, it calls its side onto that vehicle")

	unit, orders = Make()
	verdict = "flank"
	unit:EngageStep(0)
	order = orders[1]
	check(order and order.Engage == "flank" and math.abs(order.Pos.y) >= 900 and math.abs(order.Pos.x - 3000) < 1, "engage: able to hurt only its sides, it goes to its side")

	-- A match-up across the map is no reason to drive: flanking one 12 000 u off meant crossing to it.
	for _, bad in ipairs({ "flank", "avoid" }) do
		unit, orders = Make()
		verdict = bad
		unit.InHold = false
		unit.Target = { Unit = { Id = 3, Alive = true, Pos = Vector(12000, 0, 0), Baseplate = foe.Baseplate }, Point = Vector(12000, 0, 60), Visible = true }
		for step = 0, 12 do unit:EngageStep(step * 0.5) end
		check(#orders == 0, "engage: no " .. bad .. " move for an enemy far across the map")
	end

	unit, orders = Make()
	verdict = "avoid"
	unit.Order = { Type = "retreat" }
	unit:EngageStep(0)
	check(#orders == 0, "engage: a retreating vehicle is left alone")

	-- A move of its own ends. Live: vehicles stayed at their firing or hiding spot for good, the war stagnant.
	local war = { Type = "capture", Task = "t", Pos = Vector(4000, 0, 0) }
	local mover = setmetatable({ Amphibious = true, Repath = function() end, BeginReach = function() end }, { __index = TW.Units.Meta })
	mover:SetOrder(war)
	mover:SetOrder({ Type = "capture", Task = "t", Relocated = true, Pos = Vector(0, 900, 0) })
	local first = mover.Order
	check(first.Back and first.Back.Type == "capture" and first.Back.Pos.x == 4000 and first.Until, "engage: a move of its own remembers the war's order and has an end")
	mover:SetOrder({ Type = "capture", Task = "t", Relocated = true, Pos = Vector(0, 1800, 0) }, true)
	check(mover.Order.Back.Pos.x == 4000, "engage: a second move still remembers the war's order, not the first move")
	unit, orders = Make()
	unit.InHold = false
	unit.Order = { Type = "capture", Relocated = true, Until = 10, Back = war }
	TW.Units.All = function() return {} end
	unit:EngageStep(5)
	check(#orders == 0, "engage: the move stands its time")
	unit.Target = { Visible = true, Point = Vector(3000, 0, 0) }
	unit:EngageStep(11)
	check(#orders == 0, "engage: it stays while it has something in its sights")
	unit.Target = nil
	unit:EngageStep(12)
	check(orders[1] == war, "engage: then it goes back to the war's order")

	-- A player's war vehicle is a foe like any other, from what the side has seen of it (sv_rival.lua). Live: the owner's
	-- tank (995 mm front, 91 mm side) was met with "fight" by everything, which drove up its front and died.
	do
		local savedRival, savedPlayers, savedVerdict = TW.Rival, player.GetAll, m.Verdict
		dofile(root .. "lua/tw/sv_matchup.lua") -- the real Verdict again
		local ply = { IsValid = function() return true end, Alive = function() return true end, UserID = function() return 7 end }
		local plate = { IsValid = function() return true end, GetForward = function() return Vector(1, 0, 0) end }
		local state = { Root = plate, SeenPos = Vector(3000, 0, 0), SeenAt = 0, Faces = { front = 995 }, Kit = { Pen = 583 } }
		TW.Rival = { Watch = { [ply] = state } }
		local foe7 = m.PlayerFoe(ply, 0)
		check(foe7 and foe7.Id == "p7" and foe7.Pos == state.SeenPos, "matchup: a player's vehicle is a foe, where it was seen")
		local ahead = { Pos = Vector(6000, 0, 0), PenMm = 150, PenAt = math.huge, ArmourMm = { front = 40 } }
		check(m.Verdict(ahead, foe7, 0) == "flank", "matchup: a front it cannot get through, sides unseen: go and look at a side")
		state.Faces.side = 91
		foe7 = m.PlayerFoe(ply, 1)
		check(m.Verdict(ahead, foe7, 1) == "flank", "matchup: front too thick, side seen thin: flank")
		ahead.PenMm = 30
		check(m.Verdict(ahead, foe7, 1) == "avoid", "matchup: nothing of mine gets through a side it has seen: keep away")
		check(m.PlayerFoe(ply, 100) and m.PlayerFoe(ply, 100).Pos == state.SeenPos, "matchup: unseen since, it stays where it was last seen")
		state.Faces = {}
		check(m.PlayerFoe(ply, 1) == nil, "matchup: nothing seen of it yet, nothing is assumed")
		TW.Rival, player.GetAll, m.Verdict = savedRival, savedPlayers, savedVerdict
	end

	-- Shooting at nothing: a dead target, an unsettled aim, a fire mission with nobody left there.
	local units = TW.Units
	check(units.Dead({ Unit = { Alive = false } }) and not units.Dead({ Unit = { Alive = true } }), "fire: a wrecked vehicle is no target")
	check(units.Dead({ Npc = { Valid = false } }) and units.Dead({ Npc = { Health = function() return 0 end } }), "fire: a dead soldier is no target")
	check(not units.Dead({ Mission = true }), "fire: a fire mission is not a dead thing")
	local diff = { AimError = 1.6, Settle = 3 }
	check(not units.Settled(diff, 0, 12000), "fire: no main-gun round on first sight at long range")
	check(units.Settled(diff, 12, 12000), "fire: it fires once the crew has settled")
	check(units.Settled(diff, 0, 3000), "fire: up close it fires at once")
	check(units.Settled({ AimError = 3, Settle = 4 }, 40, 30000), "fire: however poor the crew, a settled one still shoots")
	local savedIntel = TW.Intel
	TW.Intel = { For = function() return { Mem = { a = { x = 100, y = 0, Seen = 90 } } } end }
	local mission = { Point = Vector(0, 0, 0) }
	check(units.MissionLive(base, mission, 100), "fire: area fire where an enemy was just seen")
	check(not units.MissionLive(base, mission, 130), "fire: none once nobody has been seen there for a while")
	check(not units.MissionLive(base, { Point = Vector(5000, 0, 0) }, 100), "fire: none where nobody was seen")
	check(units.MissionLive(base, { Point = Vector(5000, 0, 0), Player = true }, 100), "fire: a player's own call is obeyed")
	TW.Intel = savedIntel

	TW.Matchup, SERVER, TW.Units.All, TW.BasesHostile, util.TraceLine, TW.Units.Wet = savedMatchup, savedServer, savedAll, savedHostile, savedLine, savedWet
	TW.Units.Meta.EngageStep, TW.Units.Meta.Quarry = savedStep, savedQuarry
end
