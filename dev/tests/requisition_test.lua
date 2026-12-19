-- Requisition economy: TW runs on ACF AAS's point scale (cap 500, 25 to 50 points a minute, a vehicle costs its ACF cost,
-- everything else is priced against it). Reads the shipped defaults and source, so a drifting number fails here.
return function(check, root)
	local function Read(path) local f = io.open(root .. path, "rb") local s = f and f:read("*a") or "" if f then f:close() end return s end
	local config = Read("lua/tw/sh_config.lua")
	check(config:find('Var("req_cap", 500,', 1, true) ~= nil, "requisition: the bank holds 500 (ACF AAS Max Requisition)")
	check(config:find('Var("req_income", 25,', 1, true) ~= nil, "requisition: base income is 25 a minute (AAS pay at neutral karma)")
	check(Read("lua/tw/sh_broad.lua"):find("req_drop = Round(120 * t, 5)", 1, true) ~= nil,
		"requisition: an assault crate is one pay cycle's worth where drops are on (60 at Living world 50; off by default)")
	check(Read("lua/tw/sv_intel.lua"):find("Intel.TERRITORY_INCOME = 25 / 60", 1, true) ~= nil, "requisition: holding the whole map pays the other 25 a minute (AAS 50 at top karma)")
	local doctrine = Read("lua/tw/sh_doctrine.lua")
	check(doctrine:find("D.START_MAX = 500", 1, true) ~= nil and doctrine:find("= 60, 45, 30", 1, true) ~= nil, "requisition: every side starts on a small purse, so wars open on the cheapest vehicles")
	-- the price of a vehicle is its ACF cost, whole points, never above the bank
	TW.CV = TW.CV or {}
	TW.CV.SupplyCap = { GetFloat = function() return 500 end }
	-- only V.Price is loaded (the whole file reads the library from disk), cut out of the source by its own markers
	local source = Read("lua/tw/sv_vehicles.lua")
	local body = source:match("(function V%.Price%(entry%).-\r?\nend)")
	local v = {}
	local chunk = body and load("local V, TW, math = ...\n" .. body .. "\nreturn V", "V.Price")
	-- the engine's math.Round and math.Clamp, which the headless mocks may not carry
	local mathValue = { Round = function(x) return math.floor(x + 0.5) end, Clamp = function(x, lo, hi) return x < lo and lo or x > hi and hi or x end }
	if chunk then v = chunk(v, TW, mathValue) end
	check(body ~= nil and v.Price ~= nil, "requisition: V.Price is found in sv_vehicles.lua")
	if v.Price then
		check(v.Price({ Profile = { Cost = 81.4 } }) == 81 and v.Price({ MetaCost = 22.48 }) == 22, "requisition: a vehicle costs its ACF cost in whole points")
		check(v.Price({ Profile = { Cost = 4000 } }) == 500 and v.Price({}) == 100 and v.Price({ CostOverride = 33 }) == 33, "requisition: capped at the bank, 100 when unknown, an override wins")
	end
end
