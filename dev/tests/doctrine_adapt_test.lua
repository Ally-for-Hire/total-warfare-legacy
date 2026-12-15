-- Stroke B (TOTAL_WARFARE.md section 0): a doctrine buys its own army (Mix) and adapts to how the war goes (D.Adapt).
return function(check, root)
	local d, gen = TW.Doctrine, TW.General
	local p = d.Profiles
	local mixed = true
	for _, name in ipairs(d.List) do if type(p[name].Mix) ~= "table" then mixed = false end end
	check(mixed and d.MixOf(nil, "LT") == 1 and d.MixOf(p.standard, "SPG") == 1, "doctrine mix: every profile has one; none or a missing role is 1")
	check(d.MixOf(p.blitz, "LT") > d.MixOf(p.fortress, "LT") and d.MixOf(p.fortress, "SPG") > d.MixOf(p.blitz, "SPG")
		and d.MixOf(p.swarm, "INF") > d.MixOf(p.blitz, "INF") and d.MixOf(p.fortress, "AA") > 1,
		"doctrine mix: blitz wants light vehicles, fortress guns and air defence, swarm infantry")

	-- The general's force pick follows the mix: the same threat, a blitz side picks LT far more often than a fortress side.
	local function Picks(mix)
		local g, lt = gen.New({ Name = "mix" }), 0
		for i = 1, 300 do
			local r = g:Think({ Now = i * 1000, Home = { x = 0, y = 0, z = 0 }, Zones = {}, Units = {}, Threats = {}, Roles = { "LT", "SPG" }, Mix = mix })
			if r.Want == "LT" then lt = lt + 1 end
		end
		return lt
	end
	local blitz, fortress = Picks(p.blitz.Mix), Picks(p.fortress.Mix)
	check(blitz > fortress + 60, "doctrine mix: the general's force follows it (LT picks of 300: blitz " .. blitz .. ", fortress " .. fortress .. ")")
	local f = io.open(root .. "lua/tw/sv_commander.lua", "rb")
	local cmd = f:read("*a") f:close()
	check(cmd:find("(AFFINITY[want][role] or 0.3) * TW.Doctrine.MixOf(profile, role)", 1, true) ~= nil, "doctrine mix: the commander's vehicle pick weighs it too")

	-- Fortune: map lead and exchange, -1..1.
	check(d.Fortune(0.6, 0.2, 0, 0) > 0.9 and d.Fortune(0.1, 0.5, 0, 0) < -0.9 and d.Fortune(0.3, 0.3, 0, 0) == 0,
		"doctrine adapt: the map lead alone reads as fortune")
	check(d.Fortune(0.3, 0.3, 500, 0) > 0.4 and d.Fortune(0.3, 0.3, 0, 500) < -0.4 and math.abs(d.Fortune(0.3, 0.3, 10, 0)) < 0.05,
		"doctrine adapt: a heavy exchange counts, a skirmish barely")

	local function Run(home, fortune, share, reads, memo)
		memo = memo or {}
		local name
		for _ = 1, reads do name = d.Adapt(memo, home, fortune, share) end
		return name, memo
	end
	local one = Run("blitz", -1, 0.3, 1)
	check(one == "blitz", "doctrine adapt: one bad read changes nothing (evidence, not a twitch)")
	local dug, memo = Run("blitz", -0.8, 0.3, 30)
	check(dug == "fortress" and memo.Stance == "dig", "doctrine adapt: a side losing for a while digs in")
	local held = Run("blitz", -0.2, 0.3, 3, memo)
	check(held == "fortress", "doctrine adapt: a slightly better read does not undo it at once (hysteresis)")
	local back = Run("blitz", 0, 0.3, 40, memo)
	check(back == "blitz" and memo.Stance == nil, "doctrine adapt: once its fortunes even out it fights its own way again")
	check(Run("standard", -1, 0.05, 40) == "guerrilla", "doctrine adapt: a collapsing side with almost no ground scatters to raid")
	check(Run("fortress", 0.9, 0.6, 30) == "blitz", "doctrine adapt: a winning side presses its advantage")
	check(Run("swarm", -1, 0.05, 40) == "swarm" and Run("swarm", 1, 0.9, 40) == "swarm", "doctrine adapt: a swarm never changes")
	local live = {}
	d.Live[live] = { Name = "fortress" }
	check(d.Of(live) == p.fortress, "doctrine adapt: every system reads the adapted doctrine through D.Of")
	d.Live[live] = nil

	local g = gen.New({ Doctrine = "standard" })
	g:SetDoctrine("raider")
	check(g.Doctrine == "raider" and g.Cfg.PressureFrac == gen.Doctrines.raider.PressureFrac, "doctrine adapt: the general can change doctrine mid-war")
	g:SetDoctrine("nonsense")
	check(g.Doctrine == "standard", "doctrine adapt: an unknown general doctrine is standard")
	for stance in pairs(d.STANCE) do if not d.STANCE_TEXT[stance] then check(false, "doctrine adapt: stance " .. stance .. " has a line") end end
	check(d.STANCE_TEXT.home ~= nil, "doctrine adapt: every change is announced")
end
