-- What an act is worth to one man (lua/tw/sv_choose.lua): four terms on TW.Place.Sum, enemy aim spoiled by the fire he
-- feels (heat module's own Spread), one window for what a man does and what is done to him. Small built worlds, real
-- sv_choose.lua and the real heat module (so the numbers are the game's).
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
	local c, h = TW.Choose, TW.Infantry.Heat
	local realSpread = h.Spread

	local rifle = { Rate = 4, Spread = 0.03, Damage = 12 }
	local mg = { Rate = 10, Spread = 0.03, Damage = 15 }
	local body = { W = 26, H = 72 }
	local horizon = 8 -- s looked ahead
	local function Man(at) return { At = at, Speed = 200, HP = 100, W = 50, SelfRegard = 1.5, Size = body, Item = rifle } end
	local function Mate(at) return { At = at, HP = 100, W = 50, Size = body, Item = rifle } end
	local function Gun(at, facing)
		return { Belief = { P = { [at] = 1 } }, Item = mg, Size = { W = 26, H = 30 }, HP = 100, W = 50, Facing = facing, Look = 0.5, Arc = 30, Turn = 90 }
	end
	local function World(xy, open)
		local w = { X = {}, Y = {}, Z = {} }
		for i, p in ipairs(xy) do w.X[i], w.Y[i], w.Z[i] = p[1], p[2], 0 end
		w.Exposed = function(from, at) return open[from] and open[from][at] or 0 end
		return w
	end
	local function Dir(a, b) local dx, dy = b[1] - a[1], b[2] - a[2] local l = math.sqrt(dx * dx + dy * dy) return { x = dx / l, y = dy / l } end

	-- A street the gun watches. Cells: 1 cover, 2 mid-street, 3 cover across (worth a little), 4 the gun, 5 a mate's firing spot.
	local xy = { { 0, -150 }, { 0, 0 }, { 0, 150 }, { 1200, 0 }, { 700, 700 } }
	local street = World(xy, { [4] = { [2] = 1, [5] = 0.5 }, [5] = { [4] = 0.5 }, [2] = { [4] = 1 } })
	street.Place = nil
	local stay, cross = { To = 1, Path = { 1 } }, { To = 3, Path = { 2, 3 } }
	local function Cross(fire)
		local man = Man(1)
		man.Mates = { Mate(5) }
		street.Fire = function() return fire end
		return c.Value(street, man, cross, { Gun(4, Dir(xy[4], xy[5])) }, horizon)
	end
	-- The far side's worth is not picked: it is what the crossing's own expected harm costs him with no fire on the gunner
	-- (selfRegard * his worth * the chance he dies on the way and there), per look-ahead second held, so the crossing is
	-- exactly worth its price before rounds land and cheaper after.
	local _, harm0 = Cross(0)
	street.Place = { [3] = 1.5 * 50 * (1 - math.exp(-harm0)) * horizon / ((horizon - 300 / 200) + horizon) }
	local before, harmBefore = Cross(0)
	local after, harmAfter = Cross(h.PIN)
	print(string.format("     crossing under the gun: value %.2f (harm %.3f) with no fire on it, %.2f (harm %.3f) once rounds landed",
		before, harmBefore, after, harmAfter))
	check(after > before and harmAfter < harmBefore, "choose: the same crossing scores better once the rounds have landed on the gunner (MIND-AIM)")
	local man = Man(1)
	man.Mates = { Mate(5) }
	street.Fire = function() return 0 end
	local stays = c.Value(street, man, stay, { Gun(4, Dir(xy[4], xy[5])) }, horizon)
	print(string.format("     staying put: %.2f", stays))
	check(before <= stays + 1e-6 and after > stays, "choose: no wait rule: crossing is no better than staying until the rounds land, then it is")

	h.Spread = function() return 1 end -- take the fact away: a shaken shooter aims as a calm one
	local flatBefore, flatAfter = Cross(0), Cross(h.PIN)
	h.Spread = realSpread
	check(math.abs(flatBefore - flatAfter) < 1e-9, "choose: with the spread fact forced to 1 the difference disappears")

	-- A gun behind a front wall. Cells: 1 cover, 2 a near spot square in front, 3 a far flank at the same range from the
	-- gun behind a low wall, 4 the gun, 5-7 mates in front who fire on it.
	local g, a = { 1200, 0 }, math.rad(250)
	local fxy = { { 0, -300 }, { 250, -60 }, { g[1] + 950 * math.cos(a), 950 * math.sin(a) }, g, { 300, 120 }, { 280, 260 }, { 320, -200 } }
	local flankWorld = World(fxy, { [4] = { [2] = 0.5, [3] = 0.2, [5] = 0.5, [6] = 0.5, [7] = 0.5 }, [2] = { [4] = 0.15 }, [3] = { [4] = 1 },
		[5] = { [4] = 0.15 }, [6] = { [4] = 0.15 }, [7] = { [4] = 0.15 } })
	local front, side = { To = 2, Path = { 2 } }, { To = 3, Path = { 3 } }
	local busy = Man(1)
	busy.Mates = { Mate(5), Mate(6), Mate(7) }
	local gun = function() return Gun(4, Dir(g, fxy[5])) end
	local vFront, hFront = c.Value(flankWorld, busy, front, { gun() }, horizon)
	local vSide, hSide = c.Value(flankWorld, busy, side, { gun() }, horizon)
	print(string.format("     gun busy on three mates: near exposed %.2f (harm %.3f), far flank %.2f (harm %.3f)", vFront, hFront, vSide, hSide))
	check(vSide > vFront, "choose: a far flank scores above a near exposed cell while the gun is busy elsewhere (MIND-WINDOW)")
	-- Two-way suppression: our own aim is shaken by the fire his squad feels, as the gunner's is. Against a gun on nobody
	-- else the far flank loses to staying; with the gun busy on three mates (and slow to turn) it beats staying.
	local idle = Man(1)
	idle.Mates = { Mate(1), Mate(1), Mate(1) } -- behind the same cover as he is: the gun has no line to them
	local stayAct = { To = 1, Path = { 1 } }
	local idleSide, idleStay = c.Value(flankWorld, idle, side, { gun() }, horizon), c.Value(flankWorld, idle, stayAct, { gun() }, horizon)
	local busySide, busyStay = vSide, c.Value(flankWorld, busy, stayAct, { gun() }, horizon)
	h.Spread = function() return 1 end
	local calmIdleSide = c.Value(flankWorld, idle, side, { gun() }, horizon)
	h.Spread = realSpread
	print(string.format("     far flank against: idle gun %.2f (stay %.2f; %.2f if nobody's aim shook), busy gun %.2f (stay %.2f)",
		idleSide, idleStay, calmIdleSide, busySide, busyStay))
	check(idleSide < idleStay and busySide > busyStay, "choose: the flank loses against an idle gun and wins against one busy on mates")
	check(calmIdleSide ~= idleSide, "choose: with the spread fact forced to 1 the flank value changes (our own aim shakes too)")

	-- the window is the same both ways: a man's rounds from where he ends count over the time he is there plus a look-ahead
	-- (what is done to him counts over the same), so a cell the gunner cannot touch pays exactly its rounds over that window
	local quiet = World({ { 0, 0 }, { 400, 0 }, { 1000, 0 } }, { [2] = { [3] = 1 } })
	local walk = { To = 2, Path = { 2 } }
	local v = c.Value(quiet, Man(1), walk, { Gun(3, { x = -1, y = 0 }) }, horizon)
	local window = horizon - 400 / 200 + horizon
	local below = TW.Predict.Below
	local reach = 600 * rifle.Spread
	local gw, gh = 26 * 0.5 / reach, 30 * 0.5 / reach -- the gunner's body is 26 x 30
	local rate = rifle.Rate * (below(gw) - below(-gw)) * (below(gh) - below(-gh)) * rifle.Damage / 100
	check(math.abs(v - 50 * (1 - math.exp(-rate * window))) < 1e-9, "choose: gain counts over left + horizon, the same window harm does (MIND-WINDOW)")

	-- Follow-up positions: mates not yet placed stand where the squad's last plan puts them, so a man whose mates are all
	-- out of the gun's sight is the only body it can reach. Cells: 1 the man in the open, 2 behind a wall, 3 the gun, 4 the
	-- mates' follow-up cells (the gun sees nothing there).
	local last = World({ { 0, 0 }, { 0, 150 }, { 1000, 0 }, { -300, 0 } }, { [3] = { [1] = 1 }, [1] = { [3] = 1 } })
	local lastMan = Man(1)
	lastMan.Mates = { Mate(4), Mate(4), Mate(4) }
	local lastGun = Gun(3, Dir({ 1000, 0 }, { 0, 0 }))
	local vStay = c.Value(last, lastMan, { To = 1, Path = { 1 } }, { lastGun }, horizon)
	local vHide = c.Value(last, lastMan, { To = 2, Path = { 2 } }, { lastGun }, horizon)
	print(string.format("     last man, mates' follow-ups out of sight: stay %.2f, hide %.2f", vStay, vHide))
	check(vHide > vStay, "choose: with every mate's follow-up out of the gun's sight, hiding beats staying for the last man")

	-- Four terms: value = Sum(gain, harmW, regard, place, knowing); an empty street leaves place and knowing only.
	local empty = { X = { 0, 200 }, Y = { 0, 0 }, Z = { 0, 0 }, Exposed = function() return 0 end, Place = { [2] = 10 } }
	local walker = Man(1)
	local v = c.Value(empty, walker, { To = 2, Path = { 2 }, Info = 7 }, {}, horizon)
	local window = (horizon - 200 / walker.Speed) + horizon -- there from arrival to two look-aheads from now
	check(math.abs(v - (10 * window / horizon + 7)) < 1e-9, "choose: with no enemy the value is place over the same window as gain and harm, plus knowing, nothing else (MIND-SUM)")
	check(math.abs(v - (10 * (window - horizon) / horizon + 7)) > 1, "choose: the place term is not scaled by what is left of one look-ahead (the old scaling fails)")
	local calls
	local sum = TW.Place.Sum
	TW.Place.Sum = function(...) calls = { n = select("#", ...), ... } return sum(...) end
	local mm = Man(1)
	mm.Mates = { Mate(5) }
	street.Fire = function() return 0 end
	local value = c.Value(street, mm, cross, { Gun(4, Dir(xy[4], xy[5])) }, horizon)
	TW.Place.Sum = sum
	check(calls and calls.n == 5 and calls[3] == mm.SelfRegard and value == sum(unpack(calls, 1, 5)),
		"choose: the value is exactly TW.Place.Sum(hurtW, harmW, selfRegard, place, knowing) (MIND-SUM)")
	check(calls and calls[2] > 0, "choose: harmW sums the squad's worth (man and mates), not only his own")

	-- A mate down in a watched street (BUILD_PLAN situation 4). His death is harm in the sum, avoided only by a man who reaches
	-- him in time and lives; a mate fire on the gun makes the way cheap, and two men are not sent to one. Cells: 1 and 2
	-- cover, 3 where he lies, 4 the gun, 5 a mate's firing spot.
	local rxy = { { 0, -300 }, { 60, -300 }, { 0, 0 }, { 1200, 0 }, { 700, 700 } }
	local function Down(left) return { At = 3, W = 50, HP = 30, Size = body, Item = rifle, Down = { Left = left, Kneel = 5 } } end
	local function Street(seen)
		local w = World(rxy, { [4] = { [3] = seen }, [3] = {}, [5] = { [4] = 0.5 }, [4.5] = {} })
		w.Exposed = function(from, at)
			if from == 4 then return at == 3 and seen or at == 5 and 0.5 or 0 end
			if from == 5 and at == 4 then return 0.5 end
			if from == 3 and at == 4 then return seen * 0.5 end
			return 0
		end
		return w
	end
	local goTo, here = { To = 3, Path = { 3 }, Stay = 5 }, { To = 1, Path = { 1 } }
	local function Rescuer(left, covered, seen)
		local w = Street(seen)
		w.Fire = function() return covered and h.PIN or 0 end
		local man = Man(1)
		man.Mates = { Down(left) }
		if covered then man.Mates[2] = Mate(5) end
		local g = Gun(4, Dir(rxy[4], rxy[5]))
		local go, harm = c.Value(w, man, goTo, { g }, horizon)
		return go, c.Value(w, man, here, { g }, horizon), harm
	end
	local goQuiet, stayQuiet = Rescuer(30, false, 0)
	check(goQuiet > stayQuiet + 1.5 * 50 * 0.99, "choose: a mate down unseen by any gun is worth a man's going (his death is harm in the sum)")
	local goWatched, stayWatched, harmWatched = Rescuer(30, false, 1)
	local goCovered, stayCovered, harmCovered = Rescuer(30, true, 1)
	print(string.format("     rescue under a gun: go %.1f stay %.1f (harm %.2f); rounds on the gun: go %.1f stay %.1f (harm %.2f)",
		goWatched, stayWatched, harmWatched, goCovered, stayCovered, harmCovered))
	check(goWatched < stayWatched and goCovered > stayCovered, "choose: the way is too dear until rounds are on the gun, then one goes (the path is made cheap, then one goes)")
	local goLate, stayLate = Rescuer(3, false, 0)
	check(goLate <= stayLate + 1e-9, "choose: a mate who bleeds out before a helper could kneel by him is not worth going to")
	do -- take the fact away: the same mate, standing, is nothing to go to
		local standing = Mate(3)
		local man = Man(1)
		man.Mates = { standing }
		local w = Street(0)
		local g = Gun(4, Dir(rxy[4], rxy[5]))
		check(c.Value(w, man, goTo, { g }, horizon) <= c.Value(w, man, here, { g }, horizon) + 1e-9, "choose: with the mate not down, going to him is worth nothing (the rescue rests on that one fact)")
	end
	do -- what a look finds out is worth only the chance he lives to make it: a walk into a gun's fire is not bought by it
		local function Look(seen, info)
			local man = Man(1)
			local g = Gun(4, Dir(rxy[4], rxy[5]))
			local w = Street(seen)
			return c.Value(w, man, { To = 3, Path = { 3 }, Info = info }, { g }, horizon), c.Value(w, man, here, { g }, horizon)
		end
		local goBare, stayBare = Look(1, 0)
		local info = 2 * (stayBare - goBare) -- twice what the walk costs him: counted whole, it would buy the walk
		local goInfo, stayWatched2 = Look(1, info)
		local quietBare = Look(0, 0)
		local quietInfo = Look(0, info)
		print(string.format("     a look worth %.1f from a gun's sight: go %.1f (without it %.1f), stay %.1f; unseen: %.1f -> %.1f", info, goInfo, goBare, stayWatched2, quietBare, quietInfo))
		check(goInfo < stayWatched2, "choose: a walk into a gun's fire is not made worth it by what he would see there (he does not live to tell it)")
		check(math.abs(quietInfo - quietBare - info) < 1e-9, "choose: the same look from ground no gun sees keeps its whole worth")
	end
	-- two men and one mate down: one goes, not both
	local pair = { Man(1), Man(2), Down(30) }
	local quiet = Street(0)
	local plan = c.Plan(quiet, pair, function(i) return { { To = pair[i].At, Path = { pair[i].At } }, goTo } end, { Gun(4, Dir(rxy[4], rxy[5])) }, horizon, 4)
	local going = 0
	for i = 1, 2 do if plan[i].To == 3 then going = going + 1 end end
	check(going == 1 and plan[3] == nil, "choose: two men with one mate down: exactly one goes (a queue of rescuers is worth nothing)")

	-- cost: per man, one decision over a ten-man squad (nine mates), five acts, two enemies
	local ten = Man(1)
	ten.Mates = {}
	for _ = 1, 9 do ten.Mates[#ten.Mates + 1] = Mate(5) end
	local acts = { stay, cross, front, side, far }
	local t0, n = os.clock(), 50
	for _ = 1, n do c.Best(flankWorld, ten, acts, { gun(), Gun(4, Dir(g, fxy[6])) }, horizon) end
	print(string.format("     cost: %.3f ms per decision (5 acts, 9 mates, 2 enemies)", (os.clock() - t0) / n * 1000))

	for _, name in ipairs(names) do _G[name] = saved[name] end
end
