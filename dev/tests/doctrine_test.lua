-- Doctrines (sv_general.lua): a live general draws one per match (Gen.PickDoctrine), a Cfg overlay between its own Cfg
-- and Gen.Cfg, so two matches on one map do not play the same; Gen.New without one stays standard (tests and sims).
return function(check, root)
	local gen = PB.General
	check(gen.Doctrines and gen.Doctrines.standard and gen.Doctrines.raider and gen.Doctrines.hunter and gen.Doctrines.prober,
		"doctrine: standard, raider, hunter and prober exist")
	local listed, named = 0, true
	for k in pairs(gen.Doctrines or {}) do listed = listed + 1 end
	for _, k in ipairs(gen.DoctrineNames or {}) do named = named and gen.Doctrines[k] ~= nil end
	check(named and listed == #(gen.DoctrineNames or {}), "doctrine: DoctrineNames lists every doctrine once")
	local g = gen.New({ Doctrine = "raider" })
	check(g.Doctrine == "raider" and g.Cfg.PressureFrac == gen.Doctrines.raider.PressureFrac and g.Cfg.ZoneWorth == gen.Cfg.ZoneWorth,
		"doctrine: raider overlays its fields and leaves the rest to Gen.Cfg")
	local s = gen.New()
	check(s.Doctrine == "standard" and s.Cfg.PressureFrac == gen.Cfg.PressureFrac, "doctrine: Gen.New without one is standard")
	check(gen.New({ Doctrine = "nonsense" }).Doctrine == "standard", "doctrine: an unknown name falls back to standard")
	check(gen.New({ Doctrine = "raider", Cfg = { PressureFrac = 0.1 } }).Cfg.PressureFrac == 0.1, "doctrine: the general's own Cfg wins")
	local saved = gen.Cfg.Doctrines
	gen.Cfg.Doctrines = false
	local off = gen.PickDoctrine()
	gen.Cfg.Doctrines = true
	local got, n = {}, 0
	local function rand(k) n = n + 1 return n % k + 1 end -- the shared RNG stream stays untouched for later tests
	for _ = 1, 10 do got[gen.PickDoctrine(rand)] = true end
	gen.Cfg.Doctrines = saved
	check(off == "standard" and got.standard and got.raider, "doctrine: the pick is standard when off and draws every doctrine when on")
	gen.Cfg.Doctrines = true
	local free = true
	for k = 1, 8 do free = free and gen.PickDoctrine(function(n) return (k - 1) % n + 1 end, { standard = true, raider = true, hunter = true }) == "prober" end
	local any = gen.PickDoctrine(function() return 1 end, { standard = true, raider = true, hunter = true, prober = true })
	gen.Cfg.Doctrines = saved
	check(free and gen.Doctrines[any] ~= nil, "doctrine: a war's generals draw different doctrines while any is left, then any")
	local f = io.open(root .. "lua/pb/sv_commander.lua", "rb")
	local src = f:read("*a") f:close()
	check(src:find("Doctrine = PB.General.PickDoctrine(nil, DoctrinesInUse(base))", 1, true) ~= nil, "doctrine: the commander's general draws one other generals do not use")
end
