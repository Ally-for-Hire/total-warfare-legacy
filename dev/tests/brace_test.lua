-- Brace (lua/tw/sv_unit_brace.lua). Live: AI vehicles drove on showing their sides to enemy vehicles and died.
return function(check, root)
	local savedMatchup, savedServer, savedBrace = TW.Matchup, SERVER, TW.Units.Meta.BraceError
	SERVER, TW.Matchup = true, nil
	dofile(root .. "lua/tw/sv_matchup.lua")
	dofile(root .. "lua/tw/sv_unit_brace.lua")
	local m = TW.Matchup
	local verdict = "fight"
	m.Verdict = function() return verdict end

	local function Make(foePos)
		local foe = { Id = 2, Alive = true, Pos = foePos }
		return setmetatable({ Pos = Vector(0, 0, 0), Diff = { Angling = true }, Traits = { Angle = 25 },
			Target = { Unit = foe, Visible = true } }, { __index = TW.Units.Meta })
	end
	local east, north = Vector(1, 0, 0), Vector(0, 1, 0)

	local unit = Make(Vector(2000, 0, 0))
	check(unit:BraceError(0, north, 90) ~= nil, "brace: a flank toward a visible enemy vehicle turns the front to it")
	local err = unit:BraceError(0.5, north, 90)
	check(err and math.abs(err) > 40, "brace: and keeps turning while the front is still off (" .. tostring(err) .. ")")
	check(unit:BraceError(1, east, 0 + 25) == nil, "brace: front on (angled), it drives on")
	check(unit:BraceError(2, north, 90) == nil, "brace: then eight seconds of driving before another")
	check(unit:BraceError(10, north, 90) ~= nil, "brace: and again after that")

	unit = Make(Vector(2000, 0, 0))
	check(unit:BraceError(0, east, 0) == nil, "brace: already facing it, nothing to do")
	verdict = "press"
	check(Make(Vector(2000, 0, 0)):BraceError(0, north, 90) == nil, "brace: it cannot hurt this one, no turn")
	verdict = "fight"
	check(Make(Vector(6000, 0, 0)):BraceError(0, north, 90) == nil, "brace: far across the map, no turn")
	unit = Make(Vector(2000, 0, 0))
	unit.Target.Visible = false
	check(unit:BraceError(0, north, 90) == nil, "brace: an enemy its side has not made out is never faced (no cheating)")
	unit = Make(Vector(2000, 0, 0))
	unit.Order = { Type = "retreat" }
	check(unit:BraceError(0, north, 90) == nil, "brace: a retreating vehicle runs")

	-- Through the real drive: a moving vehicle with its flank to the enemy stops to turn onto it.
	local driven = setmetatable({ Alive = true, Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), Fwd = north, YawRate = 0,
		Path = { Vector(0, 4000, 0) }, PathIdx = 1, Footprint = 300, CanNeutral = true, Wheeled = false, RecoverUntil = 0,
		HaltUntil = 0, YieldUntil = 0, AvoidUntil = 0, DriveNoted = true, Traits = { Angle = 25 }, Diff = { Angling = true },
		Casemate = false, ReportRoute = function() end, Keys = {}, Target = { Visible = true, Unit = { Alive = true, Pos = Vector(2000, 0, 0) } },
		Baseplate = { GetForward = function() return north end } }, { __index = TW.Units.Meta })
	driven.Act = function(self, name, on) self.Keys[name] = on end
	driven:Drive(100)
	check((driven.Keys.TurnLeft or driven.Keys.TurnRight) and not driven.Keys.MoveForward, "brace: the drive turns in place onto it")

	SERVER, TW.Matchup, TW.Units.Meta.BraceError = savedServer, savedMatchup, savedBrace
end
