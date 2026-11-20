-- Toy war for the headless general tests (tests/run_tests.lua): two sides on a zone graph, combat in cost units.
-- Each side sees the enemy only through its own PB.Intel memory (fog with decay); a player side is seen exactly.
-- Combat uses a hidden "true" effectiveness table (Sim.True), so the learned counter table has something real to find.

local Gen, Intel = PB.General, PB.Intel
local sqrt, max, min = math.sqrt, math.max, math.min
local Sim = {}

Sim.Price = { LT = 100, IFV = 150, MBT = 300, AA = 150, SPG = 200 }
Sim.Roles = { "LT", "IFV", "MBT", "AA", "SPG" }
Sim.Range, Sim.Speed, Sim.Dps, Sim.CapTime, Sim.MaxUnits = 2000, 450, 0.02, 10, 14
Sim.RangeOf = { SPG = 3000 } -- artillery outranges direct fire (in the game SPGs stop at their 2500 u standoff, sh_config)

-- True effectiveness of a class against a threat class: the seed (designer prior) unless a test overrides entries.
function Sim.True(W, Class, Cls)
	local O = W.TrueOverride and W.TrueOverride[Cls]
	if O and O[Class] then return O[Class] end
	if Class == "AIR" then return Cls == "light" and 0.8 or 0.6 end -- a player aircraft hits everything on the ground
	local S = Gen.Seed[Cls]
	return S and S[Class] or 0.3
end

-- Seven zones: a centre line and two flanks between homes at x = 0 and x = 24000.
function Sim.New(Opts)
	Opts = Opts or {}
	local W = { T = 0, Units = {}, NextId = 0, Zones = {}, TrueOverride = Opts.True, Sides = {}, Deaths = 0 }
	local L = { { 4000, 0, 1 }, { 12000, 0, 0 }, { 20000, 0, 2 }, { 8000, 7000, 0 }, { 16000, 7000, 0 }, { 8000, -7000, 0 }, { 16000, -7000, 0 } }
	for I, Z in ipairs(L) do W.Zones[I] = { Id = I, Pos = { x = Z[1], y = Z[2], z = 0 }, Radius = 700, Owner = Z[3], Prog = 0, Name = "z" .. I } end
	for S = 1, 2 do
		local Home = { x = S == 1 and 0 or 24000, y = 0, z = 0 }
		W.Sides[S] = { Home = Home, Points = Opts.Points or 600, Intel = Intel.New(), Killed = 0, Lost = 0, Buys = {}, LostBy = {},
			Naive = Opts.Naive == S, Gen = Gen.New({ Name = "side" .. S }), Think = 0 }
	end
	return W
end

function Sim.Spawn(W, Side, Class, Cost, Pos, Player)
	W.NextId = W.NextId + 1
	local U = { Id = W.NextId, Side = Side, Class = Class, Cost = Cost, HP = Cost, Player = Player,
		Pos = { x = Pos.x + (W.NextId % 5) * 60, y = Pos.y + (W.NextId % 3) * 60, z = 0 }, TX = Pos.x, TY = Pos.y }
	U.Cls = Player and Player or Gen.ThreatClass(Class, Cost)
	W.Units[#W.Units + 1] = U
	return U
end

local function D2(A, B) local X, Y = A.x - B.x, A.y - B.y return X * X + Y * Y end
local function Hostile(A, B) return A ~= B end

-- The world picture side S's general gets: own units exact, enemy units through its intel memory, players exact.
function Sim.View(W, S)
	local Me, Obs, Units, Zones = W.Sides[S], { W.Sides[S].Home }, {}, {}
	for _, U in ipairs(W.Units) do
		if U.Side == S then Obs[#Obs + 1] = U.Pos Units[#Units + 1] = { Id = U.Id, Cost = U.Cost, Class = U.Class, Pos = U.Pos, Ref = U } end
	end
	for _, Z in ipairs(W.Zones) do
		local Side = Z.Owner == 0 and 0 or Z.Owner == S and 1 or -1
		if Side == 1 then Obs[#Obs + 1] = Z.Pos end
		Zones[#Zones + 1] = { Id = Z.Id, Name = Z.Name, Pos = Z.Pos, Radius = Z.Radius, Owner = Side, Value = 1 }
	end
	for _, U in ipairs(W.Units) do
		if Hostile(U.Side, S) and (U.Player or Intel.Visible(U.Pos, Obs)) then Me.Intel:See(U.Id, U.Cls, U.Cost, U.Pos, W.T, U.Player and true or nil) end
	end
	Me.Intel:Sweep(W.T, Obs)
	local Threats = Me.Intel:Threats(W.T)
	Intel.ZoneEstimates(Zones, Threats)
	local Held = 0
	for _, Z in ipairs(W.Zones) do if Z.Owner == S then Held = Held + 1 end end
	return { Now = W.T, Home = Me.Home, Zones = Zones, Units = Units, Threats = Threats, Roles = Sim.Roles, Income = 5 + 2.5 * Held, AtCap = #Units >= Sim.MaxUnits,
		Foes = { W.Sides[3 - S].Home } }
end

-- The old commander's habit: every unit goes straight for the nearest zone it does not hold, alone if need be.
local function NaiveOrders(W, S)
	for _, U in ipairs(W.Units) do
		if U.Side == S then
			local Best, BD = nil, math.huge
			for _, Z in ipairs(W.Zones) do
				if Z.Owner ~= S then local D = D2(U.Pos, Z.Pos) if D < BD then Best, BD = Z, D end end
			end
			if Best then U.TX, U.TY = Best.Pos.x, Best.Pos.y end
		end
	end
end

local function Think(W, S)
	local Me = W.Sides[S]
	if Me.Naive then
		NaiveOrders(W, S)
		local Role = Sim.Roles[math.random(#Sim.Roles)]
		Me.Want = Role
		return
	end
	local R = Me.Gen:Think(Sim.View(W, S))
	Me.Want, Me.Plan = R.Want, R.Plan
	for _, O in ipairs(R.Orders) do
		local U = O.Unit.Ref
		U.TX, U.TY, U.Order, U.Task = O.X, O.Y, O.Type, O.Task
	end
	Me.Orders = (Me.Orders or 0) + #R.Orders
end

local function Buy(W, S)
	local Me, N = W.Sides[S], 0
	for _, U in ipairs(W.Units) do if U.Side == S then N = N + 1 end end
	local Role = Me.Want
	if not Role or N >= Sim.MaxUnits or Me.Points < Sim.Price[Role] then return end
	Me.Points = Me.Points - Sim.Price[Role]
	Me.Buys[Role] = (Me.Buys[Role] or 0) + 1
	Sim.Spawn(W, S, Role, Sim.Price[Role], Me.Home)
	Me.Want = nil -- one purchase per think, like the commander's one-in-the-pipe rule
end

--- One second of war.
function Sim.Step(W)
	W.T = W.T + 1
	local Units = W.Units
	-- Fire: each unit hits its nearest enemy in range.
	for _, U in ipairs(Units) do
		local R = Sim.RangeOf[U.Class] or Sim.Range
		local Best, BD = nil, R * R
		for _, O in ipairs(Units) do
			if Hostile(U.Side, O.Side) and O.HP > 0 then local D = D2(U.Pos, O.Pos) if D < BD then Best, BD = O, D end end
		end
		U.Target = Best
	end
	for _, U in ipairs(Units) do
		local T = U.Target
		if T then
			T.HP = T.HP - U.Cost * Sim.True(W, U.Class, T.Cls) * Sim.Dps
			if T.HP <= 0 and not T.Dead then T.Dead, T.Killer = true, U end
		end
	end
	for I = #Units, 1, -1 do
		local U = Units[I]
		if U.Dead then
			table.remove(Units, I)
			W.Deaths = W.Deaths + 1
			local K = U.Killer
			local Me = W.Sides[U.Side]
			if Me then Me.Lost, Me.LostBy[U.Task or "none"] = Me.Lost + U.Cost, (Me.LostBy[U.Task or "none"] or 0) + U.Cost end
			if W.Sides[K.Side] then W.Sides[K.Side].Killed = W.Sides[K.Side].Killed + U.Cost end
			-- the exchange book the engine keeps in sv_intel.lua's PB_UnitDied hook (feeds the learned assault threshold)
			if Me then Me.Gen.Stats.LostCost = Me.Gen.Stats.LostCost + U.Cost end
			if W.Sides[K.Side] then W.Sides[K.Side].Gen.Stats.KilledCost = W.Sides[K.Side].Gen.Stats.KilledCost + U.Cost end
			Gen.Learn(not K.Player and K.Class or nil, K.Cost, K.Cls, not U.Player and U.Class or nil, U.Cost, U.Cls, "u" .. K.Id)
			for _, S in ipairs(W.Sides) do S.Intel:Forget(U.Id) end
		end
	end
	-- Move: toward the order point; slowed while shooting.
	for _, U in ipairs(Units) do
		local X, Y = U.TX - U.Pos.x, U.TY - U.Pos.y
		local L = sqrt(X * X + Y * Y)
		local Step = min(L, Sim.Speed * (U.Target and 0.4 or 1) * (U.Player and 1.5 or 1))
		if L > 1 then U.Pos.x, U.Pos.y = U.Pos.x + X / L * Step, U.Pos.y + Y / L * Step end
	end
	-- Capture: one side alone on a zone takes it after CapTime.
	for _, Z in ipairs(W.Zones) do
		local Who, R2 = nil, Z.Radius * Z.Radius
		for _, U in ipairs(Units) do
			if not U.Player and D2(U.Pos, Z.Pos) < R2 then
				if Who and Who ~= U.Side then Who = false break end
				Who = Who == nil and U.Side or Who
			end
		end
		if Who and Who ~= Z.Owner then
			Z.Prog = Z.Prog + 1
			if Z.Prog >= Sim.CapTime then Z.Owner, Z.Prog = Who, 0 end
		elseif Who ~= false then Z.Prog = 0 end
	end
	-- Economy and decisions.
	for S, Me in ipairs(W.Sides) do
		local Held = 0
		for _, Z in ipairs(W.Zones) do if Z.Owner == S then Held = Held + 1 end end
		Me.Points = min(2500, Me.Points + 5 + 2.5 * Held)
		if W.T >= Me.Think then
			Me.Think = W.T + 4
			Think(W, S)
			Buy(W, S)
		end
	end
	if W.Player then W.Player(W) end
end

function Sim.Run(W, Seconds) for _ = 1, Seconds do Sim.Step(W) end end

function Sim.Held(W, S)
	local N = 0
	for _, Z in ipairs(W.Zones) do if Z.Owner == S then N = N + 1 end end
	return N
end

function Sim.Ratio(W, S) local M = W.Sides[S] return M.Killed / max(M.Lost, 1) end

return Sim
