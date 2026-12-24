-- Self-preservation (sv_infantry_nerve.lua): ground where men just fell is gone round, else waited out, then crossed in
-- bounds; a squad defending its own base stands.
return function(check, root, file)
	local saved = { field = TW.Field, take = TW.Infantry.TakeCover, walk = TW.Infantry.Walkable, threat = TW.Infantry.VehicleThreat,
		signal = TW.Signal, cascade = TW.Cascade, server = SERVER, player = player }
	TW.Field, TW.Signal, TW.Cascade, SERVER = nil, nil, nil, true
	player = player or { GetHumans = function() return {} end }
	for _, name in ipairs({ "sv_cascade", "sv_field", "sv_signal" }) do dofile(root .. "lua/tw/" .. name .. ".lua") end
	dofile(file or root .. "lua/tw/sv_infantry_nerve.lua")
	local inf = TW.Infantry
	local covered, sent = 0, {}
	inf.TakeCover = function() covered = covered + 1 end
	inf.Walkable, inf.VehicleThreat = nil, nil
	local base = { IsValid = function() return true end, EntIndex = function() return 7 end, GetPos = function() return Vector(-5000, 0, 0) end }
	local function Man() return { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 0) end, StopGoal = function(m) m.Stopped = true end } end
	local function Squad() return { Base = base, Pos = Vector(0, 0, 0), Order = { Type = "attack" } } end
	local function Move(man) sent[man] = true end
	local goal = Vector(4000, 0, 0)

	local squad, men = Squad(), { Man(), Man(), Man(), Man() }
	check(not inf.Nerve(squad, men, goal, 100, Move), "nerve: clean ground is walked as ordered")

	for _ = 1, 4 do inf.NoteFall({ Base = base }, Vector(900, 0, 0), 100) end
	check(inf.Nerve(squad, men, goal, 101, Move) and squad.Caution.Via and math.abs(squad.Caution.Via.y) > 400 and sent[men[1]],
		"nerve: where men just fell, the squad goes round")

	-- Dead ground across the whole front: no way round, so they get down, then cross in bounds.
	for y = -1200, 1200, 200 do for _ = 1, 4 do inf.NoteFall({ Base = base }, Vector(900, y, 0), 100) end end
	squad, sent, covered = Squad(), {}, 0
	check(inf.Nerve(squad, men, goal, 101, Move) and covered == 1 and not next(sent), "nerve: with no way round it takes cover short of the ground")
	check(inf.Nerve(squad, men, goal, 101 + inf.PATIENCE + 1, Move) and sent[men[1]] ~= sent[men[2]],
		"nerve: after waiting it crosses half at a time")

	squad = Squad()
	check(not inf.Nerve(squad, men, Vector(-4500, 0, 0), 101, Move), "nerve: defending its own base it does not hang back")

	squad = Squad()
	squad.Nerve = 0.55 -- morale's score (sv_morale.lua), the field this file once wrote over
	check(inf.Nerve(squad, men, goal, 101, Move) and squad.Nerve == 0.55 and type(squad.Caution) == "table", "nerve: a squad carrying a morale score keeps it")

	squad = Squad()
	squad.StandUntil = 130
	check(not inf.Nerve(squad, men, goal, 101, Move), "nerve: a last stand is not held back")

	squad = Squad()
	inf.NoteFall(squad, Vector(0, 3000, 0), 200)
	check(not inf.Pinned(squad, 201), "nerve: one man down does not pin a squad")
	inf.NoteFall(squad, Vector(0, 3000, 0), 202)
	check(inf.Pinned(squad, 203) and not inf.Pinned(squad, 220), "nerve: two men down in a few seconds pin it for a while")

	-- A vehicle sitting on the objective and no launcher: not walked onto.
	inf.VehicleThreat = function(_, pos) if pos.x == 4000 then return { P = Vector(2500, 0, 0) } end end
	squad, sent = Squad(), {}
	check(inf.Nerve(squad, men, Vector(4000, 0, 0), 500, Move), "nerve: a squad with no launcher does not walk onto armour on its objective")
	men[2].TW_AT = true
	check(not inf.Nerve(Squad(), men, Vector(4000, 0, 0), 500, Move), "nerve: with a launcher it goes in")

	TW.Signal, TW.Cascade, SERVER, player = saved.signal, saved.cascade, saved.server, saved.player
	TW.Field, inf.TakeCover, inf.Walkable, inf.VehicleThreat = saved.field, saved.take, saved.walk, saved.threat
end
