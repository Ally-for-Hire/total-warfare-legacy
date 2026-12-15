-- The squad mind (lua/tw/sv_mind.lua) headless, on a fake engine: flat ground, walls as boxes, men as tables. It runs the
-- module's own Think hook, so sensing, belief, planning and orders are the real code; only traces and entities are faked.
-- Situations: 1 a gun opens on men in the open near a wall (some go behind it), 4 a mate down (exactly one goes), 5 a shot
-- heard from out of sight (the doubt spreads, men go to look, ground seen empty is cleared, nothing is forgotten by a clock).
return function(check, root)
	local names = { "TW", "SERVER", "Vector", "IsValid", "CurTime", "hook", "MASK_SHOT", "MASK_NPCSOLID", "util", "timer", "SysTime", "engine", "player",
		"CreateConVar", "FCVAR_ARCHIVE", "D_HT", "ErrorNoHaltWithStack" }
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
	IsValid = function(e) return e ~= nil and e.Valid ~= false end
	CurTime = function() return now end
	SysTime = os.clock
	hook = { Add = function(event, id, f) hooks[event] = hooks[event] or {} hooks[event][id] = f end, Remove = function() end }
	timer, engine, player = { Create = function() end, Remove = function() end }, { TickInterval = function() return 1 / 66 end }, { GetHumans = function() return {} end }
	ErrorNoHaltWithStack = function(text) errors[#errors + 1] = text end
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
	util = {
		TraceLine = function(tr)
			local out = tr.output
			out.Hit, out.StartSolid, out.HitPos = false, false, nil
			local a, b = tr.start, tr.endpos
			if b.z < 0 and a.z > 0 then -- the ground: a plane at z 0
				local k = a.z / (a.z - b.z)
				out.Hit, out.HitPos = true, Vec(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, 0)
			elseif Blocked(a, b, 0) then
				out.Hit = true
			end
		end,
		TraceHull = function(tr) tr.output.Hit = Blocked(tr.start, tr.endpos, 16) end,
	}
	TW = { Infantry = {}, Predict = { Below = function(x) if x <= -1 then return 0 elseif x >= 1 then return 1 end
		if x < 0 then return (x + 1) ^ 2 / 2 end return 1 - (1 - x) ^ 2 / 2 end }, Friendly = function() return false end,
		SideKey = function() return "side" end }
	TW.Infantry.Alarm, TW.Infantry.ATVisible = function() end, function() return true end
	TW.CV = { Mind = { GetInt = function() return 2 end } }
	for _, f in ipairs({ "sv_cascade", "sv_field", "sv_signal", "sv_infantry_heat", "sv_infantry_hear", "sv_place", "sv_choose", "sv_belief", "sv_mind" }) do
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
	local function Tick(seconds, each)
		for _ = 1, math.floor(seconds / 0.05) do
			now = now + 0.05
			if each then each() end
			for _, f in pairs(hooks.Think) do f() end
		end
	end
	local function Reset(men, gun, extra)
		for k in pairs(m.Squads) do m.Squads[k] = nil end
		walls = {}
		for _, w in ipairs(extra or {}) do walls[#walls + 1] = w end
		local squad = { Members = men, Base = {}, Id = 1 }
		for _, man in ipairs(men) do man.TW_Squad, man.Enemy = squad, gun end
		TW.Infantry.Squads = { squad }
		Tick(0.3) -- the squad is taken on at the next look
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

	for k in pairs(m.Squads) do m.Squads[k] = nil end
	for _, name in ipairs(names) do _G[name] = saved[name] end
end
