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
	-- What a route pays (F.Tolls, F.Toll): every ground cost at once, the same sum as reading each channel by itself.
	f.Reset()
	local realSignal, seed = TW.Signal, 11
	local function Rand(n) seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 * n end
	local heard
	TW.Signal = { Tolls = function(whose, _, add) heard = whose add(f.Ch["launch:1"], 2) end }
	for _, name in ipairs({ "stuck", "trap", "old", ch, "loss:8", "launch:1" }) do
		for _ = 1, 40 do f.Deposit(name, Rand(6000), Rand(6000), 1 + Rand(8), Rand(600), Rand(50)) end
	end
	local list, worst = f.Tolls(ch, 60), 0
	for _ = 1, 3000 do
		local x, y = Rand(6000), Rand(6000)
		local want = f.At("stuck", x, y, 60) + f.At("trap", x, y, 60) + f.LOSS_K * f.At(ch, x, y, 60) + f.OLD_K * f.At("old", x, y, 60) + 2 * f.At("launch:1", x, y, 60)
		worst = math.max(worst, math.abs(f.Toll(list, x, y, 60) - want))
	end
	check(worst < 1e-9 and heard == base, "loss field: a route pays for stuck, trap, old ground, its own losses and what its side hears, and for nobody else's losses")
	heard = nil
	check(#f.Tolls(nil, 60) == 3 and heard == nil, "loss field: a route of no side pays only for the ground itself")
	f.Reset()
	check(#f.Tolls("loss:404", 60) == 0, "loss field: clean ground costs nothing")
	TW.Signal = realSignal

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
