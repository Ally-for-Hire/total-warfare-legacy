-- One enemy's fire is one stream shared among what he can reach (lua/tw/sv_choose.lua). Small built worlds, the real
-- sv_choose.lua and the real heat module, so the numbers are the game's. Each compared value is printed, so a pass can be
-- read and not only counted.
-- Fixtures are derived, not picked: a place's worth is what the act costs a man who crosses alone (scene 1), and a mate
-- stands where the squad's own plan puts him, found by C.Plan (scene 3).
return function(check, root)
	local names, saved = { "TW", "SERVER", "Vector", "IsValid", "CurTime", "hook", "MASK_SHOT", "util", "timer", "SysTime", "engine", "player" }, {}
	for _, name in ipairs(names) do saved[name] = _G[name] end
	SERVER = true
	TW = { Infantry = {}, Predict = { Below = function(x) if x <= -1 then return 0 elseif x >= 1 then return 1 end
		if x < 0 then return (x + 1) ^ 2 / 2 end return 1 - (1 - x) ^ 2 / 2 end } }
	Vector = function(x, y, z) return { x = x or 0, y = y or 0, z = z or 0 } end
	IsValid = function(e) return e ~= nil end
	CurTime = function() return 0 end
	hook = { Add = function() end, Remove = function() end }
	MASK_SHOT, util, timer, SysTime = 1, { TraceLine = function() end }, { Create = function() end, Remove = function() end }, os.clock
	engine, player = { TickInterval = function() return 1 / 66 end }, { GetHumans = function() return {} end }
	TW.Friendly = function() return false end
	TW.Infantry.Alarm, TW.Infantry.ATVisible = function() end, function() return true end
	for _, f in ipairs({ "sv_cascade", "sv_field", "sv_signal", "sv_infantry_heat", "sv_infantry_hear", "sv_place", "sv_choose" }) do
		dofile(root .. "lua/tw/" .. f .. ".lua")
	end
	local c = TW.Choose

	local rifle = { Rate = 4, Spread = 0.03, Damage = 12 }
	local mg = { Rate = 10, Spread = 0.03, Damage = 15 }
	local body = { W = 26, H = 72 }
	local h = 8 -- s looked ahead
	local function Man(at) return { At = at, Speed = 200, HP = 100, W = 50, SelfRegard = 1.5, Size = body, Item = rifle } end
	local function Mate(at) return { At = at, HP = 100, W = 50, Size = body, Item = rifle } end
	local function Gun(at, facing)
		-- a seated gunner: looks every 0.5 s, his arms reach 30 degrees, his body turns 90 degrees a second (facts of the body)
		return { Belief = { P = { [at] = 1 } }, Item = mg, Size = { W = 26, H = 30 }, HP = 100, W = 50, Facing = facing, Look = 0.5, Arc = 30, Turn = 90 }
	end
	local function World(xy, open)
		local w = { X = {}, Y = {}, Z = {} }
		for i, p in ipairs(xy) do w.X[i], w.Y[i], w.Z[i] = p[1], p[2], 0 end
		w.Exposed = function(from, at) return open[from] and open[from][at] or 0 end
		return w
	end
	local function Dir(a, b) local dx, dy = b[1] - a[1], b[2] - a[2] local l = math.sqrt(dx * dx + dy * dy) return { x = dx / l, y = dy / l } end
	local eps = 1e-9

	do -- 1. A street the gun watches. Cells: 1 cover, 2 mid-street, 3 cover across, 4 the gun, 5 a mate's firing spot, 6 a
		-- hidden spot. The walk 1 -> 2 -> 3 is seen at 2 only. The far side's place value is derived: what the crossing
		-- costs a man who goes alone (regard * worth * the chance he dies on the way and there) per look-ahead second held,
		-- so crossing alone is exactly worth its price and any cheaper crossing is worth taking.
		local xy = { { 0, -150 }, { 0, 0 }, { 0, 150 }, { 1200, 0 }, { 700, 700 }, { -300, -300 } }
		local w = World(xy, { [4] = { [2] = 1, [5] = 0.5 }, [5] = { [4] = 0.5 }, [2] = { [4] = 1 } })
		local stay, cross = { To = 1, Path = { 1 } }, { To = 3, Path = { 2, 3 } }
		local toStreet = Dir(xy[4], xy[2])
		local function Run(mateAt, facing)
			local man = Man(1)
			if mateAt then man.Mates = { Mate(mateAt) } end
			local gun = Gun(4, facing)
			local vCross, harm = c.Value(w, man, cross, { gun }, h)
			local vStay = c.Value(w, man, stay, { gun }, h)
			return harm, vCross, vStay
		end
		local _, harmAlone = c.Value(w, Man(1), cross, { Gun(4, toStreet) }, h)
		local window = (h - 300 / 200) + h
		w.Place = { [3] = 1.5 * 50 * (1 - math.exp(-harmAlone)) * h / window }
		local harm0, c0, s0 = Run(nil, toStreet)
		local harm1, c1, s1 = Run(5, Dir(xy[4], xy[5]))
		local harm2, c2, s2 = Run(6, toStreet)
		print(string.format("     crossing harm: alone %.3f, mate drawing the gun %.3f, mate hidden %.3f", harm0, harm1, harm2))
		print(string.format("     crossing value vs staying: alone %.2f/%.2f, mate drawing %.2f/%.2f, mate hidden %.2f/%.2f", c0, s0, c1, s1, c2, s2))
		check(harm1 < harm0 * 0.75, "share: a mover is exposed less when a mate in the gun's sight draws it")
		check(c0 <= s0 + eps, "share: nothing makes the crossing cheaper, so nobody crosses")
		check(c1 > s1 + 1e-3, "share: the same crossing is taken once a mate draws the gun")
		check(math.abs(harm2 - harm0) < eps and c2 <= s2 + eps, "share: a mate out of the gun's sight changes nothing")
		local away = { x = -toStreet.y, y = toStreet.x }
		local _, facingIt = c.Value(w, Man(1), cross, { Gun(4, toStreet) }, h)
		local _, turned = c.Value(w, Man(1), cross, { Gun(4, away) }, h)
		print(string.format("     crossing harm: gun facing the street %.3f, turned away %.3f", facingIt, turned))
		check(turned < facingIt, "share: a gun turned away is a cheaper crossing (it must turn first)")
	end

	do -- 2. A gun behind a front wall. Cells: 1 cover, 2 a spot square in front (the wall hides most of the gunner), 3 a spot
		-- off to the side at the same range behind a low wall (the gunner's cover does not face it), 4 the gun, 5-7 mates in
		-- front. A side angle pays only while the gun is on others.
		local g = { 1200, 0 }
		local a = math.rad(250)
		local xy = { { 0, -300 }, { 250, -60 }, { g[1] + 950 * math.cos(a), 950 * math.sin(a) }, g, { 300, 120 }, { 280, 260 }, { 320, -200 } }
		local w = World(xy, { [4] = { [2] = 0.5, [3] = 0.2, [5] = 0.5, [6] = 0.5, [7] = 0.5 }, [2] = { [4] = 0.15 }, [3] = { [4] = 1 },
			[5] = { [4] = 0.15 }, [6] = { [4] = 0.15 }, [7] = { [4] = 0.15 } })
		local stay, front, side = { To = 1, Path = { 1 } }, { To = 2, Path = { 2 } }, { To = 3, Path = { 3 } }
		local acts = { stay, front, side }
		local facing = Dir(g, xy[5])
		local busy = Man(1)
		busy.Mates = { Mate(5), Mate(6), Mate(7) }
		local idle = Man(1)
		idle.Mates = { Mate(1), Mate(1), Mate(1) } -- the same mates, behind the same cover as he is
		local vBusy, vIdle = {}, {}
		for k, act in ipairs(acts) do
			vBusy[k] = c.Value(w, busy, act, { Gun(4, facing) }, h)
			vIdle[k] = c.Value(w, idle, act, { Gun(4, facing) }, h)
		end
		print(string.format("     gun on the mates: stay %.1f front %.1f side %.1f; gun idle: stay %.1f front %.1f side %.1f",
			vBusy[1], vBusy[2], vBusy[3], vIdle[1], vIdle[2], vIdle[3]))
		check(c.Best(w, busy, acts, { Gun(4, facing) }, h) == side, "share: with the gun committed to mates, he takes the side angle")
		check(c.Best(w, idle, acts, { Gun(4, facing) }, h) == stay, "share: with the gun on nobody else, the side angle is not worth it")
	end

	do -- 3. Seven men in the open, a gun that sees them all. Cells: 1 the man, 2 behind a wall, 3 the gun, 4-9 his mates. A
		-- mate does not stand where he is now but where the squad's plan puts him (C.Plan: every man in turn picks his best
		-- act against where the others will be, passes repeated until none changes; two such plans are settled and the
		-- squad takes the one worth more, C.Worth), so whether the squad stays and shoots or goes behind the wall is one
		-- outcome for all seven. His share of the stream is a seventh and the rifles' rounds shorten it. Staying is worth
		-- what the gunner's rounds cost the seven (a life matters more to its owner than a kill) against the gunner's
		-- worth; a place worth holding is what makes men pay that, and its worth is derived from the squad's own price.
		local xy = { { 0, 0 }, { 0, 150 }, { 1000, 0 } }
		for k = 1, 6 do xy[3 + k] = { 0, -60 * k } end
		local function Seen(ofGunner)
			local open = { [3] = { [1] = 1 }, [1] = { [3] = ofGunner } }
			for k = 4, 9 do open[3][k], open[k] = 1, { [3] = ofGunner } end
			return World(xy, open)
		end
		local function Men()
			local men = {}
			for k = 1, 7 do men[k] = Man(k == 1 and 1 or 3 + k - 1) end
			return men
		end
		local function Acts(men) return function(i) return { { To = men[i].At, Path = { men[i].At } }, { To = 2, Path = { 2 } } } end end
		local function Pick(w, hp)
			local men, gun = Men(), Gun(3, Dir(xy[3], xy[1]))
			gun.HP = hp
			local plan, settled = c.Plan(w, men, Acts(men), { gun }, h, 6)
			local out = 0
			for i = 1, 7 do if plan[i].To == 2 then out = out + 1 end end
			return plan[1].To, out, settled, plan, men, gun
		end
		local function Stream(w, hp) -- the harm the first man takes if all seven stay, in shares of his health
			local men, gun = Men(), Gun(3, Dir(xy[3], xy[1]))
			gun.HP = hp
			local man = men[1]
			man.Mates = {}
			for k = 2, 7 do man.Mates[k - 1] = Mate(men[k].At) end
			local _, harm = c.Value(w, man, { To = 1, Path = { 1 } }, { gun }, h)
			return harm
		end
		local open, covered, tough = Seen(1), Seen(0.15), Seen(1)
		local h1, h2, h3 = Stream(open, 100), Stream(covered, 100), Stream(tough, 1600)
		local o1, n1, s1, plan1, men1, gun1 = Pick(open, 100)
		local o2, n2, s2 = Pick(covered, 100)
		local o3, n3, s3 = Pick(tough, 1600) -- 1500 of our damage has landed on him and he still fires
		print(string.format("     harm to the first man if seven stay: gunner in the open %.3f, behind his own cover %.3f, still up after 1500 landed %.3f", h1, h2, h3))
		print(string.format("     squad of seven, planned: gunner in the open: man at %d, %d behind the wall; behind his own cover: %d, %d; "
			.. "still up after 1500 landed: %d, %d (settled %s %s %s)", o1, n1, o2, n2, o3, n3, tostring(s1), tostring(s2), tostring(s3)))
		check(h1 < h2 * 0.5 and h1 < h3 * 0.5, "share: a gunner in the open, shot by seven, has a short stream; behind cover or long-lived it is a long one")
		check(o2 == 2 and n2 == 7, "share: the same gun behind its own cover: the squad's plan puts the man behind the wall, and the rest with him")
		check(o3 == 2 and n3 == 7, "share: a gunner who has taken far more than a man's life and still fires: the plan puts the man behind the wall")
		check(s1 and s2 and s3, "share: the squad's plan settles (no act changes on the last pass)")
		-- the opposite: nothing is held here, so the exchange is not worth it; give the cell a worth of twice what staying
		-- costs the squad (per man, per look-ahead second held) and the same squad stays and shoots
		local stay, hide = {}, {}
		for i = 1, 7 do stay[i], hide[i] = { To = men1[i].At, Path = { men1[i].At } }, { To = 2, Path = { 2 } } end
		local worthStay, worthHide = c.Worth(open, men1, stay, { gun1 }, h), c.Worth(open, men1, hide, { gun1 }, h)
		print(string.format("     the squad's worth, gunner in the open: staying %.1f, behind the wall %.1f", worthStay, worthHide))
		check(worthStay < worthHide, "share: with nothing held the exchange costs the squad more than the gunner is worth")
		local window = (h - 0) + h -- no walk: the whole look-ahead and then another
		local held = Seen(1)
		held.Place = {}
		for _, k in ipairs({ 1, 4, 5, 6, 7, 8, 9 }) do held.Place[k] = 2 * (worthHide - worthStay) / 7 * h / window end
		local plan, settled = c.Plan(held, men1, Acts(men1), { gun1 }, h, 6)
		local out = 0
		for i = 1, 7 do if plan[i].To == 2 then out = out + 1 end end
		print(string.format("     the same squad on ground worth twice its price: %d behind the wall (settled %s)", out, tostring(settled)))
		check(out == 0 and settled, "share: on ground worth twice what staying costs the same squad stays and shoots (holding comes out of the sum)")
	end

	do -- 4. Two equal firing spots at a gun; a mate stands in the line from one of them. Cells: 1 cover, 2 behind the mate, 3
		-- the other spot, 4 the gun, 5 the mate. Rounds a mate stands in front of are never fired, so that spot is worth less.
		local xy = { { 0, 0 }, { 0, 100 }, { 0, -100 }, { 1000, 0 }, { 300, 70 } }
		local w = World(xy, { [4] = { [2] = 0.2, [3] = 0.2, [5] = 0.2 }, [2] = { [4] = 0.5 }, [3] = { [4] = 0.5 }, [5] = { [4] = 0.5 } })
		w.Blocked = function(from, to) return from == 2 and to == 4 end
		local man = Man(1)
		man.Mates = { Mate(5) }
		local gun = Gun(4, Dir(xy[4], xy[5]))
		local v2 = c.Value(w, man, { To = 2, Path = { 2 } }, { gun }, h)
		local v3 = c.Value(w, man, { To = 3, Path = { 3 } }, { gun }, h)
		print(string.format("     firing spot behind a mate %.1f, clear firing spot %.1f", v2, v3))
		check(v3 > v2, "share: a spot whose line a mate blocks is worth less than a clear one")
	end

	for _, name in ipairs(names) do _G[name] = saved[name] end
end
