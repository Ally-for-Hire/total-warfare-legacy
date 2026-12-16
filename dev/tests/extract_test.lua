-- Extraction (sv_extract.lua): a zone's kind comes from its ground, a rig is built only on a secure hold, a stage pays
-- while at least half its pieces stand, and each standing stage raises the post's rate. Start supply comes from the
-- doctrine unless the faction sets its own (sh_doctrine.lua D.StartOf).
return function(check, root)
	dofile(root .. "lua/tw/sv_extract.lua")
	local x = TW.Extract
	check(x and x.KindOf and x.Secure and x.StageOf and x.RateOf, "extract: the rules exist")
	if not (x and x.KindOf) then return end

	check(x.KindOf({ Building = true }, 1) == "scrap" and x.KindOf({ Hill = true }, 1) == "quarry", "extract: buildings make a scrap yard, a hill a quarry")
	local seen = {}
	for cell = 1, 9 do seen[x.KindOf({}, cell)] = true end
	check(seen.fuel and seen.scrap and seen.quarry, "extract: plain ground still varies by cell, so a flat map gets every kind")
	check(x.KindOf(nil, 4) == x.KindOf({}, 4), "extract: a cell with no ground facts is plain ground")
	check(x.KindOf({}, 4, true) == "peat" and x.KindOf({ Building = true }, 4, true) == "scrap", "extract: wet ground cuts peat, unless buildings stand there")

	local shacks = x.Spread(12, function() return x.Prefs({ Building = true }, 1, false) end)
	local counted = {}
	for _, kind in ipairs(shacks) do counted[kind] = (counted[kind] or 0) + 1 end
	check(counted.scrap == 4 and counted.fuel == 4 and #shacks == 12, "extract: twelve sites among buildings are not twelve scrap yards: no kind past its share")
	local mixed = x.Spread(3, function(k) return x.Prefs(k == 1 and { Hill = true } or {}, k, k == 2) end)
	check(mixed[1] == "quarry" and mixed[2] == "peat", "extract: a site keeps its ground's own kind while that kind has room")
	local quiet = x.QUIET_S + 1
	check(x.Secure({ Quiet = quiet }), "extract: a quiet, unseen, interior hold is secure")
	local cases = { { { Enemy = 1, Quiet = quiet }, "enemy" }, { { Seen = x.SEEN_MAX + 0.1, Quiet = quiet }, "seen" },
		{ { Loss = x.LOSS_MAX + 0.1, Quiet = quiet }, "loss" }, { { Frontier = true, Quiet = quiet }, "frontier" }, { { Quiet = 1 }, "quiet" } }
	local allRefused = true
	for _, case in ipairs(cases) do
		local ok, key = x.Secure(case[1])
		if ok or key ~= case[2] then allRefused = false end
	end
	check(allRefused, "extract: an enemy at it, fresh sightings, losses, the frontier or too little quiet each refuse, and say which")

	local up = function(e) return e == true end
	local zone = { Kind = "fuel", Pieces = { {}, {}, {} }, Room = { {}, {}, {} } }
	check(x.StageOf(zone, up) == 0, "extract: no pieces, no stage")
	local n1 = #x.KINDS.fuel.Stages[1]
	for k = 1, math.ceil(n1 / 2) do zone.Pieces[1][k] = true end
	check(x.StageOf(zone, up) == 1, "extract: half a stage's pieces standing keeps it paying")
	zone.Pieces[1] = { true }
	check(x.StageOf(zone, up) == 0, "extract: under half standing, the stage stops paying")
	for k = 1, n1 do zone.Pieces[1][k] = true end
	for k = 1, #x.KINDS.fuel.Stages[3] do zone.Pieces[3][k] = true end
	check(x.StageOf(zone, up) == 1, "extract: a stage counts only on the stages below it")
	for k = 1, #x.KINDS.fuel.Stages[2] do zone.Room[2][k] = false end
	check(x.StageOf(zone, up) == 1, "extract: a stage with no room anywhere stops the climb, it is not skipped as built")

	check(x.RateOf(0, "fuel", 1) < x.RateOf(1, "fuel", 1) and x.RateOf(1, "fuel", 1) < x.RateOf(3, "fuel", 1), "extract: each standing stage pays more")
	check(math.abs(x.RateOf(2, "scrap", 2) - 2 * x.RateOf(2, "scrap", 1)) < 1e-9, "extract: the side's supply rate (Adjust) scales the rig")
	local models = true
	for _, kind in pairs(x.KINDS) do for _, stage in ipairs(kind.Stages) do for _, piece in ipairs(stage) do
		if not piece.Model:match("^models/[%w_/]+%.mdl$") then models = false end end end end
	check(models, "extract: every rig piece names a model path")

	-- Upkeep (sv_intel.lua TW.BaseUpkeep): the army eats, so a fielded side spends its income keeping it.
	if TW.BaseUpkeep then
		local saved = { Units = TW.Units, Vehicles = TW.Vehicles, Infantry = TW.Infantry, Expand = TW.Expand }
		local side, other = {}, {}
		TW.Units = { ForBase = function(b) return b == side and { { Entry = { P = 1000 } }, { Entry = { P = 500 } } } or {} end }
		TW.Vehicles = { Price = function(entry) return entry.P end }
		local man, beast = { Valid = true }, { Valid = true, Arch = "zombie" }
		TW.Infantry = { Squads = { { Base = side, Members = { man, man, beast } }, { Base = other, Members = { man } } } }
		TW.Expand = { Posts = { { Owner = side }, { Owner = other } } }
		local intel = TW.Intel
		local want = 1500 * intel.UPKEEP_VEHICLE + 2 * intel.UPKEEP_SOLDIER + intel.UPKEEP_CREATURE + intel.UPKEEP_POST
		local got = TW.BaseUpkeep(side)
		TW.Units, TW.Vehicles, TW.Infantry, TW.Expand = saved.Units, saved.Vehicles, saved.Infantry, saved.Expand
		check(math.abs(got - want) < 1e-9, "upkeep: a side pays for its own vehicles (by price), soldiers, creatures and posts, not another's")
	end

	local d = TW.Doctrine
	if d and d.StartOf then
		local savedF = TW.FactionData
		local side = { GetFactionName = function() return "F" end }
		TW.FactionData = { ByName = function() return { Doctrine = "fortress" } end }
		local fortress = d.StartOf(side)
		TW.FactionData = { ByName = function() return { Doctrine = "swarm" } end }
		local swarm = d.StartOf(side)
		TW.FactionData = { ByName = function() return { Doctrine = "swarm", StartSupply = 999999 } end }
		local own = d.StartOf(side)
		TW.FactionData = savedF
		check(fortress == d.Profiles.fortress.Start and swarm == d.Profiles.swarm.Start and fortress > swarm, "extract: start supply follows the doctrine")
		check(own == d.START_MAX, "extract: a faction's own start supply is used and bounded")
	end
end
