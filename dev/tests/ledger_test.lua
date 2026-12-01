-- The equipment ledger (sv_ledger.lua): cost exchange, evidence-weighted prices that settle, an overpowered unit pricing
-- itself up, ranking with confidence, persistence that distrusts its file and fades old results.
return function(check, root)
	local saved = { Ledger = TW.Ledger, hook = hook, timer = timer, file = file, util = util, game = game, IsValid = IsValid, FF = TW.FarFight, Legion = TW.Legion }
	hook = { Add = function() end, Run = function() end }
	timer = nil
	game = { GetMap = function() return "gm_test" end }
	TW.Ledger = nil
	dofile(root .. "lua/tw/sv_ledger.lua")
	local ledger = TW.Ledger

	check(ledger.Exchange("x:never") == 1 and ledger.Mult("x:never") == 1 and ledger.Price("x:never", 40) == 40, "ledger: an unknown entry starts at the caller's price and a neutral exchange")

	-- a few results barely move a price (decaying confidence), many results move it a lot
	ledger.Fielded("a:one")
	ledger.Died("b:foe", 400, "a:one")
	local early = ledger.Mult("a:one")
	check(early > 1 and early < 1.15, "ledger: one fielded unit and one kill move the price only a little (" .. string.format("%.3f", early) .. ")")

	-- two fixed true strengths, many simulated fights: the strong entry's price rises, the weak one's falls, and both settle
	ledger.Rec = {}
	local prices = {}
	for round = 1, 400 do
		ledger.Fielded("t:strong") ledger.Fielded("t:weak")
		-- the strong unit kills three weak-unit-values for every one it loses
		for _ = 1, 3 do ledger.Died("t:weak", 40, "t:strong") end
		ledger.Died("t:strong", 40, "t:weak")
		if round % 100 == 0 then prices[#prices + 1] = { ledger.Price("t:strong", 40), ledger.Price("t:weak", 40) } end
	end
	check(prices[4][1] > 40 and prices[4][2] < 40 and ledger.Rank()[1].Key == "t:strong", "ledger: the stronger design earns a higher price and ranks first, the weaker a lower one")
	check(prices[4][1] <= 40 * ledger.MAX_MULT and prices[4][2] >= math.floor(40 * ledger.MIN_MULT), "ledger: prices stay inside their bounds")
	check(math.abs(prices[4][1] - prices[3][1]) <= 1 and math.abs(prices[4][2] - prices[3][2]) <= 1, "ledger: with fixed true strengths the prices settle (no oscillation)")

	-- an overpowered entry prices itself out: kills far above its losses push its price to the ceiling, never past it
	ledger.Rec = {}
	for _ = 1, 200 do ledger.Fielded("o:op") ledger.Died("v:victim", 100, "o:op") end
	check(ledger.Price("o:op", 40) >= 40 * 1.8 and ledger.Price("o:op", 40) <= 40 * ledger.MAX_MULT, "ledger: an overpowered unit prices itself up toward the ceiling")

	-- per-map records
	check(ledger.Get("o:op").Maps.gm_test.Kills == 200, "ledger: results are kept per map as well as overall")

	-- persistence distrusts its file
	local disk = {}
	file = { CreateDir = function() end, Write = function(path, data) disk[path] = data end, Exists = function(path) return disk[path] ~= nil end, Read = function(path) return disk[path] end }
	local jsons = {}
	util = { TableToJSON = function(t) jsons[#jsons + 1] = t return "J" .. #jsons end, JSONToTable = function(text) return jsons[tonumber(text:match("^J(%d+)$"))] end }
	ledger.Rec = { ["k:a"] = { Fielded = 10, Lost = 4, LostValue = 100, Kills = 8, KillValue = 400, Maps = { m = { Fielded = 10, Lost = 4, LostValue = 100, Kills = 8, KillValue = 400 } } } }
	check(ledger.Save() == true, "ledger: saves")
	ledger.Rec = {}
	check(ledger.Load() == 1 and ledger.Rec["k:a"].Fielded < 10 and ledger.Rec["k:a"].Fielded > 9, "ledger: loads and fades old results a little")
	jsons[#jsons + 1] = { ["bad:key"] = { Fielded = -5, Kills = "lots", LostValue = 1e12, Maps = "x" }, [123] = {}, ok = "nope" }
	disk[ledger.PATH] = "J" .. #jsons
	ledger.Rec = {}
	local n = ledger.Load()
	local bad = ledger.Rec["bad:key"]
	check(n == 1 and bad and bad.Fielded == 0 and bad.Kills == 0 and bad.LostValue == 0, "ledger: a hostile file's negative, huge or non-numeric values are zeroed and odd keys dropped")

	TW.Ledger, hook, timer, file, util, game, IsValid, TW.FarFight, TW.Legion = saved.Ledger, saved.hook, saved.timer, saved.file, saved.util, saved.game, saved.IsValid, saved.FF, saved.Legion
end
