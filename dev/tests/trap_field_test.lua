-- Traps: a vehicle that drove and then wedged for good (the watchdog recycled it) marks that ground on the field's
-- "trap" channel. The channel is kept per map across sessions (Adapt "Field"), fades with play time and with every
-- clean passage, both route planners pay for it like "stuck", and a war's first placement pass keeps base yards off it.
return function(check, root)
	local f, units = TW.Field, TW.Units
	f.Reset()
	check(units.Trapped ~= nil and f.Export ~= nil and f.Import ~= nil, "trap: Units.Trapped and Field Export/Import exist")
	if not (units.Trapped and f.Export and f.Import) then return end
	local now = CurTime()
	units.Trapped(Vector(1000, 1000, 0))
	local w = f.At("trap", 1000, 1000, now)
	check(w > 0, "trap: a recycled wedge marks the ground")
	check(f.HalfOf("trap") > f.HalfOf("stuck"), "trap: it outlasts a one-off stuck mark")

	local d = f.Export(now)
	f.Reset()
	f.Import(d, now)
	check(math.abs(f.At("trap", 1000, 1000, now) - w) < 1e-6, "trap: kept across a session")
	f.Deposit("stuck", 0, 0, 5, 0, now)
	check(f.Export(now).stuck == nil, "trap: only kept kinds are saved")
	f.Reset()
	f.Import({ trap = { ["x"] = 1, ["5"] = 0 / 0, ["7"] = 1e300, ["-1"] = 1 } }, now)
	local n = 0 for _ in pairs((f.Ch.trap or { W = {} }).W) do n = n + 1 end
	check(n == 0, "trap: a malformed save adds nothing")
	f.Reset()
	f.Import(d, now)

	local m = {}
	f.Walk(m, 1000, 1000, now, true, "stuck", nil, "trap")
	f.Walk(m, 3000, 3000, now, true, "stuck", nil, "trap")
	check(f.At("trap", 1000, 1000, now) < w, "trap: a clean passage lightens it")

	check(TW.Adapt.Persisted.Field ~= nil, "trap: the field is a persisted learner")
	check(TW.War and TW.War.TrapNear and TW.War.TrapNear(Vector(1000, 1000, 0), now) and not TW.War.TrapNear(Vector(9000, 9000, 0), now),
		"trap: a base yard near a trap is refused, one far from it is not")
	local function src(p) return io.open(root .. "lua/tw/" .. p):read("*a") end
	local whole = f.At("trap", 1000, 1000, now)
	local other = f.At("stuck", 1000, 1000, now) + f.OLD_K * f.At("old", 1000, 1000, now)
	check(whole > 0 and math.abs(f.Toll(f.Tolls(nil, now), 1000, 1000, now) - whole - other) < 1e-9,
		"trap: every route pays its whole weight (vnav_test and run_tests drive both planners round paid ground)")
	check(src("sv_unit.lua"):find("Units.Trapped(self.Pos)", 1, true) and src("sv_unit.lua"):find('"trap")', 1, true), "trap: the watchdog marks it and a unit's clean passage lightens it")
	check(src("sv_war_place.lua"):find("War.TrapNear(g", 1, true) ~= nil, "trap: war placement asks it")
	f.Reset()
end
