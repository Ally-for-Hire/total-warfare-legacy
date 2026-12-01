-- Toy war for the headless general tests (dev/tests/run_tests.lua): two sides on a zone graph, combat in cost units.
-- Each side sees the enemy only through its own TW.Intel memory (fog with decay); a player side is seen exactly.
-- Combat uses a hidden "true" effectiveness table (Sim.True), so the learned counter table has something real to find.

local Gen, Intel = TW.General, TW.Intel
local sqrt, max, min = math.sqrt, math.max, math.min
local Sim = {}

Sim.Price = { LT = 100, IFV = 150, MBT = 300, AA = 150, SPG = 200 }
Sim.Roles = { "LT", "IFV", "MBT", "AA", "SPG" }
Sim.Range, Sim.Speed, Sim.Dps, Sim.CapTime, Sim.MaxUnits = 2000, 450, 0.02, 10, 14
Sim.RangeOf = { SPG = 3000 } -- artillery outranges direct fire (in the game SPGs stop at their 2500 u standoff, sh_config)

-- True effectiveness of a class against a threat class: the seed (designer prior) unless a test overrides entries.
function Sim.True(w, class, cls)
	local o = w.TrueOverride and w.TrueOverride[cls]
	if o and o[class] then return o[class] end
	if class == "AIR" then return cls == "light" and 0.8 or 0.6 end -- a player aircraft hits everything on the ground
	local s = Gen.Seed[cls]
	return s and s[class] or 0.3
end

-- Seven zones: a centre line and two flanks between homes at x = 0 and x = 24000.
function Sim.New(opts)
	opts = opts or {}
	local w = { T = 0, Units = {}, NextId = 0, Zones = {}, TrueOverride = opts.True, Sides = {}, Deaths = 0 }
	local l = { { 4000, 0, 1 }, { 12000, 0, 0 }, { 20000, 0, 2 }, { 8000, 7000, 0 }, { 16000, 7000, 0 }, { 8000, -7000, 0 }, { 16000, -7000, 0 } }
	for i, z in ipairs(l) do w.Zones[i] = { Id = i, Pos = { x = z[1], y = z[2], z = 0 }, Radius = 700, Owner = z[3], Prog = 0, Name = "z" .. i } end
	for s = 1, 2 do
		local home = { x = s == 1 and 0 or 24000, y = 0, z = 0 }
		w.Sides[s] = { Home = home, Points = opts.Points or 600, Intel = Intel.New(), Killed = 0, Lost = 0, Buys = {}, LostBy = {},
			Naive = opts.Naive == s, Gen = Gen.New({ Name = "side" .. s, LossCh = "loss:" .. s }), Think = 0 }
	end
	TW.Field.Reset()
	return w
end

function Sim.Spawn(w, side, class, cost, pos, ply)
	w.NextId = w.NextId + 1
	local u = { Id = w.NextId, Side = side, Class = class, Cost = cost, HP = cost, Player = ply,
		Pos = { x = pos.x + (w.NextId % 5) * 60, y = pos.y + (w.NextId % 3) * 60, z = 0 }, TX = pos.x, TY = pos.y }
	u.Cls = ply and ply or Gen.ThreatClass(class, cost)
	w.Units[#w.Units + 1] = u
	return u
end

local function D2(a, b) local x, y = a.x - b.x, a.y - b.y return x * x + y * y end
local function Hostile(a, b) return a ~= b end

-- The world picture side S's general gets: own units exact, enemy units through its intel memory, players exact.
function Sim.View(w, s)
	local me, obs, units, zones = w.Sides[s], { w.Sides[s].Home }, {}, {}
	for _, u in ipairs(w.Units) do
		if u.Side == s then obs[#obs + 1] = u.Pos units[#units + 1] = { Id = u.Id, Cost = u.Cost, Class = u.Class, Pos = u.Pos, Ref = u } end
	end
	for _, z in ipairs(w.Zones) do
		local side = z.Owner == 0 and 0 or z.Owner == s and 1 or -1
		if side == 1 then obs[#obs + 1] = z.Pos end
		zones[#zones + 1] = { Id = z.Id, Name = z.Name, Pos = z.Pos, Radius = z.Radius, Owner = side, Value = 1 }
	end
	for _, u in ipairs(w.Units) do
		if Hostile(u.Side, s) and ((u.Player and not Intel.Cfg.PlayerFog) or Intel.Visible(u.Pos, obs)) then me.Intel:See(u.Id, u.Cls, u.Cost, u.Pos, w.T, u.Player and true or nil) end
	end
	me.Intel:Sweep(w.T, obs)
	local threats = me.Intel:Threats(w.T)
	Intel.ZoneEstimates(zones, threats)
	local held = 0
	for _, z in ipairs(w.Zones) do if z.Owner == s then held = held + 1 end end
	return { Now = w.T, Home = me.Home, Zones = zones, Units = units, Threats = threats, Roles = Sim.Roles, Income = 5 + 2.5 * held, AtCap = #units >= Sim.MaxUnits,
		Foes = { w.Sides[3 - s].Home } }
end

-- The old commander's habit: every unit goes straight for the nearest zone it does not hold, alone if need be.
local function NaiveOrders(w, s)
	for _, u in ipairs(w.Units) do
		if u.Side == s then
			local best, bd = nil, math.huge
			for _, z in ipairs(w.Zones) do
				if z.Owner ~= s then local d = D2(u.Pos, z.Pos) if d < bd then best, bd = z, d end end
			end
			if best then u.TX, u.TY = best.Pos.x, best.Pos.y end
		end
	end
end

local function Think(w, s)
	local me = w.Sides[s]
	if me.Naive then
		NaiveOrders(w, s)
		local role = Sim.Roles[math.random(#Sim.Roles)]
		me.Want = role
		return
	end
	local r = me.Gen:Think(Sim.View(w, s))
	me.Want, me.Plan = r.Want, r.Plan
	for _, o in ipairs(r.Orders) do
		local u = o.Unit.Ref
		-- held as the real unit holds it (Unit:SetOrder: the order table, its zone as the entity), so G:Order can tell
		u.TX, u.TY, u.Task = o.X, o.Y, o.Task
		u.Order = { Type = o.Type, Zone = o.Zone and o.Zone.Ent or nil, Task = o.Task }
	end
	me.Orders = (me.Orders or 0) + #r.Orders
end

local function Buy(w, s)
	local me, n = w.Sides[s], 0
	for _, u in ipairs(w.Units) do if u.Side == s then n = n + 1 end end
	local role = me.Want
	if not role or n >= Sim.MaxUnits or me.Points < Sim.Price[role] then return end
	me.Points = me.Points - Sim.Price[role]
	me.Buys[role] = (me.Buys[role] or 0) + 1
	Sim.Spawn(w, s, role, Sim.Price[role], me.Home)
	me.Want = nil -- one purchase per think, like the commander's one-in-the-pipe rule
end

--- One second of war.
function Sim.Step(w)
	w.T = w.T + 1
	local units = w.Units
	-- Fire: each unit hits its nearest enemy in range.
	for _, u in ipairs(units) do
		local r = Sim.RangeOf[u.Class] or Sim.Range
		local best, bd = nil, r * r
		for _, o in ipairs(units) do
			if Hostile(u.Side, o.Side) and o.HP > 0 then local d = D2(u.Pos, o.Pos) if d < bd then best, bd = o, d end end
		end
		u.Target = best
	end
	for _, u in ipairs(units) do
		local t = u.Target
		if t then
			t.HP = t.HP - u.Cost * Sim.True(w, u.Class, t.Cls) * Sim.Dps
			t.HitAt = w.T
			if t.HP <= 0 and not t.Dead then t.Dead, t.Killer = true, u end
		end
	end
	for i = #units, 1, -1 do
		local u = units[i]
		if u.Dead then
			table.remove(units, i)
			w.Deaths = w.Deaths + 1
			local k = u.Killer
			local me = w.Sides[u.Side]
			if me then me.Lost, me.LostBy[u.Task or "none"] = me.Lost + u.Cost, (me.LostBy[u.Task or "none"] or 0) + u.Cost end
			if w.Sides[k.Side] then w.Sides[k.Side].Killed = w.Sides[k.Side].Killed + u.Cost end
			-- the exchange book the engine keeps in sv_intel.lua's TW_UnitDied hook (feeds the learned assault threshold)
			if me then me.Gen.Stats.LostCost = me.Gen.Stats.LostCost + u.Cost end
			if me then TW.Field.Deposit(me.Gen.LossCh, u.Pos.x, u.Pos.y, u.Cost / TW.Field.COST, 500, w.T) end -- sv_intel.lua's loss field
			if me and me.Gen.NoteLoss then me.Gen:NoteLoss(k.Cls, u.Cost) end -- the engine's sv_intel.lua books (G:NoteLoss)
			if me and me.Intel.Toll then me.Intel:Toll(k.Id, u.Cost, w.T) end -- and the killer's toll
			if w.Sides[k.Side] then w.Sides[k.Side].Gen.Stats.KilledCost = w.Sides[k.Side].Gen.Stats.KilledCost + u.Cost end
			Gen.Learn(not k.Player and k.Class or nil, k.Cost, k.Cls, not u.Player and u.Class or nil, u.Cost, u.Cls, "u" .. k.Id)
			for _, s in ipairs(w.Sides) do s.Intel:Forget(u.Id) end
		end
	end
	-- Move: toward the order point; slowed while shooting.
	for _, u in ipairs(units) do
		local x, y = u.TX - u.Pos.x, u.TY - u.Pos.y
		local l = sqrt(x * x + y * y)
		local step = min(l, Sim.Speed * (u.Target and 0.4 or 1) * (u.Player and 1.5 or 1))
		if l > 1 then u.Pos.x, u.Pos.y = u.Pos.x + x / l * step, u.Pos.y + y / l * step end
		-- a cell left unhit is a safe passage (Unit:SlowField)
		local k = TW.Field.Key(u.Pos.x, u.Pos.y)
		if k ~= u.Cell then
			if u.Cell and (u.HitAt or -1) < u.CellIn and w.Sides[u.Side] then TW.Field.Pass(w.Sides[u.Side].Gen.LossCh, u.Cell) end
			u.Cell, u.CellIn = k, w.T
		end
	end
	-- Capture: one side alone on a zone takes it after CapTime.
	for _, z in ipairs(w.Zones) do
		local who, r2 = nil, z.Radius * z.Radius
		for _, u in ipairs(units) do
			if not u.Player and D2(u.Pos, z.Pos) < r2 then
				if who and who ~= u.Side then who = false break end
				who = who == nil and u.Side or who
			end
		end
		if who and who ~= z.Owner then
			z.Prog = z.Prog + 1
			if z.Prog >= Sim.CapTime then z.Owner, z.Prog = who, 0 end
		elseif who ~= false then z.Prog = 0 end
	end
	-- Economy and decisions.
	for s, me in ipairs(w.Sides) do
		local held = 0
		for _, z in ipairs(w.Zones) do if z.Owner == s then held = held + 1 end end
		me.Points = min(2500, me.Points + 5 + 2.5 * held)
		if w.T >= me.Think then
			me.Think = w.T + 4
			Think(w, s)
			Buy(w, s)
		end
	end
	if w.Player then w.Player(w) end
end

function Sim.Run(w, seconds) for _ = 1, seconds do Sim.Step(w) end end

function Sim.Held(w, s)
	local n = 0
	for _, z in ipairs(w.Zones) do if z.Owner == s then n = n + 1 end end
	return n
end

function Sim.Ratio(w, s) local m = w.Sides[s] return m.Killed / max(m.Lost, 1) end

return Sim
