-- Doctrines (sv_general.lua): a live general draws one per match (Gen.PickDoctrine), a Cfg overlay between its own Cfg
-- and Gen.Cfg, so two matches on one map do not play the same; Gen.New without one stays standard (tests and sims).
return function(check, root)
	local gen = TW.General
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
	-- Learned per map (STATE 204): a drawn general's assault outcomes teach its doctrine; the draw follows the evidence.
	local da = gen.DoctrineAdapt
	check(da and type(da.Report) == "function", "doctrine: Gen.DoctrineAdapt learns doctrines")
	if da then
		-- EndAssault also teaches the global assault ratio, which later tests read: both learners are swapped out.
		local savedDa, savedAs = gen.DoctrineAdapt, gen.Assault
		gen.DoctrineAdapt = TW.Adapt.New({ Name = "doctrine test", Decay = 0.95 })
		gen.Assault = TW.Adapt.New({ Name = "assault test", Decay = 0.9 })
		local d = gen.New({ Doctrine = "prober" })
		d.Stats.KilledCost, d.Stats.LostCost = 0, 0
		local m = { Target = 1, K0 = 0, L0 = 0, Learn = true, Ratio = 1.5 }
		d.Stats.KilledCost = 600
		d:EndAssault(m, true)
		local s0 = gen.New()
		s0.Stats.KilledCost, s0.Stats.LostCost = 0, 600
		s0:EndAssault({ Target = 1, K0 = 0, L0 = 0, Learn = true, Ratio = 1.5 }, false)
		local ep, es = gen.DoctrineAdapt:Estimate("doctrine", "prober", 0.5), gen.DoctrineAdapt:Estimate("doctrine", "standard", 0.5)
		check(ep > 0.5 and math.abs(es - 0.5) < 1e-9, "doctrine: a won assault raises its doctrine; a general that drew none teaches nothing")
		gen.DoctrineAdapt, gen.Assault = savedDa, savedAs
	end
	local f = io.open(root .. "lua/tw/sv_general.lua", "rb")
	local gs = f:read("*a") f:close()
	check(gs:find('Gen.DoctrineAdapt:Choose("doctrine"', 1, true) ~= nil and gs:find('PersistSelector("Doctrine"', 1, true) ~= nil,
		"doctrine: the live draw follows the per-map record, saved with the map's other lessons")
	local told = gen.DoctrineText
	check(type(told) == "table" and told.raider and told.hunter and told.prober and told.standard, "doctrine: every doctrine has a line for players")
	f = io.open(root .. "lua/tw/sv_commander.lua", "rb")
	local src = f:read("*a") f:close()
	check(src:find("TW.General.DoctrineText[g.Doctrine]", 1, true) ~= nil, "doctrine: players are told which one each general plays")
	check(src:find("Doctrine = own or TW.General.PickDoctrine(nil, DoctrinesInUse(base))", 1, true) ~= nil, "doctrine: the commander's general draws one other generals do not use, unless its faction fixes it")
	local profiles = TW.Doctrine.Profiles
	check(profiles.standard.General == nil and src:find("profile and profile.General", 1, true) ~= nil, "doctrine: a standard faction still draws")
	local real = true
	for _, name in ipairs(TW.Doctrine.List) do
		local general = profiles[name].General
		if general ~= nil and not gen.Doctrines[general] then real = false end
	end
	check(real and profiles.guerrilla.General == "raider" and profiles.swarm.General == "hunter", "doctrine: every faction doctrine names a real general doctrine (guerrillas raid, swarms hunt)")
	-- Faction doctrines differ where a watcher sees it: posts, forts, raiding, offensives, last stands (sh_doctrine.lua).
	check(profiles.fortress.FortCells > profiles.standard.FortCells and profiles.swarm.FortCells == 0 and profiles.blitz.PushLead < profiles.fortress.PushLead
		and profiles.swarm.LastStand == false and profiles.guerrilla.MainEvery > profiles.standard.MainEvery, "doctrine: each faction doctrine changes the war it makes")
	local settler = profiles.settler or {}
	check(settler.Posts == 0 and settler.FortCells == 0 and type(settler.Nests) == "table" and #settler.Nests == 0 and type(settler.Mix) == "table",
		"doctrine: a settler (dev/docs/COLONY.md) keeps no posts, digs nothing and builds no nests")
	local fields = { "Label", "Posts", "PostReserve", "FortCells", "FortPerCell", "MainEvery", "PushShare", "PushLead", "CounterFor" }
	local complete = true
	for _, name in ipairs(TW.Doctrine.List) do for _, key in ipairs(fields) do if profiles[name][key] == nil then complete = false end end end
	check(complete and TW.Doctrine.Named("nonsense") == profiles.standard, "doctrine: every profile is complete, an unknown name reads as standard")

	-- Vehicle taste (ARSENAL.md A1/A2): a raider likes a fast cheap vehicle over a heavy gun; a hunter the reverse.
	local light = { Cost = 120, PW = 40, Caliber = 25, MuzzleVel = 900 }
	local heavy = { Cost = 400, PW = 12, Caliber = 120, MuzzleVel = 1700 }
	local maxes = { Cost = 400, PW = 40, Caliber = 120, MuzzleVel = 1700 }
	local t = gen.Taste
	check(gen.TasteScore(t.raider, light, maxes) > gen.TasteScore(t.raider, heavy, maxes), "taste: a raider ranks a fast cheap vehicle above a heavy one")
	check(gen.TasteScore(t.hunter, heavy, maxes) > gen.TasteScore(t.hunter, light, maxes), "taste: a hunter ranks the big gun above the light one")
	check(t.standard == nil and gen.TasteScore({}, light, maxes) == 1, "taste: standard has none and judges everything alike")
	local low = gen.TasteScore(t.raider, heavy, maxes)
	check(low >= 1 - gen.TASTE_SWING and gen.TasteScore(t.raider, light, maxes) <= 1 + gen.TASTE_SWING, "taste: the swing stays within its bounds")
	check(gen.TasteScore(t.hunter, { Cost = 100 }, maxes) == 1, "taste: an unmeasured vehicle is neutral to taste over measured features")
	local csrc = io.open(root .. "lua/tw/sv_commander.lua"):read("*a")
	check(csrc:find('"|d:" .. doctrine', 1, true) ~= nil, "taste: a doctrine with a taste learns in its own purchase context")
	check(csrc:find('live >= 1 and Quota.HoldForSquads', 1, true) ~= nil, "production: an infantry want never leaves a base with no vehicle at all")
end
