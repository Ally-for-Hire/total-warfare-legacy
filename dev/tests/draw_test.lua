-- What a thrown-in side is made of (sv_draw.lua): its draw, its men, and what each source and nature does.
return function(check, root)
	local keys = { "Draw", "Vehicles", "Quota", "Infantry", "Units", "Siege", "Sectors", "PlayerBase", "Every", "Signal", "ActiveBases", "NearestEnemyBase" }
	local saved, savedPlayer, savedHook = {}, player, hook
	for _, key in ipairs(keys) do saved[key] = TW[key] end
	TW.Draw, TW.Every, player = nil, nil, { GetHumans = function() return {} end } -- no TW.Every: the rules alone, no timers
	dofile(root .. "lua/tw/sv_draw.lua")
	local D = TW.Draw
	local units, hold, share = {}, 100, 0
	TW.Infantry = { Squads = {} }
	TW.Units = { ForBase = function() return units end }
	TW.Siege = { HOLD_MAX = 100, Hold = function() return hold end }
	TW.Sectors = { Share = function() return share end }
	TW.PlayerBase = function() return nil end

	-- The draw.
	local seen, count, usual = {}, 0, 0
	for _ = 1, 20000 do -- the rarest of them comes once in 640
		local draw = D.Pick("zombies", "canister", {})
		local key = draw.Come .. draw.Men .. draw.Nature
		if not seen[key] then seen[key], count = true, count + 1 end
		if draw.Come == "canister" then usual = usual + 1 end
	end
	check(count == 80, "draw: any side can be any of the 80 (" .. count .. " seen)")
	check(usual > 11500 and usual < 12500, "draw: and leans toward its usual (" .. usual .. " of 20000)")
	local draw = D.Pick("zombies", "canister", { Come = "march", Men = "any", Nature = "nonsense", Length = "for ever" })
	check(draw.Come == "march" and D.Parts.Men[draw.Men] and D.Parts.Nature[draw.Nature] and draw.Length == "quick", "draw: what is picked stays, anything unknown is drawn")
	local plain, rich = { Come = "march", Men = "brought", Nature = "stubborn" }, { Come = "march", Men = "dead", Nature = "stubborn" }
	check(D.Size(plain, 1, 40) > D.Size(rich, 1, 40) and D.Size(plain, 2, 40) > 1.9 * D.Size(plain, 1, 40), "draw: a stronger part costs men, a horde has more")

	check(D.Tough({}) == 1 and D.Tough({ TW_Draw = { Length = "quick" } }) == 1 and D.Tough({ TW_Draw = { Length = "long" } }) > 1, "draw: a side meant to last digs in")

	local function Side(parts)
		local base = { Valid = true, TW_Preset = {}, TWState = { Deployed = true } }
		TW.Infantry.Squads = {}
		D.Begin(base, { Come = "march", Men = parts.Men or "brought", Nature = parts.Nature or "thieves", Length = parts.Length or "quick" }, 40, 0)
		return base
	end
	local function Squad(base, x, men)
		local squad = { Base = base, Members = {} }
		for i = 1, men or 2 do squad.Members[i] = { Valid = true, GetPos = function() return Vector(x, 0, 0) end } end
		TW.Infantry.Squads[#TW.Infantry.Squads + 1] = squad
	end

	-- The men.
	local base = Side({})
	D.Take(base, 4)
	D.Take(base, -1)
	check(D.Left(base) == 37 and D.Left({}) == nil and base.TW_Preset.Thieves == true, "draw: a man raised is one less, one sent home is back; other bases have no count")
	base = Side({ Men = "dead" })
	for _ = 1, 500 do D.Give(base, 0.5) end
	check(D.Left(base) == 60, "draw: in a quick war a source runs dry (" .. D.Left(base) .. ")")
	base = Side({ Men = "dead", Length = "long" })
	for _ = 1, 500 do D.Give(base, 0.5) end
	check(D.Left(base) == 80, "draw: in a long one it gives twice as much (" .. D.Left(base) .. ")")
	base = Side({ Men = "dead", Length = "endless" })
	for _ = 1, 500 do D.Give(base, 0.5) end
	check(D.Left(base) == 290, "draw: in an endless one it never does")

	-- Few good men or many poor ones.
	TW.Infantry.KindFor = function(side) return side.Kind end
	local few, many = D.Force("combine", 1, {}, "quick"), D.Force("zombies", 1.5, {}, "quick")
	check(few < 1 and many > 1 and D.Force("strangers", 1.5, {}, "quick") == 1.5, "draw: a kind brings its own number of men, an unknown one its SquadMult")
	local more, fewer = D.Force("zombies", 1.5, { { Kind = "combine" } }, "quick") / many, D.Force("combine", 1, { { Kind = "zombies" } }, "quick") / few
	check(more > 1 and math.abs(more * fewer - 1) < 1e-9, "draw: whoever comes second brings what that foe takes")
	TW.Vehicles, TW.Quota = { Library = { truck = {} } }, { NoVehicles = function() return false end }
	local armed = D.Force("zombies", 1.5, { { Kind = "combine" } }, "quick") / many
	local kin = D.Force("zombies", 1.5, { { Kind = "antlions" } }, "quick")
	check(armed > more, "draw: a horde brings more to a foe with vehicles")
	TW.Quota.NoVehicles = function() return true end
	check(D.Force("zombies", 1.5, { { Kind = "combine" } }, "quick") / many == more, "draw: and no more where none are fielded")
	check(D.Force("zombies", 1.5, { { Kind = "antlions" } }, "quick") == kin, "draw: nor to another horde, which has none either")
	base, share = Side({ Men = "ground", Length = "long" }), 0.5
	base.TW_Draw.Rate = 2
	Squad(base, 0)
	for now = 2, 62, 2 do D.Step(base, now, 2) end
	check(D.Left(base) == 50, "draw: a source gives twice the men to a side whose men are worth half (" .. D.Left(base) .. ")")
	share = 0

	-- Thin and wide.
	local function Gained(at)
		local side = Side({ Men = "wide", Length = "endless" })
		for _, x in ipairs(at) do Squad(side, x) end
		for now = 2, 240, 2 do D.Step(side, now, 2) end
		return D.Left(side) - 40
	end
	local crowd, wide = Gained({ 0, 100, 200, 300, 400 }), Gained({ 0, 2000, 4000, 6000, 8000 })
	check(crowd == 0 and wide >= 47 and wide <= 48, "draw: spread over five corners it gets men, in one crowd none (" .. wide .. ", " .. crowd .. ")")
	base = Side({ Men = "wide" })
	check(D.Cap(base, 3, 4) == 6 and D.Cap({}, 3, 4) == 3 and D.Cap(base, 0, 4) == 0, "draw: it goes in pairs, twice as many of them")
	base, share = Side({ Men = "ground", Length = "long" }), 0.5
	Squad(base, 0)
	for now = 2, 62, 2 do D.Step(base, now, 2) end
	check(D.Left(base) == 45, "draw: half the map's ground is five men a minute (" .. D.Left(base) .. ")")

	-- Hoards.
	base = Side({ Nature = "hoards" })
	Squad(base, 0)
	D.Step(base, 10, 2)
	check(D.Cap(base, 3, 4) == 1, "draw: a hoarding side keeps one squad out")
	hold = 99
	D.Step(base, 12, 2)
	check(D.Cap(base, 3, 4) == 6 and base.TWState.Deployed == nil, "draw: once its base is hit everybody comes")
	hold = 100

	-- Splits, spent, empty.
	base = Side({ Nature = "splits" })
	local splits = 0
	D.Splinter = function() splits = splits + 1 end
	D.Take(base, 19)
	D.Step(base, 2, 2)
	check(splits == 0 and D.Spent(base) == 19 / 40, "draw: it holds together while more than half are left")
	D.Take(base, 1)
	D.Step(base, 4, 2)
	D.Step(base, 6, 2)
	check(splits == 1, "draw: then it splits, once")
	D.Take(base, 40)
	check(D.Step(base, 8, 2) == true, "draw: nobody left")
	units = { { Alive = true } }
	check(D.Step(base, 10, 2) == false, "draw: a crew is somebody")
	units = {}
	player.GetHumans = function() return { {} } end
	TW.PlayerBase = function() return base end
	check(D.Step(base, 12, 2) == false, "draw: so is a player on its side")

	-- The war is won.
	base = Side({ Nature = "splits" })
	D.Take(base, 35)
	D.Step(base, 2, 2)
	Squad(base, 0)
	splits = 0
	D.Rest(base, 100)
	D.Rest({}, 100)
	check(D.Left(base) == 38 and D.Spent(base) == 0, "draw: a side that has won stands at full strength again (" .. D.Left(base) .. " to come)")
	D.Take(base, 38)
	D.Step(base, 102, 2)
	check(splits == 1, "draw: and is what it was: it can split again")

	-- Peace: the timer's pass over a side alone on the map, then with an enemy.
	local pass, foe
	TW.Every, TW.Signal, hook = function(_, _, fn) pass = fn end, nil, { Add = function() end }
	dofile(root .. "lua/tw/sv_draw.lua")
	base, share = Side({ Men = "ground" }), 1
	base.GetPos = function() return Vector() end
	TW.ActiveBases, TW.NearestEnemyBase, TW.Siege.Standing = function() return { base } end, function() return foe end, function() return true end
	for now = 2, 60, 2 do pass(now) end
	check(D.Left(base) == 40, "draw: with nobody to fight a source gives nothing (" .. D.Left(base) .. ")")
	foe = { Valid = true }
	for now = 62, 120, 2 do pass(now) end
	check(D.Left(base) > 45, "draw: in a war it does (" .. D.Left(base) .. ")")

	for _, key in ipairs(keys) do TW[key] = saved[key] end
	player, hook = savedPlayer, savedHook
end
