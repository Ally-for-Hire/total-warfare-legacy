-- The squad mind (lua/tw/sv_mind.lua) headless, on a fake engine: flat ground, walls as boxes, men as tables. It runs the
-- module's own Think hook, so sensing, belief, planning and orders are the real code; only traces and entities are faked.
-- Situations: 1 a gun opens on men in the open near a wall (some go behind it), 4 a mate down (exactly one goes), 5 a shot
-- heard from out of sight (the doubt spreads, men go to look, ground seen empty is cleared, nothing is forgotten by a clock).
return function(check, root)
	local names = { "TW", "SERVER", "Vector", "IsValid", "CurTime", "hook", "MASK_SHOT", "MASK_NPCSOLID", "util", "timer", "SysTime", "engine", "player",
		"CreateConVar", "FCVAR_ARCHIVE", "D_HT", "ErrorNoHaltWithStack", "ErrorNoHalt", "ents", "concommand" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = _G[name] end
	local now, hooks, errors, walls = 0, {}, {}, {}
	SERVER, MASK_SHOT, MASK_NPCSOLID, FCVAR_ARCHIVE, D_HT = true, 1, 2, 1, 1
	local vValue = {}
	vValue.__index = vValue
	local function Vec(x, y, z) if type(x) == "table" then return setmetatable({ x = x.x, y = x.y, z = x.z }, vValue) end return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vValue) end
	vValue.__add = function(a, b) return Vec(a.x + b.x, a.y + b.y, a.z + b.z) end
	vValue.__sub = function(a, b) return Vec(a.x - b.x, a.y - b.y, a.z - b.z) end
	vValue.__mul = function(a, b) if type(a) == "number" then a, b = b, a end return Vec(a.x * b, a.y * b, a.z * b) end
	function vValue:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
	function vValue:LengthSqr() return self:Dot(self) end
	function vValue:DistToSqr(o) return (self - o):LengthSqr() end
	function vValue:Distance(o) return math.sqrt(self:DistToSqr(o)) end
	function vValue:GetNormalized() local l = math.sqrt(self:LengthSqr()) return Vec(self.x / l, self.y / l, self.z / l) end
	Vector = Vec
	local null = { __newindex = function() error("tried to use a NULL entity") end }
	IsValid = function(e) return e ~= nil and getmetatable(e) ~= null end
	CurTime = function() return now end
	SysTime = os.clock
	hook = { Add = function(event, id, f) hooks[event] = hooks[event] or {} hooks[event][id] = f end, Remove = function() end }
	local timers = {}
	timer, engine, player = { Create = function(id, every, _, f) timers[id] = { Every = every, F = f, At = 0 } end, Remove = function() end }, { TickInterval = function() return 1 / 66 end }, { GetHumans = function() return {} end }
	ErrorNoHaltWithStack = function(text) errors[#errors + 1] = text end
	local lying = {} -- [class] = the entities of it on the map
	ents, concommand = { FindByClass = function(class) return lying[class] or {} end }, { Add = function() end }
	-- a wall blocks a segment that crosses its box (every wall is taller than a man); a hull is a segment fattened by 16
	local function Blocked(a, b, fat)
		for _, w in ipairs(walls) do
			local t0, t1 = 0, 1
			local ok = true
			for _, axis in ipairs({ "x", "y" }) do
				local d, lo, hi = b[axis] - a[axis], w[axis .. "0"] - fat, w[axis .. "1"] + fat
				if math.abs(d) < 1e-9 then
					if a[axis] < lo or a[axis] > hi then ok = false end
				else
					local u, v = (lo - a[axis]) / d, (hi - a[axis]) / d
					if u > v then u, v = v, u end
					t0, t1 = math.max(t0, u), math.min(t1, v)
					if t0 > t1 then ok = false end
				end
			end
			if ok then return true end
		end
		return false
	end
	local floors = {} -- a raised floor: { x0, x1, y0, y1, top }; a straight-down trace over it lands on its top
	local traces, ceiling = 0, math.huge -- a hook call that spends more traces than `ceiling` is a runaway: it is stopped by an error
	local function Count()
		traces = traces + 1
		if traces > ceiling then error("runaway: more than " .. ceiling .. " traces in one hook call") end
	end
	util = {
		TraceLine = function(tr)
			Count()
			local out = tr.output
			out.Hit, out.StartSolid, out.HitPos = false, false, nil
			local a, b = tr.start, tr.endpos
			local top = 0
			for _, f in ipairs(floors) do
				if a.x >= f.x0 and a.x <= f.x1 and a.y >= f.y0 and a.y <= f.y1 and a.z > f.top and f.top > top then top = f.top end
			end
			if b.z < top and a.z > top then -- the ground: a plane at z 0, or the top of a raised floor
				local k = (a.z - top) / (a.z - b.z)
				out.Hit, out.HitPos = true, Vec(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, top)
			elseif Blocked(a, b, 0) then
				out.Hit = true
			end
		end,
		TraceHull = function(tr) Count() tr.output.Hit = Blocked(tr.start, tr.endpos, 16) end,
	}
	TW = { Infantry = {}, Predict = { Below = function(x) if x <= -1 then return 0 elseif x >= 1 then return 1 end
		if x < 0 then return (x + 1) ^ 2 / 2 end return 1 - (1 - x) ^ 2 / 2 end }, Friendly = function() return false end }
	local base = { GetFactionName = function() return "side" end } -- a squad's base: the side its place value is read under
	TW.Infantry.Alarm, TW.Infantry.ATVisible = function() end, function() return true end
	local traceLevel = 0
	TW.CV = { Mind = { GetInt = function() return 2 end }, MindTrace = { GetInt = function() return traceLevel end } }
	for _, f in ipairs({ "sv_cascade", "sv_field", "sv_signal", "sv_infantry_heat", "sv_infantry_hear", "sv_infantry_nerve", "sv_senses", "sv_place", "sv_choose", "sv_belief", "sv_mind" }) do
		dofile(root .. "lua/tw/" .. f .. ".lua")
	end
	local m = TW.Mind

	local serial = 0
	local function Body(x, y)
		serial = serial + 1
		local e = { Pos = Vec(x, y, 0), Id = serial, HP = 100 }
		function e:GetPos() return Vec(self.Pos) end
		function e:Health() return self.HP end
		function e:GetMaxHealth() return 100 end
		function e:EntIndex() return self.Id end
		function e:NextThink() end
		function e:GetClass() return self.Class or "tw_soldier" end
		function e:StopGoal() self.Goal, self.TWGoalPos = nil, nil end
		function e:IsNPC() return true end
		function e:IsNextBot() return false end
		function e:IsPlayer() return false end
		function e:WorldSpaceCenter() return self.Pos + Vec(0, 0, 40) end
		function e:Disposition() return D_HT end
		function e:GetForward() return Vec(1, 0, 0) end
		function e:GetOwner() return nil end
		return e
	end
	local function Fire(gun, dx, dy)
		for _, f in pairs(hooks.EntityFireBullets) do
			f(gun, { Src = gun.Pos + Vec(0, 0, 64), Dir = Vec(dx, dy, 0):GetNormalized(), Attacker = gun, Damage = 15, Num = 1, Spread = Vec(0.03) })
		end
	end
	local thrown = {}
	local function Call(f) -- one hook call, counted against the ceiling, an error kept
		traces = 0
		local ok, err = pcall(f)
		if not ok then thrown[#thrown + 1] = tostring(err) end
	end
	local function Tick(seconds, each)
		for _ = 1, math.floor(seconds / 0.05 + 1e-6) do
			now = now + 0.05
			if each then each() end
			for _, f in pairs(hooks.Think) do Call(f) end
		end
	end
	local function Remove(e) -- as SafeRemoveEntity leaves a held entity: invalid, no fields, no methods, no writes
		for k in pairs(e) do e[k] = nil end
		setmetatable(e, null)
	end
	local function Reset(men, gun, extra, keep, noTick)
		if not keep then for k in pairs(m.Squads) do m.Squads[k] = nil end end
		walls = {}
		for _, w in ipairs(extra or {}) do walls[#walls + 1] = w end
		local squad = { Members = men, Base = base, Id = 1 }
		for _, man in ipairs(men) do man.TW_Squad, man.Enemy = squad, gun end
		TW.Infantry.Squads = keep and { keep, squad } or { squad }
		if not noTick then Tick(0.3) end -- the squad is taken on at the next look
		return squad
	end
	local function Hidden(gun, p) return Blocked(gun.Pos + Vec(0, 0, 64), p + Vec(0, 0, 30), 0) end

	do -- 1. A gun opens on three men in the open; a wall stands to the side of them (cells behind it are out of the gun's sight)
		local men = { Body(0, 0), Body(40, 40), Body(0, -40) }
		local gun = Body(1200, 0)
		local squad = Reset(men, gun, { { x0 = 150, x1 = 190, y0 = 100, y1 = 500 } })
		Tick(3, function() if math.floor(now * 20) % 2 == 0 then Fire(gun, -1, 0) end end) -- a machine gun: ten rounds a second
		local goals, hidden = 0, 0
		for _, man in ipairs(men) do
			if man.Goal then
				goals = goals + 1
				local last = man.TW_MindPath and man.TW_MindPath[#man.TW_MindPath] or man.Goal
				if Hidden(gun, last) then hidden = hidden + 1 end
			end
		end
		local state = m.Squads[squad]
		print(string.format("     gun opens on three men in the open: %d walk, %d of them to ground the gun cannot see; known %s", goals, hidden, tostring(state and next(state.Known) ~= nil)))
		check(state and next(state.Known) == gun, "mind: a heard gun is a known enemy with a belief")
		check(hidden >= 1, "mind: a man goes to ground behind the wall the gun cannot see")
		check(men[1].TW_Mind, "mind: the squad's men are marked as deciding for themselves (tw_soldier.lua leaves their orders alone)")
		check(#errors == 0, "mind: no error thrown while deciding (" .. tostring(errors[1]) .. ")")
		local stats = m.Stats
		print(string.format("     headless cost: %d men decided, %.3f ms per man (worst tick %.3f ms)", stats.Turns, 1000 * stats.Cost / math.max(stats.Turns, 1), 1000 * stats.Worst))
	end

	do -- 2. The squad's order is worth going to: a gun far off does not hold men in the open, but they do not leave good cover for it
		local function Scene(order, gx, gy, extra)
			local men = { Body(0, 0), Body(40, 40), Body(0, -40) }
			local gun = Body(gx, gy)
			local squad = Reset(men, gun, extra, nil, true)
			squad.Pos, squad.Order = Vec(0, 0, 0), order
			Tick(3, function() if math.floor(now * 20) % 5 == 0 then Fire(gun, -gx, -gy) end end)
			local on = 0
			for _, man in ipairs(men) do
				local last = man.TW_MindPath and man.TW_MindPath[#man.TW_MindPath] or man.Goal
				if last and last:Distance(Vec(0, 0, 0)) > 600 then on = on + 1 end
			end
			return on
		end
		local east = { Type = "capture", Pos = Vec(9000, 0, 0) }
		local far, none = Scene(east, 500, 7000), Scene(nil, 500, 7000)
		local covered = Scene({ Type = "capture", Pos = Vec(0, 9000, 0) }, 1500, 0, { { x0 = 80, x1 = 120, y0 = -400, y1 = 400 } })
		print(string.format("     an order 9000 u off: %d of 3 go on under a gun 7000 u away (%d with no order); behind a wall, %d leave it for a gun's front", far, none, covered))
		check(far == 3 and none == 0, "mind: a gun far off does not keep men from their order, and without an order they do not wander off")
		check(covered == 0, "mind: men in good cover do not walk out in front of a gun for ground gained")
		-- a wall right across the way: the route's first leg is over it (a climb), which no straight walk reaches
		local had = TW.Ways
		TW.Ways = { Ready = true, Gen = 1, Request = function(from, to, answer)
			local steps = { { x = from.x, y = from.y, z = from.z } }
			for x = 300, to.x, 200 do steps[#steps + 1] = { x = x, y = 0, z = 0 } end
			answer(#steps > 1 and steps or nil)
		end }
		local realTime = SysTime
		SysTime = function() return 0 end -- every decision ends within its slice, whatever the machine's load
		local over = Scene(east, -500, 7000, { { x0 = 100, x1 = 140, y0 = -3000, y1 = 3000 } })
		TW.Ways, SysTime = had, realTime
		check(over == 3, "mind: a route that starts with a climb is marched, though no straight walk reaches its first leg (" .. over .. " of 3)")
		check(#errors == 0, "mind: no error thrown on the march (" .. tostring(errors[1]) .. ")")
	end

	do -- 4. A mate is down; a wall hides everything from the gun; exactly one man goes to him and is named his helper
		local men = { Body(0, 0), Body(40, 40), Body(0, -40) }
		local gun = Body(1200, 0)
		local mate = Body(-200, 100)
		mate.TW_Down = { Wounded = true, Until = 30, Since = 0 }
		local squad = Reset(men, gun, { { x0 = 600, x1 = 640, y0 = -3000, y1 = 3000 } })
		squad.Members = { men[1], men[2], men[3], mate }
		for _, man in ipairs(men) do man.TW_Squad = squad end
		mate.TW_Squad = squad
		Fire(gun, -1, 0)
		Tick(3)
		local helper = mate.TW_Down.Helper
		local goingTo = 0
		for _, man in ipairs(men) do
			local last = man.TW_MindPath and man.TW_MindPath[#man.TW_MindPath]
			if last and last:Distance(mate.Pos) < 5 then goingTo = goingTo + 1 end
		end
		print(string.format("     a mate down, gun cannot see: %d walk to him, helper named %s", goingTo, tostring(helper ~= nil)))
		check(helper ~= nil and goingTo == 1, "mind: with a mate down exactly one man goes to him, and is named his helper")
		-- take the fact away: the same mate standing is no reason to go
		local men2 = { Body(0, 0), Body(40, 40), Body(0, -40) }
		local gun2 = Body(1200, 0)
		local mate2 = Body(-200, 100)
		local squad2 = Reset(men2, gun2, { { x0 = 600, x1 = 640, y0 = -3000, y1 = 3000 } })
		squad2.Members = { men2[1], men2[2], men2[3], mate2 }
		Fire(gun2, -1, 0)
		Tick(3)
		local near = 0
		for _, man in ipairs(men2) do
			local last = man.TW_MindPath and man.TW_MindPath[#man.TW_MindPath]
			if last and last:Distance(mate2.Pos) < 5 then near = near + 1 end
		end
		check(near == 0, "mind: the same mate standing draws nobody (the rescue rests on the fact that he is down)")
		check(#errors == 0, "mind: no error thrown in the rescue (" .. tostring(errors[1]) .. ")")
	end

	do -- 5. A shot heard from out of sight; nobody is shot at. The doubt spreads, men go to look, what they see empty is cleared,
		-- and the belief is neither dropped at once nor kept by a clock.
		local men = { Body(0, 0), Body(60, 0), Body(0, 60) }
		local gun = Body(900, 0)
		local squad = Reset(men, gun, { { x0 = 400, x1 = 440, y0 = -3000, y1 = 3000 } })
		for _, man in ipairs(men) do man.Enemy = nil end
		Fire(gun, -1, 0)
		Tick(0.6)
		local state = m.Squads[squad]
		local known = state and state.Known[gun]
		local mass0 = known and TW.Belief.Mass(known.Bel) or 0
		Tick(4)
		known = state.Known[gun]
		local mass1 = known and TW.Belief.Mass(known.Bel) or 0
		local moving = 0
		for _, man in ipairs(men) do if man.Goal or man.TW_MindPath then moving = moving + 1 end end
		print(string.format("     shot heard out of sight: mass %.3f at once, %.3f after four seconds, %d men moving", mass0, mass1, moving))
		check(known ~= nil and mass1 > 0.5, "mind: four seconds after a heard shot he is still believed to be near (not forgotten at once)")
		check(moving >= 1, "mind: with nothing in sight, men start looking (the value of knowing)")
		-- he has gone (out of anyone's sight); the men stand where they see the ground he was heard on and find it empty
		gun.Pos = Vec(9000, 9000, 0)
		for _, man in ipairs(men) do man.Pos = Vec(380, 0) end
		walls = {}
		Tick(40, function() for _, man in ipairs(men) do man.Pos = Vec(700 + math.random(-5, 5), 0) end end)
		local gone = state.Known[gun] == nil
		print(string.format("     the ground round him seen empty for forty seconds: belief %s", gone and "ended" or string.format("mass %.3f", TW.Belief.Mass(state.Known[gun].Bel))))
		check(gone or TW.Belief.Mass(state.Known[gun].Bel) < 0.2, "mind: ground seen empty leaves little belief, by what was seen and not by a clock")
		check(#errors == 0, "mind: no error thrown while searching (" .. tostring(errors[1]) .. ")")
		-- take the sight away: the same men facing away clear nothing
		local men3 = { Body(0, 0) }
		local squad3 = Reset(men3, nil, {})
		men3[1].Enemy = nil
		men3[1].GetForward = function() return Vec(-1, 0, 0) end
		local far = Body(900, 0)
		Fire(far, -1, 0)
		Tick(0.6)
		local st = m.Squads[squad3]
		local before = TW.Belief.Mass(st.Known[far].Bel)
		Tick(20, function() men3[1].Pos = Vec(850, 0) end)
		local after = st.Known[far] and TW.Belief.Mass(st.Known[far].Bel) or 0
		check(after > before * 0.5, "mind: with his back to the ground a man clears none of it")
	end

	do -- Every man and the enemy are removed while the squad is deciding, and again between decisions; a new squad then
		-- appears. Removed bodies hold no fields and take no writes, and no hook call may spend more than a bound of traces.
		ceiling = 3000
		local men = { Body(0, 0), Body(40, 40), Body(0, -40) }
		local gun = Body(1200, 0)
		local squad = Reset(men, gun, { { x0 = 150, x1 = 190, y0 = 100, y1 = 500 } })
		local before = #thrown
		Tick(0.8, function() if math.floor(now * 20) % 2 == 0 then Fire(gun, -1, 0) end end) -- a decision is under way
		for _, man in ipairs(men) do Remove(man) end
		Remove(gun)
		Tick(2)
		check(m.Squads[squad] == nil, "mind: a squad whose men are all removed is dropped, whatever it was doing")
		local men2 = { Body(0, 0), Body(40, 40), Body(0, -40) }
		local gun2 = Body(1200, 0)
		local squad2 = Reset(men2, gun2, { { x0 = 150, x1 = 190, y0 = 100, y1 = 500 } }, squad)
		Tick(3, function() if math.floor(now * 20) % 2 == 0 then Fire(gun2, -1, 0) end end)
		local moved = 0
		for _, man in ipairs(men2) do if man.Goal then moved = moved + 1 end end
		print(string.format("     after a scene is removed: stale squad dropped %s, new squad sends %d men, hook calls that threw %d", tostring(m.Squads[squad] == nil), moved, #thrown - before))
		check(#thrown == before, "mind: removing men, squads and enemies mid-decision throws nothing and spends no runaway of traces (" .. tostring(thrown[before + 1]) .. ")")
		check(moved >= 1, "mind: a squad that appears after a removed one is taken on and decides")
		-- a long stall: the next look catches up in bounded steps, not in one step for each second missed
		local state = m.Squads[squad2]
		ceiling = 2500
		now = now + 600
		Call(function() for _, f in pairs(hooks.Think) do f() end end)
		check(#thrown == before, "mind: after a ten-minute stall one look spends a bounded number of traces (" .. tostring(thrown[before + 1]) .. ")")
		ceiling = math.huge
		check(state ~= nil and #thrown == before, "mind: and the squad goes on")
	end

	do -- A mate is downed by a gun that has not fired and that no man sees: the squad saw who did it (TW_ManDown), prices the
		-- gun by what the round did, and sends nobody into its sight; had the round been weak, one man goes.
		local function Scene(damage, trace)
			local men = { Body(100, 300), Body(140, 300), Body(60, 300) }
			local gun = Body(1200, 0)
			local mate = Body(0, 0)
			mate.TW_Down = { Wounded = true, Until = now + 60, Since = now }
			local squad = Reset(men, gun, { { x0 = 500, x1 = 540, y0 = 100, y1 = 600 } })
			squad.Members = { men[1], men[2], men[3], mate }
			for _, man in ipairs(men) do man.TW_Squad, man.Enemy = squad, nil end
			mate.TW_Squad = squad
			for _, f in pairs(hooks.TW_ManDown) do f(mate, gun, damage) end
			Tick(0.3)
			local marked = men[1].TW_Mind and men[2].TW_Mind and men[3].TW_Mind
			traceLevel = trace or 0
			Tick(3)
			traceLevel = 0
			local going = 0
			for _, man in ipairs(men) do
				local last = man.TW_MindPath and man.TW_MindPath[#man.TW_MindPath]
				if last and last:Distance(mate.Pos) < 5 then going = going + 1 end
			end
			return going, m.Squads[squad] and m.Squads[squad].Known[gun] ~= nil, marked, men
		end
		local before = #thrown
		local heavy, knownHeavy, marked = Scene(200)
		local weak, knownWeak, _, weakMen = Scene(4, 1)
		print(string.format("     mate down in a gun's sight: round of 200 sends %d (gun known %s), round of 4 sends %d", heavy, tostring(knownHeavy), weak))
		check(knownHeavy and knownWeak, "mind: the squad of a man downed by a gun it never saw fire knows where the shot came from")
		check(marked, "mind: from the moment something is believed every man is the mind's (no other order moves him while it decides)")
		check(heavy == 0, "mind: a mate down in the sight of a gun that did that to a man: nobody steps into its sight")
		check(weak == 1, "mind: the same mate in the sight of a gun whose round was weak: exactly one goes")
		check(#thrown == before, "mind: the rescue throws nothing (" .. tostring(thrown[before + 1]) .. ")")
		local went -- the one man the weak round sends: his walk is in the trace
		for _, man in ipairs(weakMen) do
			for _, e in ipairs(man.TW_MindLog or {}) do if e.Kind == "MindGo" and type(e.Price) == "number" then went = e end end
		end
		check(went and type(went.Act) == "string" and went.By:find("sv_mind.lua", 1, true), "mind trace: the mind's own walks are kept with the act that chose them and the price it was chosen at")
	end

	do -- Who moves a man (tw_mind_trace): every order is kept with its kind and the line that gave it; off, nothing is kept.
		local man = Body(0, 0)
		local function Order(kind) m.Trace(man, kind, Vec(10, 0, 0), true, 3) end
		Order("SetSchedule")
		check(man.TW_MindLog == nil, "mind trace: off by default, nothing is kept")
		traceLevel = 1
		Order("SetSchedule")
		local first = man.TW_MindLog and man.TW_MindLog[1]
		check(first and first.Kind == "SetSchedule" and first.Refused and first.By:find("mind_test.lua", 1, true), "mind trace: an order is kept with its kind, whether it was refused and the file and line that gave it")
		for _ = 1, 250 do Order("Flee") end
		check(#man.TW_MindLog <= 100 and #m.Log <= 100, "mind trace: the log is bounded")
		local again = Body(0, 0)
		for _ = 1, 90 do m.Trace(again, "SetSchedule", Vec(1, 0, 0), true, 3) end
		m.Trace(again, "StopGoal", nil, nil, 3)
		check(#again.TW_MindLog == 2 and again.TW_MindLog[1].Count == 90, "mind trace: the same refused order again and again is one entry that counts them")
		traceLevel = 0
	end

	do -- A man's squad is taken on when the shot that downs his mate is fired, not at the next look; the walk some other
		-- order began stops where he is (nothing else may move him from then on).
		-- A look or decision an earlier situation left part-way (its slice ran out on a loaded machine) is finished first,
		-- the clock held so it ends in this one call: the shot then lands with no look under way, the same on every run.
		local realTime = SysTime
		SysTime = function() return 0 end
		Call(function() for _, f in pairs(hooks.Think) do f() end end)
		SysTime = realTime
		local men = { Body(100, 300), Body(140, 300), Body(60, 300) }
		local gun = Body(1200, 0)
		local mate = Body(0, 0)
		mate.TW_Down = { Wounded = true, Until = now + 60, Since = now }
		local squad = Reset(men, gun, { { x0 = 500, x1 = 540, y0 = 100, y1 = 600 } }, nil, true)
		squad.Members = { men[1], men[2], men[3], mate }
		for _, man in ipairs(men) do man.TW_Squad, man.Enemy, man.Goal = squad, nil, Vec(900, 0, 0) end
		mate.TW_Squad = squad
		check(m.Squads[squad] == nil, "mind: (setup) the squad is not yet taken on")
		for _, f in pairs(hooks.TW_ManDown) do f(mate, gun, 200) end
		check(m.Squads[squad] ~= nil, "mind: a squad whose man is downed is taken on at the shot, before its next look")
		now = now + 0.3 -- one look: the decision is under way (it takes more ticks), and the old walk is already stopped
		SysTime = function() return 0 end -- a look within its slice whatever the machine's load: this checks what one look does, not how long
		Call(function() for _, f in pairs(hooks.Think) do f() end end)
		SysTime = realTime
		local walking = 0
		for _, man in ipairs(men) do if man.Goal ~= nil then walking = walking + 1 end end
		check(walking == 0 and men[1].TW_Mind, "mind: a walk another order began stops when the mind takes the man")
	end

	do -- What a trace found is read again when a prop or wall comes or goes, and ground that is old: not kept for good.
		local at = Vec(5000, 5000, 20)
		local cell = m.CellAt(at)
		check(cell and cell.At.z == 0, "mind: (setup) ground reads as the plane")
		floors[1] = { x0 = 4800, x1 = 5200, y0 = 4800, y1 = 5200, top = 40 }
		local before = m.Epoch()
		local ragdoll, prop = Body(0, 0), Body(0, 0)
		ragdoll.Class, prop.Class = "prop_ragdoll", "prop_physics"
		for _, f in pairs(hooks.OnEntityCreated) do f(ragdoll) end
		Tick(0.3)
		check(m.Epoch() == before, "mind: a ragdoll or a body coming does not make the world read again")
		check(m.CellAt(at).At.z == 0, "mind: ground already read is kept while the world does not change")
		for _, f in pairs(hooks.OnEntityCreated) do f(prop) end
		Tick(0.3)
		check(m.Epoch() == before + 1, "mind: a prop coming makes the world read again")
		check(m.CellAt(at).At.z == 40, "mind: a cell's ground is read again when a prop came (a point on a wall that is gone is not kept)")
		floors[1] = nil
		for _, f in pairs(hooks.EntityRemoved) do f(prop) end
		Tick(0.3)
		check(m.CellAt(at).At.z == 0, "mind: and again when it went")
		floors[1] = { x0 = 4800, x1 = 5200, y0 = 4800, y1 = 5200, top = 40 }
		now = now + 61 -- no prop event at all: old ground is read again by age
		check(m.CellAt(at).At.z == 40, "mind: ground older than a minute is read again whatever happened")
		floors[1] = nil
		now = now + 61
		check(m.CellAt(at).At.z == 0, "mind: (setup undone)")
	end

	do -- S4 at the judge's ground: a gunner 3.5 km off downs a mate with a heavy round, the squad lies behind a wall 3.3 km from
		-- him, and the gunner then goes on firing lighter rounds. What a round of his did to a man is what he is priced by
		-- from then on: the men do not walk into his sight because his later rounds were lighter.
		local function Scene(fireAt)
			local men = { Body(52, -2168), Body(-44, -2168), Body(52, -2264), Body(-140, -2168), Body(-44, -2264), Body(-140, -2264) }
			local gun = Body(-1540, 700)
			local mate = Body(628, -2072)
			mate.TW_Down = { Wounded = true, Until = now + 65, Since = now, Rest = true }
			local squad = Reset(men, gun, { { x0 = -250, x1 = 100, y0 = -2090, y1 = -2050 } }, nil, true)
			squad.Members = { men[1], men[2], men[3], men[4], men[5], men[6], mate }
			for _, man in ipairs(men) do man.TW_Squad, man.Enemy = squad, nil end
			mate.TW_Squad = squad
			for _, f in pairs(hooks.TW_ManDown) do f(mate, gun, 200) end
			local began, entered, most = now, {}, 0
			traceLevel = 1
			Tick(12, function()
				if fireAt and now > began + fireAt and math.floor(now * 20) % 2 == 0 then Fire(gun, mate.Pos.x - gun.Pos.x, mate.Pos.y - gun.Pos.y) end
				local exposed = 0
				for i, man in ipairs(men) do
					local goal = man.Goal
					if goal then -- walks at 200 u/s
						local dx, dy = goal.x - man.Pos.x, goal.y - man.Pos.y
						local len = math.sqrt(dx * dx + dy * dy)
						if len < 40 then man.Goal = nil else man.Pos = man.Pos + Vec(dx / len, dy / len, 0) * 10 end
					end
					if not Hidden(gun, man.Pos) then entered[i], exposed = true, exposed + 1 end
				end
				most = math.max(most, exposed)
			end)
			traceLevel = 0
			local n = 0
			for _ in pairs(entered) do n = n + 1 end
			return n, most, men
		end
		local quiet, quietMost = Scene(nil)
		local firing, firingMost = Scene(2)
		print(string.format("     S4 at the judge's ground: gun quiet -> %d men step into his sight (%d at once); gun fires from 2 s -> %d (%d at once)", quiet, quietMost, firing, firingMost))
		check(quietMost <= 2 and firingMost <= 2, "mind: no more than two men are in the gunner's sight at once, whether or not he goes on firing")
		check(firing <= quiet, "mind: a gunner who goes on firing lighter rounds is no less feared than one who has not fired")
	end

	do -- The tick budget: many squads, each with spread beliefs, and then a prop comes (every cell is read again). The clock
		-- runs at what each trace costs the engine (line 6.1 us, hull 7.9 us), so a hook call's time is the traces it spent.
		-- No hook call may hitch the server (S1: 50 ms); the work goes on over later ticks and every squad still believes.
		-- A look or decision an earlier block left part-way is finished first, the clock held, so this block starts with
		-- none under way on every run.
		local heldTime = SysTime
		SysTime = function() return 0 end
		Call(function() for _, f in pairs(hooks.Think) do f() end end)
		SysTime = heldTime
		local clock, line, hull, savedTime, savedMind = 0, util.TraceLine, util.TraceHull, SysTime, TW.CV.Mind.GetInt
		TW.CV.Mind.GetInt = function() return 64 end -- tw_mind's default: every squad
		SysTime = function() return clock end
		util.TraceLine = function(tr) clock = clock + 6.1e-6 return line(tr) end
		util.TraceHull = function(tr) clock = clock + 7.9e-6 return hull(tr) end
		for k in pairs(m.Squads) do m.Squads[k] = nil end
		walls = {}
		local squads, guns = {}, {}
		for s = 1, 6 do
			local cx, cy = (s - 1) % 3 * 1800, math.floor((s - 1) / 3) * 1800
			local men = {}
			for k = 1, 6 do men[k] = Body(cx + (k % 3) * 48, cy + math.floor(k / 3) * 48) end
			walls[#walls + 1] = { x0 = cx + 200, x1 = cx + 240, y0 = cy - 300, y1 = cy + 300 }
			walls[#walls + 1] = { x0 = cx - 300, x1 = cx + 300, y0 = cy - 260, y1 = cy - 220 }
			squads[s] = { Members = men, Base = base, Id = 100 + s }
			for _, man in ipairs(men) do man.TW_Squad = squads[s] end
			for g = 1, 3 do local a = (g + s) * 2.1 guns[#guns + 1] = { Body(cx + math.cos(a) * 1100, cy + math.sin(a) * 1100), men[1] } end
		end
		TW.Infantry.Squads = squads
		local worst, worstAt, prop = 0, 0, Body(0, 0)
		prop.Class = "prop_physics"
		for step = 1, 300 do
			now = now + 0.05
			if step <= 3 then for _, g in ipairs(guns) do Fire(g[1], g[2].Pos.x - g[1].Pos.x, g[2].Pos.y - g[1].Pos.y) end end
			if step == 240 then for _, f in pairs(hooks.OnEntityCreated) do f(prop) end end
			local began = clock
			for _, f in pairs(hooks.Think) do Call(f) end
			if clock - began > worst then worst, worstAt = clock - began, now end
		end
		local believing, cells = 0, 0
		for _, squad in ipairs(squads) do
			local state = m.Squads[squad]
			if state and next(state.Known) then believing = believing + 1 end
			for _, k in pairs(state and state.Known or {}) do for _ in pairs(k.Bel.P) do cells = cells + 1 end end
		end
		SysTime, util.TraceLine, util.TraceHull, TW.CV.Mind.GetInt = savedTime, line, hull, savedMind
		print(string.format("     six squads, spread beliefs, a prop comes: worst hook call %.1f ms of engine traces (at %.2f s); %d squads believe, %d cells", 1000 * worst, worstAt, believing, cells))
		check(worst < 0.05, "mind: no hook call spends 50 ms or more of traces, however many squads and cells there are")
		check(believing == 6 and cells > 6 * 3, "mind: under the budget every squad still senses and its beliefs spread")
		-- One squad is planned at a time. Every squad asks at the same moment, and nothing asks again after that: each of
		-- them is planned, not only the first.
		SysTime = function() return 0 end
		for _, f in pairs(hooks.Think) do Call(f) end -- what is under way ends in this call
		local plan, sense, planned, n = TW.Choose.Plan, TW.Belief.Spread, {}, 0
		TW.Belief.Spread = function() end -- the doubt stands still: no new question comes from it
		TW.Choose.Plan = function(world, list, ...)
			for _, one in ipairs(list) do if one.Ent and one.Ent.TW_Squad and not planned[one.Ent.TW_Squad] then planned[one.Ent.TW_Squad], n = true, n + 1 break end end
			return {}, true
		end
		for _ = 1, 10 do now = now + 0.05 for _, f in pairs(hooks.Think) do Call(f) end end
		for _, squad in ipairs(squads) do
			for _, man in ipairs(squad.Members) do man.TW_MindPath, man.TW_MindAsk, man.Goal = nil, nil, nil end
			if m.Squads[squad] then m.Squads[squad].Changed, m.Squads[squad].AskAt = true, nil end
		end
		planned, n = {}, 0
		for _ = 1, 40 do now = now + 0.05 for _, f in pairs(hooks.Think) do Call(f) end end
		TW.Choose.Plan, TW.Belief.Spread, SysTime = plan, sense, savedTime
		print(string.format("     six squads ask at once: %d of them planned within two seconds", n))
		check(n == 6, "mind: a squad that asks while another is planned is planned after it (" .. n .. " of 6)")
	end

	do -- What the ground makes men feel (sv_senses.lua): no row says what to do, the men walk where their own sums take them
		local realTime, realHas = SysTime, table.HasValue
		ErrorNoHalt = ErrorNoHaltWithStack
		table.HasValue = function(list, value) for _, v in ipairs(list) do if v == value then return true end end return false end
		SysTime = function() return 0 end -- every decision ends within its slice, whatever the machine's load
		local function Thing(x, y) return { GetPos = function() return Vec(x, y, 0) end, Remove = function(e) e.Gone = true end, IsWeapon = function() return false end } end
		-- Seconds of play: sources are asked, signals handled, men walk at 200 u/s; each step sees the men where they are.
		local function Play(squad, seconds)
			Tick(seconds, function()
				local sum = Vec(0, 0, 0)
				for _, man in ipairs(squad.Members) do
					local way = man.Goal and man.Goal - man.Pos
					local left = way and way:Distance(Vec(0, 0, 0)) or 0
					if left > 0 then man.Pos = man.Pos + way * math.min(1, 10 / left) end
					sum = sum + man.Pos
				end
				squad.Pos = sum * (1 / #squad.Members)
				for id, held in pairs(timers) do
					if id:sub(1, 10) == "TW_Signal_" and now >= held.At then held.At = now + held.Every held.F() end
				end
				TW.Cascade.Run(now, 1)
			end)
		end
		local function Calm(...) -- a squad with no enemy known, on clean ground
			TW.Field.Reset()
			TW.Signal.Makers, lying, TW.Units = {}, {}, nil
			for _, held in pairs(timers) do held.At = 0 end
			local squad = Reset({ ... }, nil, nil, nil, true)
			squad.Pos = squad.Members[1].Pos
			for _, man in ipairs(squad.Members) do
				function man:SetHealth(hp) self.HP = hp end
				function man:EmitSound() end
			end
			return squad
		end
		local function From(man, x, y) return man.Pos:Distance(Vec(x, y, 0)) end

		local a, b, d = Body(0, 0), Body(60, 0), Body(0, 60)
		local squad = Calm(a, b, d)
		Play(squad, 3)
		check(From(a, 0, 0) == 0 and not a.TW_Mind, "senses: on clean ground with no enemy known the mind leaves men to their orders")

		lying = { npc_grenade_frag = { Thing(20, 20) } }
		Play(squad, 2.5)
		local near = math.min(From(a, 20, 20), From(b, 20, 20), From(d, 20, 20))
		check(near > 250, string.format("senses: a live grenade at their feet clears the ground round it (nearest man %.0f u off after 2.5 s)", near))
		lying = {}
		Play(squad, 8)
		check(not a.TW_Mind, "senses: when it is over they go back to their orders")

		a, b = Body(0, 0), Body(60, 0)
		squad = Calm(a, b)
		a.HP = 40
		local kit = Thing(500, 100)
		lying = { item_healthkit = { kit } }
		for _ = 1, 12 do Play(squad, 0.5) if kit.Gone then lying = {} end end
		check(kit.Gone and a.HP == 65, "senses: a wounded man walks to a healthkit and is healed by it (" .. a.HP .. " of 100)")
		check(From(b, 60, 0) < 200, string.format("senses: his healthy mate has no use for it (went %.0f u)", From(b, 60, 0)))

		-- a kit nobody can reach does not keep a squad from its orders for good
		a = Body(0, 0)
		squad = Calm(a)
		a.HP = 40
		walls = { { x0 = 300, x1 = 340, y0 = -6000, y1 = 6000 } }
		lying = { item_healthkit = { Thing(500, 0) } }
		Play(squad, 5)
		local woken = a.TW_Mind
		Play(squad, 20)
		check(woken and not a.TW_Mind, "senses: a kit out of reach is given up, and the squad goes back to its orders")

		-- a launcher thrown down for them: one man takes it, the nearest; then nobody has a use for a second
		local realArm = TW.Infantry.ArmAT
		TW.Infantry.ArmAT = function(man) man.TW_AT = true end
		walls = nil
		a, b, d = Body(0, 0), Body(300, 0), Body(0, 60)
		squad = Calm(a, b, d)
		local function Tube(x, y, holder)
			local tube = Thing(x, y)
			tube.IsWeapon, tube.GetOwner = function() return true end, function() return holder end
			return tube
		end
		local tube, second, carried = Tube(700, 0), Tube(700, 40), Tube(100, 0, Body(100, 0))
		lying = { weapon_rpg = { tube, second, carried } }
		for _ = 1, 16 do
			Play(squad, 0.5)
			for i = #lying.weapon_rpg, 1, -1 do if lying.weapon_rpg[i].Gone then table.remove(lying.weapon_rpg, i) end end
		end
		check(b.TW_AT and not a.TW_AT and not d.TW_AT and #lying.weapon_rpg == 2, "senses: the nearest rifleman takes up a launcher left for them, and one is enough")
		check(not carried.Gone, "senses: a launcher in somebody's hands is his")
		check(From(a, 0, 0) < 200 and From(d, 0, 60) < 200, string.format("senses: his mates leave it to him (went %.0f and %.0f u)", From(a, 0, 0), From(d, 0, 60)))
		TW.Infantry.ArmAT = realArm

		-- a vehicle and a rifleman hidden from the squad behind a wall: known enemy, so the mind decides; the engine is heard
		local function Armour(launcher)
			local man, gun = Body(0, 0), Body(2500, 0)
			local own = Calm(man)
			man.TW_AT = launcher
			walls = { { x0 = 1600, x1 = 1640, y0 = -6000, y1 = 6000 } }
			local other = { GetFactionName = function() return "other" end }
			TW.BasesHostile = function(x, y) return x ~= y end
			local unit = { Alive = true, Pos = Vec(700, 0, 0), Base = other }
			unit.Baseplate = { TW_Unit = unit }
			TW.Units = { List = { unit } }
			Play(own, 0.3)
			Fire(gun, -1, 0) -- heard: an enemy is known, somewhere behind the wall
			Play(own, 7)
			check(m.Squads[own] and next(m.Squads[own].Known) ~= nil, "senses: the mind is deciding in the vehicle's scene")
			return From(man, 700, 0)
		end
		local rifle, tube = Armour(nil), Armour(true)
		print(string.format("     a vehicle 700 u off: the rifleman ends %.0f u from it, the man with a launcher %.0f u", rifle, tube))
		check(rifle > 1000 and tube > 300 and tube < rifle, string.format("senses: armour drives a rifleman off, the man with a launcher stays in range but not under it (%.0f, %.0f)", rifle, tube))

		-- a shot is heard far off, louder the nearer it was, by both sides; a man of ours calling is heard by his own only
		local ours, theirs = Calm(Body(0, 0)), { GetFactionName = function() return "other" end }
		local gunner = Body(3000, 0)
		gunner.TW_Squad = { Base = theirs }
		Fire(gunner, 1, 0)
		for _, f in pairs(hooks.TW_ManDown) do f(ours.Members[1]) end
		local function Heard(x, side) return TW.Signal.Value("Call", Vec(x, 0, 0), side, now) end
		check(Heard(2600, theirs) > Heard(1000, theirs) and Heard(1000, theirs) > 0, "senses: gunfire calls, more the nearer it was")
		check(Heard(0, base) > Heard(0, theirs) + 0.4, "senses: a wounded man's call is for his own side")

		-- a missile's launch site costs the routes of the side it was fired at; a mine costs everyone's
		TW.Field.Reset()
		TW.Signal.Makers = {}
		for _, f in pairs(hooks.TW_ATLaunched) do f(gunner) end
		local ours1, theirs1 = {}, {}
		TW.Signal.Tolls(base, now, function(chan, each) ours1[#ours1 + 1] = { chan, each } end)
		TW.Signal.Tolls(theirs, now, function(chan, each) theirs1[#theirs1 + 1] = { chan, each } end)
		check(TW.Field.Toll(ours1, 3000, 0, now) > 1 and TW.Field.Toll(ours1, 0, 0, now) == 0 and #theirs1 == 0, "senses: our vehicles pay to pass where a launcher fired at us, theirs do not")

		-- a player who fights for a side calls it when somebody hurts him; one with no side calls nobody
		local realPlayerBase = TW.PlayerBase
		local he, foe = Body(0, 0), Body(500, 0)
		he.IsPlayer, he.TW_Squad = function() return true end, nil
		TW.PlayerBase = function(ply) return ply.Side end
		local function HurtBy(by) TW.Field.Reset() TW.Signal.Makers = {} for _, f in pairs(hooks.PlayerHurt) do f(he, by) end return Heard(0, base), Heard(0, theirs) end
		check(HurtBy(foe) == 0, "senses: a player with no side brings nobody")
		he.Side = base
		local own, other = HurtBy(foe)
		check(own > 0.4 and other == 0, "senses: his own side hears a player who is being hurt")
		check(HurtBy(he) == 0, "senses: what he does to himself is nobody's business")
		TW.PlayerBase = realPlayerBase

		local before = #errors
		check(TW.Signal.Kind("stuck", { Reach = 100, Half = 1 }) == nil and TW.Signal.Kind("far", { Reach = 1e9, Half = 1 }) == nil
			and TW.Signal.Kind("bad", { Reach = 0 / 0, Half = 1 }) == nil, "senses: a row that would take a field channel or reach past the bound is refused")
		TW.Signal.Kind("broken", { Reach = 100, Half = 1, On = { TW_Test = function() error("boom") end } })
		hooks.TW_Test.TW_Signal_broken()
		check(#errors == before + 1, "senses: a row that throws is reported and stops nothing")
		check(TW.Signal.Of({ Worth = function() error("boom") end }, "Worth", nil, 1) == 0 and #errors == before + 2,
			"senses: a worth that throws is worth nothing, and is reported")
		SysTime, table.HasValue = realTime, realHas
	end

	for k in pairs(m.Squads) do m.Squads[k] = nil end
	for _, name in ipairs(names) do _G[name] = saved[name] end
end
