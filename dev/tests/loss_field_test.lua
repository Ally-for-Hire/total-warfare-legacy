-- Losses on the field: a side's deaths weigh the ground where they fell (channel "loss:<base>"), its routes pay for that
-- ground, and a vehicle that gets through a cell unhit and unwedged is evidence the cell is safer (Field.Pass), on both
-- the stuck and its side's loss channel. No timer decides anything here; time only fades confidence.
return function(check, root)
	local f = TW.Field
	check(f.Pass and f.LossOf and f.LOSS_K, "loss field: Field.Pass, Field.LossOf and Field.LOSS_K exist")
	if not (f.Pass and f.LossOf) then return end
	f.Reset()
	local base = { TWState = {}, EntIndex = function() return 7 end }
	local ch = f.LossOf(base)
	check(ch == "loss:7" and f.LossOf(base) == ch, "loss field: one channel per side")
	f.Deposit(ch, 0, 0, 10, 0, 0)
	f.Pass(ch, f.Key(0, 0))
	check(math.abs(f.At(ch, 0, 0, 0) - 10 * (1 - f.PASS)) < 1e-9, "loss field: a safe passage takes weight away")

	local u = setmetatable({ Pos = Vector(0, 0, 0), Base = base, StuckTotal = 0 }, TW.Units.Meta)
	f.Deposit("stuck", 0, 0, 10, 0, 0)
	local before = f.At(ch, 0, 0, 0)
	u:SlowField(1)
	u.Pos = Vector(600, 0, 0)
	u:SlowField(2)
	check(f.At(ch, 0, 0, 0) < before and f.At("stuck", 0, 0, 0) < 10, "loss field: leaving a cell unharmed is a safe passage")
	before = f.At(ch, 600, 0, 0)
	f.Deposit(ch, 600, 0, 5, 0, 2)
	before = f.At(ch, 600, 0, 2)
	u.LastHit = 3
	u.Pos = Vector(1200, 0, 0)
	u:SlowField(4)
	check(f.At(ch, 600, 0, 2) == before, "loss field: a cell left after a hit is no safe passage")

	f.Reset()
	TW.Intel.UnitDied({ Id = 99, Role = "MBT", Price = 400, Base = base, Pos = Vector(3000, 3000, 0) }, nil)
	check(f.At(ch, 3000, 3000, CurTime()) > 0, "loss field: a vehicle's death weighs its side's ground where it fell")
	local intel = io.open(root .. "lua/tw/sv_intel.lua"):read("*a")
	check(intel:find("Lost(sq.Base, npc:GetPos(), cost)", 1, true) ~= nil, "loss field: a soldier's death does too")
	local nav = io.open(root .. "lua/tw/sv_nav.lua"):read("*a")
	local vnav = io.open(root .. "lua/tw/sv_vnav.lua"):read("*a")
	check(nav:find("LOSS_K", 1, true) and vnav:find("LOSS_K", 1, true), "loss field: both route planners pay for their side's losses")

	-- Squads are movers too: a squad that crosses a cell losing nobody is safe-passage evidence for its side.
	f.Reset()
	check(f.Walk ~= nil, "loss field: TW.Field.Walk is the one mover rule")
	if f.Walk then
		f.Deposit(ch, 600, 0, 4, 300, 1)
		local w0 = f.At(ch, 600, 0, 1)
		local sq = {}
		check(f.Walk(sq, 600, 0, 1, true, ch) == true and f.At(ch, 600, 0, 1) == w0, "loss field: entering a cell proves nothing yet")
		check(f.Walk(sq, 610, 0, 2, true, ch) == false, "loss field: moving inside a cell is no change")
		f.Walk(sq, 1200, 0, 3, true, ch)
		local w1 = f.At(ch, 600, 0, 1)
		check(w1 < w0, "loss field: leaving it cleanly lightens it")
		f.Walk(sq, 600, 0, 4, true, ch)
		f.Walk(sq, 1200, 0, 5, false, ch)
		check(f.At(ch, 600, 0, 1) == w1, "loss field: leaving it after a loss there does not")
	end
	local brain = io.open(root .. "lua/tw/sv_infantry_brain.lua"):read("*a")
	check(brain:find("TW.Field.Walk(squad", 1, true) ~= nil and intel:find("sq.LastLoss = ", 1, true) ~= nil,
		"loss field: squads walk the field and a soldier's death marks his squad's loss")
	f.Reset()
end
