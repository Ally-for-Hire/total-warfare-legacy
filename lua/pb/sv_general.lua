-- The general: one faction's strategy layer (docs/GENERAL.md). Pure Lua, no engine calls, so two generals can fight
-- headless in tests/run_tests.lua. Each Think reads a world picture in cost units (built by sv_intel.lua) and returns
-- orders for its units, what to buy next and a plan label. Every choice is scored as expected value per cost risked.

PB = PB or {}
PB.General = PB.General or {}
local Gen = PB.General
local max, min, sqrt, huge = math.max, math.min, math.sqrt, math.huge

Gen.Cfg = {
	ReserveFrac = 0.25, ReserveMinUnits = 5, -- share of the army held back; joins the main body when it defends our zone.
	                                          -- Under 5 units a reserve only splits a force too small to win anything
	AssaultRatio = 1.5,   -- gathered strength over the (effective) enemy estimate before an assault launches (fallback)
	AssaultRatios = { 1.2, 1.5, 2 }, -- candidates for the learned threshold (Gen.Assault, per map file): cost efficiency
	MinCost = 150,        -- smallest force sent anywhere
	DefendRatio = 1.5,    -- a local defence brings 1.5x the threat, or does not go
	LocalFrac = 0.3, LocalReach = 5000, -- local defence: threats up to 30 % of the army, from units within reach
	FallbackRatio = 0.9,  -- an attacking wave under 0.9x of what it faces regroups at the rally point (sim: 0.7 traded 0.58, 0.9 traded 1.00)
	PressureFrac = 0.2, ProbeCost = 60, -- cheap units take empty zones and probe faded enemy zones
	AssaultMax = 300,     -- an assault that has not taken its objective by then ends as a failure and stages again
	GatherR = 1000, RallyMin = 1800, StageMax = 240, MinCommit = 25, SwitchMargin = 1.35,
	ZoneWorth = 400, KillWorth = 0.5, -- a held zone pays on; destroyed enemy cost is rebought, so it counts half
	DistScale = 9000, Patience = 90, MoveTol = 600,
	SafeNear = 1500, SafeFar = 5000, -- threat kernel for rally, reserve and hunt sizing
	EvadeRatio = 1.2,                 -- a waiting unit falls back when the reachable enemy exceeds 1.2x our cost around it
	EvadeFightD = 2000,               -- ...unless an enemy is already this close: running under fire costs more than fighting
	-- Formations (Gen.Slot): assault wedge on the objective, staging line abreast at the rally. Sim, 24 seeds vs the rusher
	-- with scouting: wedge alone exchange 0.53 -> 0.80 (zone margin +74 -> +50); the line cost zones (docs/GENERAL.md).
	FormLine = false, FormWedge = true, FormSpacing = 300,
	Scout = true, ScoutD = 2500,                    -- while the main body stages, one light tank watches the objective from this far out
	-- Stalemate: every failed assault on an objective takes FailPenalty off its utility, halving every FailHalf s, so the
	-- general stops feeding waves into the one objective it cannot take and tries another (it may come back later).
	Stalemate = true, FailPenalty = 150, FailHalf = 180,
	-- No progress: a side that has not launched for NoProgress s and cannot grow (at its unit cap: waiting will not raise
	-- its strength) attacks with what it has gathered instead of staging forever (live soak: the losing side held 0 zones
	-- for over an hour). Forced launches teach the assault threshold nothing (Stats.Forced).
	ForceProgress = true, NoProgress = 300,
	Support = true, SupportD = 2200,                  -- an SPG in a wave with direct-fire vehicles holds this far back from the objective
	HuntAge = 8, HuntMin = 90, HuntTol = 2000, -- contacts seen in the last 8 s worth 90+ are hunt objectives; re-order a chase per 2000 moved
}

-- Threat classes (what the enemy is) and our classes (vehicle roles plus infantry squads).
Gen.Classes = { "inf", "light", "armor", "heavy", "arty", "air" }
-- Designer prior: how cost-efficiently our class trades against a threat class (0.5 = even trade at equal cost).
Gen.Seed = {
	inf   = { IFV = 0.7, LT = 0.6, INF = 0.55, AA = 0.5, SPG = 0.45, MBT = 0.4, Transport = 0.3 },
	light = { MBT = 0.65, IFV = 0.6, INF = 0.55, LT = 0.5, SPG = 0.45, AA = 0.4, Transport = 0.1 },
	armor = { INF = 0.6, SPG = 0.6, MBT = 0.55, IFV = 0.35, LT = 0.3, AA = 0.15, Transport = 0.05 },
	heavy = { INF = 0.65, SPG = 0.6, MBT = 0.45, IFV = 0.25, LT = 0.2, AA = 0.1, Transport = 0.05 },
	arty  = { LT = 0.7, IFV = 0.6, MBT = 0.5, INF = 0.4, SPG = 0.4, AA = 0.3, Transport = 0.2 },
	air   = { AA = 0.85, INF = 0.5, IFV = 0.3, LT = 0.2, MBT = 0.1, SPG = 0.05, Transport = 0.05 },
}
Gen.Counter = Gen.Counter or PB.Adapt.New({ Name = "counter", Decay = 0.97 })
-- Assault threshold, learned per map (the adapt file is per map): outcome = cost exchange of the assault plus whether it
-- took the objective. A dense city wants a different margin than an open field.
Gen.Assault = Gen.Assault or PB.Adapt.New({ Name = "assault ratio", Decay = 0.9 })
local VS = {}
for _, C in ipairs(Gen.Classes) do VS[C] = "vs:" .. C end

function Gen.ThreatClass(Role, Cost)
	if Role == "INF" then return "inf" end
	if Role == "SPG" then return "arty" end
	if Role == "MBT" then return (Cost or 0) >= 400 and "heavy" or "armor" end
	return "light"
end

--- Learned effectiveness of our class against a threat class (0..1).
function Gen.Eff(Role, Cls)
	local S = Gen.Seed[Cls]
	return Gen.Counter:Estimate(VS[Cls] or "vs:?", Role, S and S[Role] or 0.3)
end

--- One kill: the killer's class did well against the victim's class, the victim's class badly against the killer's.
--- Weighted by cost: killing something pricier counts fully, a cheap unit dying to an expensive one counts little.
function Gen.Learn(KillerRole, KillerCost, KillerCls, VictimRole, VictimCost, VictimCls, Src)
	local W = max(0.2, min(1, (VictimCost or 1) / max(KillerCost or 1, 1)))
	if KillerRole and VS[VictimCls] then Gen.Counter:Report(VS[VictimCls], KillerRole, 1, Src, W) end
	if VictimRole and VS[KillerCls] then Gen.Counter:Report(VS[KillerCls], VictimRole, 0, Src, W) end
end

-- Effectiveness multiplier of a class against a zone's enemy mix (1 = even).
local function Mult(Role, Mix, Total)
	if Total <= 0 then return 1 end
	local M = 0
	for C, Cost in pairs(Mix) do M = M + Cost * Gen.Eff(Role, C) end
	return max(0.1, min(2, M / Total / 0.5))
end

local function D2(A, B) local X, Y = A.x - B.x, A.y - B.y return X * X + Y * Y end

local G = {}
G.__index = G

function Gen.New(Opts)
	local S = setmetatable({ Groups = {}, Of = {}, Last = {}, NextGroup = 0, Name = "?", Log = function() end, Abandoned = {},
		Owned = {}, LostAt = {}, Slot = {}, NextSlot = 0,
		Stats = { Thinks = 0, Plans = {}, Groups = 0, Assaults = 0, Fallbacks = 0, Abandons = 0, Switches = 0, Orders = 0, MinLaunchRatio = huge,
			ResSamples = 0, ResHeld = 0, KilledCost = 0, LostCost = 0, RallyMoves = 0, Evades = 0, Supports = 0, Scouts = 0 } }, G)
	for K, V in pairs(Opts or {}) do S[K] = V end
	S.Cfg = setmetatable(Opts and Opts.Cfg or {}, { __index = Gen.Cfg })
	return S
end

function G:NewGroup(Task, Target)
	self.NextGroup = self.NextGroup + 1
	local Gr = { Id = self.NextGroup, Task = Task, Target = Target, Members = {}, Cost = 0, N = 0, State = "stage", Since = self.Now }
	self.Groups[Gr.Id] = Gr
	self.Stats.Groups = self.Stats.Groups + 1
	return Gr
end

function G:Assign(U, Gr)
	local Old = self.Of[U.Id]
	if Old == Gr then return end
	if Old then Old.Members[U.Id] = nil Old.Cost, Old.N = Old.Cost - U.Cost, Old.N - 1 end
	self.Of[U.Id] = Gr
	if Gr then Gr.Members[U.Id] = U Gr.Cost, Gr.N = Gr.Cost + U.Cost, Gr.N + 1 end
end

function G:Release(Gr, Free)
	for _, U in pairs(Gr.Members) do self.Of[U.Id] = nil Free[#Free + 1] = U end
	Gr.Members, Gr.Cost, Gr.N = {}, 0, 0
	if Gr ~= self.Main and Gr ~= self.Reserve then self.Groups[Gr.Id] = nil end
end

-- Emits an order only when it differs from the unit's last one (every order costs a repath).
function G:Order(Out, U, Type, Zone, P, Spread, Task, Tol)
	local Slot = self.Slot[U.Id]
	if not Slot then self.NextSlot = self.NextSlot + 1 Slot = self.NextSlot self.Slot[U.Id] = Slot end
	local A = Slot * 2.39996 -- golden angle on a slot that never changes: members spread instead of stacking
	local X, Y = P.x + math.cos(A) * Spread, P.y + math.sin(A) * Spread
	local L, ZId = self.Last[U.Id], Zone and Zone.Id -- zone tables are rebuilt every think: compare ids
	if L and L.Type == Type and L.Zone == ZId and L.Task == Task and (L.X - X) ^ 2 + (L.Y - Y) ^ 2 < (Tol or self.Cfg.MoveTol) ^ 2 then return end
	self.Last[U.Id] = { Type = Type, Zone = ZId, X = X, Y = Y, Task = Task }
	self.Stats.Orders = self.Stats.Orders + 1
	Out[#Out + 1] = { Unit = U, Type = Type, Zone = Zone, X = X, Y = Y, Z = P.z or 0, Task = Task }
end

--- Formation slot K of N (Cfg.Formations): "line" is a line abreast across Dir centred on C; "wedge" puts slot 1 at C
--- and pairs 2/3, 4/5, ... in widening rows behind it. Dir is a unit vector (Dx, Dy) toward the enemy. Returns x, y.
function Gen.Slot(Kind, Cx, Cy, Dx, Dy, K, N, Sp)
	local Px, Py = -Dy, Dx
	if Kind == "line" then
		local O = (K - (N + 1) / 2) * Sp
		return Cx + Px * O, Cy + Py * O
	end
	local Row = math.floor(K / 2)
	local Side = K % 2 == 0 and -1 or 1
	return Cx - Dx * Row * Sp + Px * Side * Row * Sp, Cy - Dy * Row * Sp + Py * Side * Row * Sp
end

--- Ranks of the kept ids by cost (heaviest first: the strongest vehicle takes the point), ties by id. Fills Rank, returns N.
local RankIds = {}
local function RankByCost(Members, Keep, Rank)
	for I = #RankIds, 1, -1 do RankIds[I] = nil end
	for UId, U in pairs(Members) do if Keep(UId, U) then RankIds[#RankIds + 1] = UId end end
	table.sort(RankIds, function(A, B)
		local CA, CB = Members[A].Cost, Members[B].Cost
		if CA ~= CB then return CA > CB end
		return A < B
	end)
	for I, UId in ipairs(RankIds) do Rank[UId] = I end
	return #RankIds
end

-- Expected net value (gain minus expected losses, in cost units) of the main body taking (or, for our own zone,
-- holding) Z with up to F of offensive force, discounted by the wait to gather enough and by travel. Absolute, not per
-- cost: the whole main body moves, so small grabs are left to pressure units and big trades are judged by what they net.
function G:Utility(Z, F, W, Mz)
	local Cfg = self.Cfg
	local E = Z.Enemy / max(Mz, 0.1) -- enemy strength in our cost units, after how well our mix answers its mix
	local Need = max(Cfg.MinCost, E * (self.Ratio or Cfg.AssaultRatio))
	local Commit = max(Need, min(F, Need * 1.5))
	local R = Commit / max(E, 1)
	local P = R * R / (1 + R * R)
	local LossWin = R > 1 and Commit * (1 - sqrt(1 - 1 / (R * R))) or Commit -- Lanchester square: winner's losses
	local Gain = P * (Cfg.ZoneWorth * (Z.Value or 1) * (Z.Owner == -1 and 1.6 or Z.Owner == 1 and 1.3 or 1) + Z.Enemy * (Z.KillWorth or Cfg.KillWorth))
	local Loss = P * LossWin + (1 - P) * 0.5 * Commit
	local Wait = max(0, Need - F) / max(W.Income or 1, 0.5)
	local Travel = sqrt(D2(W.Home, Z.Pos)) / Cfg.DistScale
	return (Gain - Loss) / (1 + Wait / Cfg.Patience) / (1 + Travel), Need, E
end

-- Enemy cost that can reach point P soon: full inside Near, fading linearly to zero Far beyond it (same kernel as intel).
function G:ThreatAt(W, P)
	local Near, Far, Sum = self.Cfg.SafeNear, self.Cfg.SafeFar, 0
	for _, T in ipairs(W.Threats or {}) do
		local D = sqrt(D2(T.Pos, P))
		if D < Near + Far then Sum = Sum + T.Cost * min(1, 1 - (D - Near) / Far) end
	end
	return Sum
end

-- A point behind our zone Z (toward home), so a staged group does not sit on the zone the enemy is driving for.
local function Behind(Z, H)
	local X, Y = H.x - Z.Pos.x, H.y - Z.Pos.y
	local L = sqrt(X * X + Y * Y)
	local K = L > 1 and min(Z.Radius * 1.5, L) / L or 0
	return { x = Z.Pos.x + X * K, y = Z.Pos.y + Y * K, z = Z.Pos.z }
end

-- Staging point: behind our zone nearest the target (not on top of it) where the enemy that could reach it is under
-- half our group (Cost), else 55 % of the way from home, else home itself.
function G:RallyFor(T, W, Cost)
	local Best, BestD, Safe = nil, huge, max(Cost or 0, 1) * 0.5
	for _, Z in ipairs(W.Zones) do
		if Z.Owner == 1 and (Z.Contact or Z.Enemy) <= 0 then
			local D = D2(Z.Pos, T.Pos)
			if D < BestD and D > self.Cfg.RallyMin ^ 2 and self:ThreatAt(W, Behind(Z, W.Home)) <= Safe then Best, BestD = Z, D end
		end
	end
	if Best then return Behind(Best, W.Home), Best end
	local H = W.Home
	local P = { x = H.x + (T.Pos.x - H.x) * 0.55, y = H.y + (T.Pos.y - H.y) * 0.55, z = H.z + ((T.Pos.z or 0) - (H.z or 0)) * 0.55 }
	if self:ThreatAt(W, P) <= Safe then return P, nil end
	return H, nil
end

function G:Centroid(Gr, Default)
	local X, Y, Z, N = 0, 0, 0, 0
	for _, U in pairs(Gr.Members) do X, Y, Z, N = X + U.Pos.x, Y + U.Pos.y, Z + (U.Pos.z or 0), N + 1 end
	if N == 0 then return Default end
	return { x = X / N, y = Y / N, z = Z / N }
end

local PoolCost = { free = 1, pressure = 1.3, reserve = 2, assault = 3 }

--- Picks the assault threshold for a new objective (learned per map, Gen.Assault).
function G:PickRatio()
	local Opts = {}
	for I, R in ipairs(self.Cfg.AssaultRatios) do Opts[I] = { Key = tostring(R), Prior = R == self.Cfg.AssaultRatio and 0.6 or 0.5 } end
	local K = Gen.Assault:Choose(self.Ctx or "assault", Opts)
	return tonumber(K) or self.Cfg.AssaultRatio
end

--- Failed assaults on objective Id still remembered now (each one's weight halves every FailHalf s).
function G:FailWeight(Id)
	local F = self.Failed and self.Failed[Id]
	if not F then return 0 end
	return F.N * 0.5 ^ ((self.Now - F.At) / self.Cfg.FailHalf)
end

--- An assault ended (taken, fell back, or the objective vanished): teach the threshold what it bought, cost exchange first.
function G:EndAssault(Main, Took)
	if Main.Target ~= nil then
		self.Failed = self.Failed or {}
		if Took then self.Failed[Main.Target] = nil
		else
			self.Failed[Main.Target] = { N = self:FailWeight(Main.Target) + 1, At = self.Now }
			self.Stats.Failures = (self.Stats.Failures or 0) + 1
		end
	end
	if not Main.K0 then return end
	if not Main.Learn then Main.K0, Main.L0 = nil, nil return end
	local K, L = self.Stats.KilledCost - Main.K0, self.Stats.LostCost - Main.L0
	local Out = K + L > 0 and (0.65 * K / (K + L) + 0.35 * (Took and 1 or 0)) or (Took and 0.8 or 0.3)
	Gen.Assault:Report(self.Ctx or "assault", tostring(Main.Ratio or self.Cfg.AssaultRatio), Out, "gen:" .. tostring(self.Name), 1)
	self.Stats.AssaultOut = (self.Stats.AssaultOut or 0) + 1
	Main.K0, Main.L0 = nil, nil
end

function G:Think(W)
	local Cfg, Now, Stats = self.Cfg, W.Now, self.Stats
	self.Now = Now
	Stats.Thinks = Stats.Thinks + 1
	local Zones, Units, Out = W.Zones, W.Units, {}
	local ById, ZById, Army, NArmy, Free, ByRole = {}, {}, 0, 0, {}, {}
	for _, U in ipairs(Units) do
		if not U.Busy and not U.Fixed then
			ById[U.Id], Army, NArmy = U, Army + U.Cost, NArmy + 1
			ByRole[U.Class] = (ByRole[U.Class] or 0) + U.Cost
		end
	end
	for _, Z in ipairs(Zones) do ZById[Z.Id] = Z end
	-- Hunts: every fresh contact is also a candidate objective, sized by all the enemy that could join that fight, so an
	-- isolated unit (a straggler, a lone big tank, a player who drove ahead) is worth the main body's time.
	local Hunts = {}
	for _, T in ipairs(W.Threats or {}) do
		if T.Age <= Cfg.HuntAge and T.Cost >= Cfg.HuntMin then
			local L = self:ThreatAt(W, T.Pos)
			local H = { Id = "h" .. tostring(T.Key), Name = "hunt " .. T.Cls, Pos = T.Pos, Radius = 600, Owner = 0, Value = 0,
				Contact = L, Enemy = L, EnemyCls = { [T.Cls] = L }, Hunt = true, KillWorth = T.Player and 1 or 0.75 } -- removes a raider, but is no substitute for holding ground
			Hunts[#Hunts + 1] = H
			ZById[H.Id] = H
		end
	end

	-- Sync groups with who is still alive and orderable.
	for Id, Gr in pairs(self.Groups) do
		local Cost, N = 0, 0
		for UId in pairs(Gr.Members) do
			local U = ById[UId]
			if U and self.Of[UId] == Gr then Gr.Members[UId] = U Cost, N = Cost + U.Cost, N + 1 else Gr.Members[UId] = nil end
		end
		Gr.Cost, Gr.N = Cost, N
		if Gr.Wave then for UId in pairs(Gr.Wave) do if not ById[UId] or self.Of[UId] ~= Gr then Gr.Wave[UId] = nil end end end
		if N == 0 and Gr ~= self.Main and Gr ~= self.Reserve then self.Groups[Id] = nil end
	end
	for UId in pairs(self.Of) do if not ById[UId] then self.Of[UId] = nil end end
	for UId in pairs(self.Last) do if not ById[UId] then self.Last[UId], self.Slot[UId] = nil, nil end end
	for _, U in ipairs(Units) do if ById[U.Id] and not self.Of[U.Id] then Free[#Free + 1] = U end end

	-- How well each of our classes answers each objective's enemy mix, and our whole army against it.
	local function Answer(Z)
		local M, Mix = 0, {}
		for Role, C in pairs(ByRole) do
			local X = Mult(Role, Z.EnemyCls or {}, Z.Enemy)
			Mix[Role] = X
			M = M + C * X
		end
		Z.Mz, Z.MArmy = Mix, Army > 0 and M / Army or 1
	end
	for _, Z in ipairs(Zones) do Answer(Z) end
	for _, H in ipairs(Hunts) do Answer(H) end
	local function Eff(U, Z) return U.Cost * (Z.Mz[U.Class] or 1) end

	self.Reserve = self.Reserve or self:NewGroup("reserve")
	self.Main = self.Main or self:NewGroup("assault")
	local Res, Main = self.Reserve, self.Main
	self.Ratio = Main.Ratio or Cfg.AssaultRatio

	-- 1. Local defence: a small threat to a zone we hold is answered by nearby spare units (never the main body), with
	-- enough to win or not at all. Anything bigger becomes a main-effort objective (concentrated, staged) or is let go.
	local Threatened = {}
	for _, Z in ipairs(Zones) do
		Z.Contact = Z.Contact or Z.Enemy
		if Z.Owner == 1 and Z.Contact > 0 then Threatened[#Threatened + 1] = Z end
		if Z.Owner == -1 and self.Owned[Z.Id] == 1 then self.LostAt[Z.Id] = Now end
		self.Owned[Z.Id] = Z.Owner
	end
	table.sort(Threatened, function(A, B) return A.Enemy * (A.Value or 1) > B.Enemy * (B.Value or 1) end)
	local LocalCap = max(Cfg.MinCost, Army * Cfg.LocalFrac)
	local Defending = {}
	for Id, Gr in pairs(self.Groups) do
		if Gr.Task == "defend" then
			local Z = ZById[Gr.Target]
			if not Z or Z.Owner ~= 1 or Z.Contact <= 0 or Z.Enemy * Cfg.DefendRatio > LocalCap * 1.5 then self:Release(Gr, Free) else Defending[Gr.Target] = Gr end
		end
	end
	for _, Z in ipairs(Threatened) do
		local Gr = Defending[Z.Id]
		local Have = 0
		if Gr then for _, U in pairs(Gr.Members) do Have = Have + Eff(U, Z) end end
		local Need = Z.Enemy * Cfg.DefendRatio
		if Have < Need and Need <= LocalCap and Z.Id ~= Main.Target then
			local Cands = {}
			for _, U in ipairs(Free) do if not self.Of[U.Id] then Cands[#Cands + 1] = { U, "free" } end end
			for _, O in pairs(self.Groups) do
				if O.Task == "pressure" or O == Res then
					for _, U in pairs(O.Members) do Cands[#Cands + 1] = { U, O == Res and "reserve" or "pressure" } end
				end
			end
			local Potential = Have
			for _, C in ipairs(Cands) do
				local D = sqrt(D2(C[1].Pos, Z.Pos))
				if D < Cfg.LocalReach then Potential = Potential + Eff(C[1], Z) end
				C[3] = D * PoolCost[C[2]]
			end
			if Potential >= Need then
				Gr = Gr or self:NewGroup("defend", Z.Id)
				Defending[Z.Id] = Gr
				table.sort(Cands, function(A, B) return A[3] < B[3] end)
				for _, C in ipairs(Cands) do
					if Have >= Need then break end
					if C[3] < Cfg.LocalReach * PoolCost[C[2]] then
						self:Assign(C[1], Gr)
						Have = Have + Eff(C[1], Z)
					end
				end
			end
		end
	end

	-- 2. Reserve: a share of the army waits near home; surplus beyond 1.5x the share goes back to work.
	local PrevT = Main.Target and ZById[Main.Target]
	local Breaking = PrevT and PrevT.Owner == 1 and (PrevT.Contact or 0) > 0 -- the main body defends: the reserve joins it
	local Known = W.Threats and #W.Threats > 0 -- a reserve backs us against a known enemy, not against nothing
	if not Known then for _, Z in ipairs(Zones) do if Z.Enemy > 0 then Known = true break end end end
	local ResWant = NArmy >= Cfg.ReserveMinUnits and Known and not Breaking and Army * Cfg.ReserveFrac or 0
	local ResPos, ResSafe = W.Home, max(ResWant, Res.Cost, 1) * 0.8
	for _, Z in ipairs(Zones) do
		if Z.Owner == 1 and Z.Contact <= 0 and (ResPos == W.Home or D2(Z.Pos, W.Home) < D2(ResPos, W.Home)) then
			local P = Behind(Z, W.Home)
			if self:ThreatAt(W, P) <= ResSafe then ResPos = P end
		end
	end
	if Res.Cost > ResWant * 1.5 + 1 then
		for _, U in pairs(Res.Members) do
			if Res.Cost <= ResWant * 1.2 then break end
			self:Assign(U, nil)
			Free[#Free + 1] = U
		end
	end
	for _, U in ipairs(Free) do
		if Res.Cost >= ResWant then break end
		if not self.Of[U.Id] then self:Assign(U, Res) end
	end
	if Res.Cost < ResWant * 0.6 and Main.State == "stage" then -- rebuild a spent reserve from the waiting main body
		for _, U in pairs(Main.Members) do
			if Res.Cost >= ResWant then break end
			self:Assign(U, Res)
		end
	end
	if ResWant > 0 then
		Stats.ResSamples = Stats.ResSamples + 1
		if Res.Cost >= ResWant * 0.6 then Stats.ResHeld = Stats.ResHeld + 1 end
	end

	-- 3. Main effort: choose the objective with the best expected net value; stick to it unless clearly beaten.
	local Off = Army - Res.Cost
	for _, Gr in pairs(Defending) do Off = Off - Gr.Cost end
	local Best, BestU, BestNeed, MaxE = nil, -huge, 0, 0
	for _, Z in ipairs(Zones) do
		if Z.Owner == -1 then MaxE = max(MaxE, Z.Enemy) end
		if Z.Owner ~= 1 or (Z.Contact > 0 and not Defending[Z.Id]) then
			Z.U, Z.Need = self:Utility(Z, Off, W, Z.MArmy)
			if Cfg.Stalemate and self.Failed then Z.U = Z.U - Cfg.FailPenalty * self:FailWeight(Z.Id) end
			if Z.U ~= Z.U and not self.NaNSeen then -- NaN never beats BestU: the general would silently pick nothing
				self.NaNSeen = true
				self.Log(string.format("NaN utility at %s: enemy %s, mix %s, offence %s, income %s, ratio %s", tostring(Z.Name or Z.Id),
					tostring(Z.Enemy), tostring(Z.MArmy), tostring(Off), tostring(W.Income), tostring(self.Ratio)))
			end
			if Z.U > BestU then Best, BestU, BestNeed = Z, Z.U, Z.Need end
		end
	end
	for _, H in ipairs(Hunts) do
		H.U, H.Need = self:Utility(H, Off, W, H.MArmy)
		if H.U > BestU then Best, BestU, BestNeed = H, H.U, H.Need end
	end
	-- Threatened zones neither defended nor chosen are let go on purpose (units are worth more than a lost fight).
	for _, Z in ipairs(Threatened) do
		if Defending[Z.Id] or Z == Best or Z.Id == Main.Target then self.Abandoned[Z.Id] = nil
		elseif not self.Abandoned[Z.Id] then
			self.Abandoned[Z.Id] = true
			Stats.Abandons = Stats.Abandons + 1
			self.Log(string.format("let %s go (enemy %.0f; not worth the units now)", tostring(Z.Name or Z.Id), Z.Enemy))
		end
	end
	local Cur = Main.Target and ZById[Main.Target]
	if Cur and Cur.Owner == 1 and Cur.Contact <= 0 then
		self.Log(string.format("took %s", tostring(Cur.Name or Cur.Id)))
		self:EndAssault(Main, true)
		Main.Target, Main.State, Main.Wave, Cur = nil, "stage", nil, nil
	end
	if Cur and not Cur.U then Cur = nil Main.Target = nil self:EndAssault(Main, false) end
	if Best and (not Cur or (Main.State == "stage" and Best ~= Cur and Now - Main.Since >= Cfg.MinCommit and BestU > Cur.U * Cfg.SwitchMargin + 0.05)) then
		if Cur then Stats.Switches = Stats.Switches + 1 end
		Main.Target, Main.State, Main.Since, Main.Wave = Best.Id, "stage", Now, nil
		Main.Learn = not Best.Hunt -- a fresh contact is hunted now or never: fixed margin, and it teaches nothing
		Main.Ratio = Main.Learn and self:PickRatio() or Cfg.AssaultRatio
		self.Ratio = Main.Ratio
		if Best.Hunt then Main.Rally, Main.RallyZone = self:Centroid(Main, ResPos), nil -- strike from where the body is
		else Main.Rally, Main.RallyZone = self:RallyFor(Best, W, Main.Cost) end
		Cur = Best
		self.Log(string.format("objective %s (enemy est %.0f, need %.0f, offence %.0f, value %.0f)", tostring(Best.Name or Best.Id), Best.Enemy, BestNeed, Off, BestU))
	end

	-- 4. Pressure: cheap units take empty zones and probe enemy zones whose estimate has faded, for tempo and intel.
	local PressCost = 0
	local Pressed = {}
	for _, Gr in pairs(self.Groups) do
		if Gr.Task == "pressure" then
			local Z = ZById[Gr.Target]
			if not Z or Z.Owner == 1 or Z.Enemy > Cfg.ProbeCost * 2 or Z == Cur then self:Release(Gr, Free) else PressCost, Pressed[Z.Id] = PressCost + Gr.Cost, true end
		end
	end
	-- Front first: the open zones nearest the line where both sides meet (equal distance from our home and the nearest
	-- enemy base) get the probes, so small fights start early in the middle instead of in corners nobody contests.
	local Front = Zones
	if W.Foes and W.Foes[1] then
		Front = {}
		for I, Z in ipairs(Zones) do
			local F = huge
			for _, B in ipairs(W.Foes) do F = min(F, D2(Z.Pos, B)) end
			Front[I] = Z
			local Lean = sqrt(D2(Z.Pos, W.Home)) - sqrt(F) -- > 0: on the enemy's half, where their reinforcements arrive first
			Z.FrontD = Lean > 0 and Lean * (Cfg.FrontLean or 3) or -Lean
		end
		table.sort(Front, function(A, B) return A.FrontD < B.FrontD end)
	end
	for _, Z in ipairs(Front) do
		if PressCost >= Army * Cfg.PressureFrac then break end
		if Z.Owner ~= 1 and Z.Enemy <= Cfg.ProbeCost and Z ~= Cur and not Pressed[Z.Id] then
			local Pick, PickS = nil, huge
			for _, U in ipairs(Free) do
				if not self.Of[U.Id] then
					local S = U.Cost * ((U.Class == "LT" or U.Class == "Transport" or U.Class == "IFV") and 0.7 or 1) + sqrt(D2(U.Pos, Z.Pos)) / 20
					if S < PickS then Pick, PickS = U, S end
				end
			end
			if not Pick then break end
			self:Assign(Pick, self:NewGroup("pressure", Z.Id))
			PressCost, Pressed[Z.Id] = PressCost + Pick.Cost, true
		end
	end

	-- 5. Everything else joins the main effort (it stages first: no unit is fed into a fight on its own).
	for _, U in ipairs(Free) do if not self.Of[U.Id] then self:Assign(U, Main) end end

	if Cur then
		local _, Need, E = self:Utility(Cur, Off, W, Cur.MArmy)
		if Main.State == "stage" and not Cur.Hunt and self:ThreatAt(W, Main.Rally) > max(Main.Cost, 1) * 0.8 then
			Main.Rally, Main.RallyZone = self:RallyFor(Cur, W, Main.Cost) -- a stronger enemy is coming to the staging area
			Stats.RallyMoves = Stats.RallyMoves + 1
		end
		local Rally = Main.Rally
		if Main.State == "stage" then
			-- Scouting: the main body's light tank (lowest id: stable across thinks) watches the objective while the rest
			-- gather; what it sees feeds the side's contact memory and so the estimate the assault decision uses. It
			-- counts as gathered and goes with the wave.
			local Scout
			if Cfg.Scout and not Cur.Hunt then
				for UId, U in pairs(Main.Members) do if U.Class == "LT" and (not Scout or UId < Scout) then Scout = UId end end
			end
			Main.Scout = Scout
			local Got, GotN = 0, 0
			for UId, U in pairs(Main.Members) do
				if UId == Scout or D2(U.Pos, Rally) < Cfg.GatherR ^ 2 then Got, GotN = Got + U.Cost, GotN + 1 end
			end
			local Open = E <= 0 and Cur.Contact <= 0 -- nothing known to fight there: no need to mass, everyone goes now
			if Open and Main.N > 0 then Got, GotN = Main.Cost, Main.N end
			local Force = Cfg.ForceProgress and W.AtCap and not Open and Got > 0 and GotN >= min(2, Main.N) and Got < Need
				and Now - (Main.LastGo or Main.Since) > Cfg.NoProgress
			if Force or (Got >= Need and GotN >= min(2, Main.N) and (Open or Got >= 0.75 * Main.Cost or Now - Main.Since > Cfg.StageMax)) then
				Main.State, Main.LaunchCost, Main.Wave, Main.GoSince = "go", Got, {}, Now
				Main.K0, Main.L0 = Stats.KilledCost, Stats.LostCost
				for UId, U in pairs(Main.Members) do if Open or UId == Scout or D2(U.Pos, Rally) < Cfg.GatherR ^ 2 then Main.Wave[UId] = true end end
				Main.Scout, Main.LastGo, Main.Forced = nil, Now, Force or nil
				Stats.Assaults = Stats.Assaults + 1
				if Force then
					Stats.Forced = (Stats.Forced or 0) + 1
					Main.Learn = false -- a launch under the threshold on purpose: it must not teach the threshold
					self.Log(string.format("NO PROGRESS: assault %s with %d units anyway (%.0f vs est %.0f, at the unit cap)", tostring(Cur.Name or Cur.Id), GotN, Got, E))
				else
					Stats.MinLaunchRatio = min(Stats.MinLaunchRatio, Got / max(E, 1))
					Stats.MinLaunchMargin = min(Stats.MinLaunchMargin or huge, Got / max(E, 1) / self.Ratio) -- >= 1: never under the threshold
					self.Log(string.format("ASSAULT %s with %d units (%.0f vs est %.0f, ratio %.2f)", tostring(Cur.Name or Cur.Id), GotN, Got, E, Got / max(E, 1)))
				end
			end
		else
			local Wave = 0
			for UId in pairs(Main.Wave) do Wave = Wave + ById[UId].Cost end
			if Now - (Main.GoSince or Main.Since) > Cfg.AssaultMax and next(Main.Wave) then
				-- A wave that lives but never gets there (blocked, lost, pinned): bounded, like every other attempt.
				Main.State, Main.Since, Main.Wave = "stage", Now, nil
				Stats.AssaultTimeouts = (Stats.AssaultTimeouts or 0) + 1
				self:EndAssault(Main, false)
				self.Log(string.format("assault on %s ran out of time; regrouping", tostring(Cur.Name or Cur.Id)))
			-- A forced wave (no progress) went in under strength on purpose: it falls back only once it has lost half of
			-- what it launched with, not at once (live: the first forced wave turned back on the next think).
			elseif (Main.Forced and Wave < (Main.LaunchCost or 0) * 0.5) or (not Main.Forced and Wave < E * Cfg.FallbackRatio) or not next(Main.Wave) then -- an emptied wave regroups even against nothing
				Main.State, Main.Since, Main.Wave = "stage", Now, nil
				Stats.Fallbacks = Stats.Fallbacks + 1
				self:EndAssault(Main, false)
				self.Log(string.format("fall back from %s to regroup (%.0f left vs %.0f)", tostring(Cur.Name or Cur.Id), Wave, E))
			end
		end
	end

	-- Orders. A waiting unit (reserve, or staging) that a stronger enemy can reach falls back home instead of being
	-- overrun where it stands: O(waiting units x (units + threats)), a few hundred distance checks.
	local function Evade(U)
		local Near, Mine = Cfg.SafeNear ^ 2, 0
		for _, O in ipairs(Units) do if D2(O.Pos, U.Pos) < Near then Mine = Mine + O.Cost end end
		if self:ThreatAt(W, U.Pos) <= Mine * Cfg.EvadeRatio then return false end
		local Close = Cfg.EvadeFightD ^ 2
		for _, T in ipairs(W.Threats or {}) do if T.Age < 3 and D2(T.Pos, U.Pos) < Close then return false end end
		if not (self.Last[U.Id] and self.Last[U.Id].Task == "evade") then Stats.Evades = Stats.Evades + 1 end
		self:Order(Out, U, "hold", nil, W.Home, 500, "evade")
		return true
	end
	for _, Gr in pairs(self.Groups) do
		local Z = Gr.Target and ZById[Gr.Target]
		-- Combined arms: a wave that has direct-fire vehicles keeps its artillery back on the rally side of the objective
		-- (SupportD away), firing onto it, instead of driving the SPGs into the zone with the rest.
		local Line = false
		if Gr == Main and Z and Main.State == "go" and Cfg.Support then
			for UId, U in pairs(Gr.Members) do if Main.Wave[UId] and U.Class ~= "SPG" and U.Class ~= "INF" then Line = true break end end
		end
		-- Formations: the staging body forms a line abreast at the rally facing the objective; the assault wave a wedge on
		-- the objective, point toward the enemy. Support SPGs and the scout keep their own posts; hunts stay loose.
		local Rank, NForm, Fx, Fy = nil, 0, 0, 0
		if Gr == Main and Z and Main.Rally and (Cfg.FormLine or Cfg.FormWedge) and not Z.Hunt then
			Fx, Fy = Z.Pos.x - Main.Rally.x, Z.Pos.y - Main.Rally.y
			local L = max(sqrt(Fx * Fx + Fy * Fy), 1)
			Fx, Fy = Fx / L, Fy / L
			Rank = {}
			if Main.State == "go" then
				NForm = RankByCost(Gr.Members, function(UId, U) return Main.Wave[UId] and not (Line and U.Class == "SPG") end, Rank)
			else
				NForm = RankByCost(Gr.Members, function(UId) return UId ~= Main.Scout end, Rank)
			end
		end
		for UId, U in pairs(Gr.Members) do
			if Gr == Res then if not Evade(U) then self:Order(Out, U, "hold", nil, ResPos, 350, "reserve") end
			elseif Gr.Task == "defend" then
				local P = Z.Pos
				if Z.ThreatPos then
					local DX, DY = Z.ThreatPos.x - P.x, Z.ThreatPos.y - P.y
					local L = max(sqrt(DX * DX + DY * DY), 1)
					P = { x = P.x + DX / L * Z.Radius * 0.55, y = P.y + DY / L * Z.Radius * 0.55, z = P.z }
				end
				self:Order(Out, U, "defend", Z, P, Z.Radius * 0.3, "defend")
			elseif Gr.Task == "pressure" then self:Order(Out, U, "capture", Z, Z.Pos, Z.Radius * 0.3, "pressure")
			elseif Gr == Main then
				if Line and U.Class == "SPG" and Main.Wave[UId] and not Z.Hunt then
					local From = Main.Rally or U.Pos
					local DX, DY = From.x - Z.Pos.x, From.y - Z.Pos.y
					local L = max(sqrt(DX * DX + DY * DY), 1)
					local K = min(Cfg.SupportD, L) / L
					local N = #Out
					self:Order(Out, U, "hold", Z, { x = Z.Pos.x + DX * K, y = Z.Pos.y + DY * K, z = Z.Pos.z }, 300, "support")
					if #Out > N then Stats.Supports = Stats.Supports + 1 end
				elseif Z and Main.State == "go" and Main.Wave[UId] then
					local Type = Z.Owner == 1 and "defend" or Z.Contact > 0 and "attack" or "capture"
					local K = Cfg.FormWedge and Rank and Rank[UId]
					if K then
						local Cx, Cy = Z.Pos.x + Fx * Z.Radius * 0.2, Z.Pos.y + Fy * Z.Radius * 0.2 -- the point just past the centre
						-- The last row stays inside the zone (0.8 of its radius), or the rear of the wedge could never capture.
						local Sp = min(Cfg.FormSpacing, Z.Radius * 0.8 / max(math.floor(NForm / 2), 1))
						local X, Y = Gen.Slot("wedge", Cx, Cy, Fx, Fy, K, NForm, Sp)
						self:Order(Out, U, Type, Z, { x = X, y = Y, z = Z.Pos.z }, 0, "assault")
					else
						self:Order(Out, U, Type, Z, Z.Pos, Z.Radius * 0.35, "assault", Z.Hunt and Cfg.HuntTol or nil)
					end
				elseif Evade(U) then -- a stronger enemy within reach: Evade ordered it home
				elseif Z and Main.State == "stage" and UId == Main.Scout and Main.Rally then
					local DX, DY = Main.Rally.x - Z.Pos.x, Main.Rally.y - Z.Pos.y
					local L = max(sqrt(DX * DX + DY * DY), 1)
					local K = min(Cfg.ScoutD, L * 0.6) / L
					local N = #Out
					self:Order(Out, U, "hold", Z, { x = Z.Pos.x + DX * K, y = Z.Pos.y + DY * K, z = Z.Pos.z }, 300, "scout")
					if #Out > N then Stats.Scouts = Stats.Scouts + 1 end
				elseif Cfg.FormLine and Rank and Rank[UId] then
					-- The line stays inside the gather radius (0.8 of it each side), or its flanks would never count as gathered.
					local Sp = min(Cfg.FormSpacing, 1.6 * Cfg.GatherR / max(NForm - 1, 1))
					local X, Y = Gen.Slot("line", Main.Rally.x, Main.Rally.y, Fx, Fy, Rank[UId], NForm, Sp)
					self:Order(Out, U, "hold", Main.RallyZone, { x = X, y = Y, z = Main.Rally.z or 0 }, 0, "stage")
				else self:Order(Out, U, "hold", Main.RallyZone, Main.Rally or ResPos, 400, "stage") end
			end
		end
	end

	-- What to buy: the threat class with the most uncovered cost, answered by what has worked best against it.
	local Threat, Cover, ByPly = {}, {}, {}
	for _, T in ipairs(W.Threats or {}) do
		Threat[T.Cls] = (Threat[T.Cls] or 0) + T.Cost * (T.Player and 1.25 or 1)
		if T.Player then ByPly[T.Cls] = (ByPly[T.Cls] or 0) + T.Cost * 1.25 end
	end
	for _, U in ipairs(Units) do
		if not U.Busy then for C in pairs(Threat) do Cover[C] = (Cover[C] or 0) + U.Cost * Gen.Eff(U.Class, C) * 2 end end
	end
	local WantCls, Gap = nil, 0
	for _, C in ipairs(Gen.Classes) do
		local D = (Threat[C] or 0) - (Cover[C] or 0)
		if D > Gap then WantCls, Gap = C, D end
	end
	if not WantCls then
		local Mix, Top = Cur and Cur.EnemyCls or {}, 0
		for C, V in pairs(Mix) do if V > Top then WantCls, Top = C, V end end
		WantCls = WantCls or "light"
	end
	local Opts = {}
	for _, Role in ipairs(W.Roles or {}) do Opts[#Opts + 1] = { Key = Role, Prior = Gen.Seed[WantCls][Role] or 0.3 } end
	local Want = Gen.Counter:Choose(VS[WantCls], Opts)

	local DefCost = 0
	for _, Gr in pairs(Defending) do DefCost = DefCost + Gr.Cost end
	local Countering = Gap > Army * 0.3 and (ByPly[WantCls] or 0) > 0.5 * Threat[WantCls]
	local Go = Cur and Main.State == "go"
	local Plan = (DefCost > Army * 0.3 or Go and Cur.Owner == 1) and "defend"
		or Countering and not Go and "counter"
		or not Cur and "hold"
		or Go and (Cur.Owner == -1 and Now - (self.LostAt[Cur.Id] or -huge) < 180 and "retake"
			or Cur.Owner == -1 and Cur.Enemy < 0.5 * MaxE and "flank" or "assault")
		or Off < BestNeed and "build-up" or "stage"
	Stats.Plans[Plan] = (Stats.Plans[Plan] or 0) + 1
	self.Plan, self.Want, self.WantCls, self.Army, self.ResCost = Plan, Want, WantCls, Army, Res.Cost
	return { Orders = Out, Want = Want, WantCls = WantCls, Plan = Plan, Target = Cur, Rally = Main.RallyZone, Army = Army, Reserve = Res.Cost, Defending = Defending }
end
