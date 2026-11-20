-- Intel: each general's picture of the enemy, in cost units (docs/GENERAL.md).
-- Players are known exactly (the generals are omniscient about players: they can bring anything); enemy AI units are
-- known only while one of our units, zones or the base can see them, and fade once unseen (fog with decay).
-- The memory core is pure Lua (tests drive it headless); Intel.World is the engine side the commander calls.

PB = PB or {}
PB.Intel = PB.Intel or {}
local Intel = PB.Intel
local max, min, huge = math.max, math.min, math.huge

Intel.Cfg = { Sight = 4500, HalfLife = 60, Forget = 240, ZoneReach = 2.2, OwnReach = 3, Influence = 5000 }

local M = {}
M.__index = M

function Intel.New() return setmetatable({ Mem = {} }, M) end

--- Records a sighting. Player contacts are re-seen every think, so they never fade.
function M:See(Key, Cls, Cost, Pos, Now, Player)
	local E = self.Mem[Key]
	if not E then E = {} self.Mem[Key] = E end
	E.Cls, E.Cost, E.x, E.y, E.z, E.Seen, E.Player = Cls, Cost, Pos.x, Pos.y, Pos.z or 0, Now, Player
end

function M:Forget(Key) self.Mem[Key] = nil end

--- Negative information: a remembered contact whose last position we can see now but that was not seen is gone from there.
function M:Sweep(Now, Observers, Sight)
	local S2 = (Sight or Intel.Cfg.Sight) ^ 2
	for K, E in pairs(self.Mem) do
		if E.Seen < Now then
			for _, O in ipairs(Observers) do
				local X, Y = O.x - E.x, O.y - E.y
				if X * X + Y * Y < S2 * 0.36 then self.Mem[K] = nil break end -- well inside sight: we would have seen it
			end
		end
	end
end

--- Threat list: seen contacts at full cost, unseen ones halved every HalfLife seconds and dropped after Forget.
function M:Threats(Now)
	local Out, Cfg = {}, Intel.Cfg
	for K, E in pairs(self.Mem) do
		local Age = Now - E.Seen
		if Age > Cfg.Forget then self.Mem[K] = nil
		else Out[#Out + 1] = { Key = K, Cls = E.Cls, Cost = E.Cost * 0.5 ^ (Age / Cfg.HalfLife), Pos = E, Player = E.Player, Age = Age } end
	end
	return Out
end

--- True when any observer is within sight of the position.
function Intel.Visible(Pos, Observers, Sight)
	local S2 = (Sight or Intel.Cfg.Sight) ^ 2
	for _, O in ipairs(Observers) do
		local X, Y = O.x - Pos.x, O.y - Pos.y
		if X * X + Y * Y < S2 then return true end
	end
	return false
end

--- Fills each zone's Contact (enemy cost on or near it), Enemy (Contact plus what can join the fight soon: cost within
--- Influence is weighted down linearly with distance, so a roaming army a few seconds away counts), EnemyCls (Enemy
--- per class) and ThreatPos. Our own zones look further out (approaches). O(zones x threats), a few hundred numbers.
function Intel.ZoneEstimates(Zones, Threats)
	local Cfg = Intel.Cfg
	local Far = Cfg.Influence
	for _, Z in ipairs(Zones) do
		local R = Z.Radius * (Z.Owner == 1 and Cfg.OwnReach or Cfg.ZoneReach)
		local R2, Out2, C, E, Mix, X, Y = R * R, (R + Far) ^ 2, 0, 0, {}, 0, 0
		for _, T in ipairs(Threats) do
			local DX, DY = T.Pos.x - Z.Pos.x, T.Pos.y - Z.Pos.y
			local D2 = DX * DX + DY * DY
			if D2 < Out2 then
				local Cost = T.Cost
				if D2 < R2 then C = C + Cost else Cost = Cost * (1 - (math.sqrt(D2) - R) / Far) end
				E = E + Cost
				Mix[T.Cls] = (Mix[T.Cls] or 0) + Cost
				X, Y = X + T.Pos.x * Cost, Y + T.Pos.y * Cost
			end
		end
		Z.Contact, Z.Enemy, Z.EnemyCls = C, E, Mix
		Z.ThreatPos = E > 0 and { x = X / E, y = Y / E, z = Z.Pos.z } or nil
	end
end

-- Engine side ------------------------------------------------------------------------------------------------------

Intel.ByBase = Intel.ByBase or setmetatable({}, { __mode = "k" })

function Intel.For(Base)
	local I = Intel.ByBase[Base]
	if not I then I = Intel.New() Intel.ByBase[Base] = I end
	return I
end

-- Raw ACF cost of the cheapest enabled library vehicle: player contraptions are priced on the same scale as V.Price.
local Cheapest, CheapestAt = 1, -1
local function CheapestRaw(Now)
	if Now < CheapestAt then return Cheapest end
	CheapestAt, Cheapest = Now + 30, huge
	for _, O in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		local C = O.Enabled and ((O.Profile and O.Profile.Cost and O.Profile.Cost > 0 and O.Profile.Cost) or O.MetaCost)
		if C and C > 0 and C < Cheapest then Cheapest = C end
	end
	if Cheapest == huge then Cheapest = 1 end
	return Cheapest
end

local TrOut = {}
local Tr = { output = TrOut }

--- Exact threat profile of a player: on foot, or the contraption they sit in (cost, guns, mass, airborne), weighted by
--- the kills they have made on PB units (proven threat). Re-measured every 5 s; position is always current.
function Intel.PlayerThreat(P, Now)
	local C = P.PB_Threat
	if not C then C = { Next = 0 } P.PB_Threat = C end
	C.Pos = P:GetPos()
	if Now < C.Next then return C end
	C.Next = Now + 5
	local Cost, Cls = 40, "inf"
	local Veh = P:GetVehicle()
	if IsValid(Veh) then
		local Con = Veh.CFW_GetContraption and Veh:CFW_GetContraption()
		local Mass, Cal, Guns, Racks, Raw, N = 0, 0, 0, 0, 0, 0
		if Con then
			for Ent in pairs(Con.ents or {}) do
				N = N + 1
				if N > 600 then break end -- bounded: a huge dupe is already known to be huge
				local Ph = IsValid(Ent) and Ent:GetPhysicsObject()
				if Ph and IsValid(Ph) then Mass = Mass + Ph:GetMass() end
			end
			local ByClass = Con.entsbyclass or {}
			for Gun in pairs(ByClass.acf_gun or {}) do if IsValid(Gun) then Guns, Cal = Guns + 1, max(Cal, tonumber(Gun.Caliber) or 0) end end
			for _ in pairs(ByClass.acf_rack or {}) do Racks = Racks + 1 end
			local CS = ACF and ACF.Contraption and ACF.Contraption.CostSystem
			if CS and CS.CalcCostsFromContraption then
				local Ok, V = pcall(CS.CalcCostsFromContraption, Con)
				if Ok and isnumber(V) and V == V then Raw = V end
			end
		end
		if Raw <= 0 then Raw = Mass / 100 + Cal * 3 end -- same fallback as V.Profile
		Cost = math.Clamp(100 * Raw / CheapestRaw(Now), 40, 5000) + Racks * 40
		local Pos = Veh:GetPos()
		Tr.start, Tr.endpos, Tr.mask = Pos, Pos - Vector(0, 0, 2000), MASK_SOLID_BRUSHONLY
		util.TraceLine(Tr)
		if not TrOut.Hit or Pos.z - TrOut.HitPos.z > 350 then C.AirUntil = Now + 30 end
		Cls = (C.AirUntil or 0) > Now and "air" or Cost >= 400 and "heavy" or (Cost >= 200 or Cal >= 75) and "armor" or "light"
		C.Mass, C.Cal, C.Guns, C.Racks = Mass, Cal, Guns, Racks
	end
	C.Cost, C.Cls = Cost * (1 + 0.15 * min(P.PB_Kills or 0, 6)), Cls
	return C
end

local function Income(Base)
	local Diff = PB.Difficulty[math.Clamp(Base:GetDifficulty(), 1, 4)]
	return (5 + 2.5 * Base:GetZonesHeld()) * Diff.Income * Base:GetIncomeMult()
end

--- Builds the general's world picture for one base. Mine = that base's vehicle units, Roles = classes it can buy.
-- Pings (sv_escort.lua pb_ping): a player of a side marks a zone; for PING_FOR s that side's general values it PING_VALUE
-- times as much (Gain scales with Value in General:Utility), so it pushes for it when the trade is worth it, not blindly.
Intel.PING_VALUE, Intel.PING_FOR = 2.5, 120
Intel.Pings = Intel.Pings or setmetatable({}, { __mode = "k" })
function Intel.Ping(Base, Zone, Now) Intel.Pings[Base] = { Zone = Zone, Until = Now + Intel.PING_FOR } end
function Intel.PingedZone(Base, Now)
	local P = Intel.Pings[Base]
	if P and Now < P.Until and IsValid(P.Zone) then return P.Zone end
end

function Intel.World(Base, Mine, Roles)
	local I, Now, Inf = Intel.For(Base), CurTime(), PB.Infantry
	local Home = Base:GetPos()
	local Obs, Units, Zones = { Home }, {}, {}
	local Pinged = Intel.PingedZone(Base, Now)
	for _, U in ipairs(Mine) do
		if U.Alive and U.Pos then
			Obs[#Obs + 1] = U.Pos
			Units[#Units + 1] = { Id = U.Id, Cost = U.Price or 100, Class = U.Role, Pos = U.Pos, Ref = U,
				Busy = not U.Activated or (U.Order and U.Order.Type == "retreat") or nil }
		end
	end
	local SquadCost = Inf and Inf.Price and Inf.Price() or 45
	for _, Sq in ipairs(Inf and Inf.ForBase(Base) or {}) do
		if Sq.Pos then Obs[#Obs + 1] = Sq.Pos Units[#Units + 1] = { Id = "s" .. Sq.Id, Cost = SquadCost, Class = "INF", Pos = Sq.Pos, Fixed = true } end
	end
	for _, Z in ipairs(PB.Zones.All()) do
		local Owner = Z:GetOwnerBase()
		local Side = not IsValid(Owner) and 0 or PB.BasesHostile(Owner, Base) and -1 or 1
		if Side == 1 then Obs[#Obs + 1] = Z:GetPos() end
		Zones[#Zones + 1] = { Id = Z:EntIndex(), Ent = Z, Name = Z.GetZoneName and Z:GetZoneName() or nil, Pos = Z:GetPos(), Radius = Z:GetRadius(), Owner = Side,
			Value = Z == Pinged and Intel.PING_VALUE or 1 }
	end

	for _, U in ipairs(PB.Units.All()) do
		if U.Alive and U.Pos and PB.BasesHostile(U.Base, Base) and Intel.Visible(U.Pos, Obs) then
			I:See(U.Id, PB.General.ThreatClass(U.Role, U.Price), U.Price or 100, U.Pos, Now)
		end
	end
	for _, Sq in ipairs(Inf and Inf.All() or {}) do
		if Sq.Pos and PB.BasesHostile(Sq.Base, Base) and Intel.Visible(Sq.Pos, Obs) then
			I:See("s" .. Sq.Id, "inf", SquadCost * #Sq.Members / max(PB.CV.SquadSize:GetInt(), 1), Sq.Pos, Now)
		end
	end
	for _, P in ipairs(player.GetAll()) do
		if P:Alive() and PB.PlayerHostileTo(P, Base) then
			local T = Intel.PlayerThreat(P, Now)
			I:See("p" .. P:UserID(), T.Cls, T.Cost, T.Pos, Now, true)
		end
	end
	I:Sweep(Now, Obs)
	local Threats = I:Threats(Now)
	Intel.ZoneEstimates(Zones, Threats)
	local Foes = {} -- enemy bases are fixed, visible structures: every general knows where they are
	for _, B in ipairs(PB.ActiveBases and PB.ActiveBases() or {}) do
		if B ~= Base and PB.BasesHostile(B, Base) then Foes[#Foes + 1] = B:GetPos() end
	end
	-- At the cap: the commander buys nothing more (this base's own cap, the global governor-scaled one, or its fair share of it), so waiting
	-- will not strengthen the army (sv_commander.lua refuses a purchase on either).
	local Own = 0
	for _, U in ipairs(Units) do if U.Class ~= "INF" then Own = Own + 1 end end
	local Global = PB.Gov and PB.Gov.MaxUnits and PB.Gov.MaxUnits() or (PB.CV.MaxUnits and PB.CV.MaxUnits:GetInt()) or math.huge
	local AtCap = (Base.GetMaxUnits and Own >= Base:GetMaxUnits()) or (PB.Units and PB.Units.All and #PB.Units.All() >= Global)
		or (PB.Commander and PB.Commander.OverShare and PB.Commander.OverShare(Base, Own)) or false
	return { Now = Now, Home = Home, Zones = Zones, Units = Units, Threats = Threats, Roles = Roles, Income = Income(Base), Foes = Foes,
		AtCap = AtCap }
end

-- A dead unit leaves every memory at once (its killer's side saw it die). The death also teaches the counter table
-- (killer class did well against the victim's, the victim's did badly against the killer's) and books the exchange,
-- in cost units, for both generals. A PB unit killed by a player credits that player (proven-threat weighting).
local function GenOf(Base) return IsValid(Base) and Base.PBState and Base.PBState.General end

hook.Add("PB_UnitDied", "PB_Intel", function(U, Killer)
	for _, I in pairs(Intel.ByBase) do I:Forget(U.Id) end
	local Gen = PB.General
	if not Gen or not U.Role then return end
	local Cost, Cls = U.Price or 100, Gen.ThreatClass(U.Role, U.Price)
	local Mine = GenOf(U.Base)
	if Mine then Mine.Stats.LostCost = Mine.Stats.LostCost + Cost end
	if Killer and Killer.Role then
		local Theirs = GenOf(Killer.Base)
		if Theirs then Theirs.Stats.KilledCost = Theirs.Stats.KilledCost + Cost end
		Gen.Learn(Killer.Role, Killer.Price, Gen.ThreatClass(Killer.Role, Killer.Price), U.Role, Cost, Cls, "unit:" .. tostring(Killer.Id))
		return
	end
	local P = U.PB_LastPly
	if IsValid(P) and CurTime() - (U.PB_LastPlyAt or 0) < 15 then
		P.PB_Kills = (P.PB_Kills or 0) + 1
		local T = P.PB_Threat
		Gen.Learn(nil, T and T.Cost or 40, T and T.Cls or "inf", U.Role, Cost, Cls, "ply:" .. tostring(P:UserID()))
	end
end)

-- A PB unit that kills a player: its class answered that player's class (players are priced like vehicles).
hook.Add("PlayerDeath", "PB_Intel", function(Ply, Inflictor, Attacker)
	local K = (IsValid(Inflictor) and Inflictor.PB_Unit) or (IsValid(Attacker) and Attacker.PB_Unit)
	if not K or not K.Role or not PB.General then return end
	local T = Ply.PB_Threat
	local Theirs = GenOf(K.Base)
	if Theirs then Theirs.Stats.KilledCost = Theirs.Stats.KilledCost + (T and T.Cost or 40) end
	PB.General.Learn(K.Role, K.Price, PB.General.ThreatClass(K.Role, K.Price), nil, T and T.Cost or 40, T and T.Cls or "inf", "unit:" .. tostring(K.Id))
end)

-- Who among the players hurt a PB unit (ACF attributes damage to the gun's owner): used for proven-threat weighting.
hook.Add("ACF_OnDamageEntity", "PB_Intel", function(Ent, _, DmgInfo)
	local Victim = Ent.PB_Unit
	if not Victim or not DmgInfo or not DmgInfo.GetAttacker then return end
	local A = DmgInfo:GetAttacker()
	if IsValid(A) and A:IsPlayer() then Victim.PB_LastPly, Victim.PB_LastPlyAt = A, CurTime() end
end)
