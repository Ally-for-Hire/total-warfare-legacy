-- Infantry anti-armour targets: the shared list (Inf.ATTargets: TW vehicles and players' contraptions, rebuilt at most
-- once a second), what a squad may shoot (Inf.ATHostile), hunts, and damage attribution for infantry weapons.
-- Players' contraptions come from CFW (an ACF-3 requirement) with every call guarded: the vehicle or aircraft a player
-- sits in, plus big ACF contraptions players own. Hostility is decided per squad by TW.PlayerHostileTo (sv_factions.lua).

local CurTime, IsValid = CurTime, IsValid
local Inf = TW.Infantry
local UP = Vector(0, 0, 1)

local function Root(ent)
	for _ = 1, 8 do
		local parent = ent:GetParent()
		if not IsValid(parent) then break end
		ent = parent
	end
	return ent
end

-- Players' contraptions: the one a player sits in, plus big or armed ACF contraptions they own (CFW data; optional,
-- pcall).
local PlayerTargets, NextPlayerScan = {}, 0
function Inf.ConOf(ent) local ok, con = pcall(ent.CFW_GetContraption, ent) return ok and con or nil end
--- Armed: an ACF ammo crate with rounds left, on a contraption that has a gun or a rack to fire them.
function Inf.ConArmed(con)
	local byClass = istable(con.entsbyclass) and con.entsbyclass
	if not (byClass and (byClass.acf_gun or byClass.acf_rack) and byClass.acf_ammo) then return false end
	for crate in pairs(byClass.acf_ammo) do
		if IsValid(crate) and (tonumber(crate.Amount) or 0) > 0 then return true end
	end
	return false
end
--- Hostile-able player contraptions, rescanned every 2 s: { Key = contraption, Ent, Ply, Con, Role, Value, Escorts,
--- Manned, Armed }.
function Inf.PlayerTargets(now)
	if now < NextPlayerScan then return PlayerTargets end
	NextPlayerScan = now + 2
	PlayerTargets = {}
	local seen = {}
	local function Add(con, ent, ply, manned, armed)
		if seen[con] or ent.TW_Unit then return end
		seen[con] = true
		local mass = tonumber(con.totalMass) or 0
		if armed == nil then armed = Inf.ConArmed(con) end
		PlayerTargets[#PlayerTargets + 1] = { Key = con, Ent = Root(ent), Ply = ply, Con = con, Role = mass >= 20000 and "MBT" or "LT",
			Value = math.Clamp(mass / 100, 40, 500) * (manned and 1.5 or 1), Escorts = 0, Manned = manned, Armed = armed }
	end
	for _, ply in ipairs(player.GetAll()) do
		local veh = ply:Alive() and ply:InVehicle() and ply:GetVehicle()
		local con = IsValid(veh) and Inf.ConOf(veh)
		if con then Add(con, veh, ply, true) end
	end
	if CFW and istable(CFW.Contraptions) then
		local count = 0
		for con in pairs(CFW.Contraptions) do
			count = count + 1
			if count > 256 then break end
			local ent = istable(con.ents) and next(con.ents)
			local owner = IsValid(ent) and ent.CPPIGetOwner and ent:CPPIGetOwner()
			if IsValid(owner) and owner:IsPlayer() and not seen[con] and istable(con.entsbyclass) then
				local armed = Inf.ConArmed(con)
				if armed or (tonumber(con.totalMass) or 0) >= 3000
					and (con.entsbyclass.acf_engine or con.entsbyclass.acf_gun or con.entsbyclass.acf_turret) then
					Add(con, ent, owner, false, armed)
				end
			end
		end
	end
	return PlayerTargets
end

--- Whether Base's side fights player contraption target: its owner is hostile to Base (a side at war with theirs, or one
--- they provoked).
--- Never while NPCs ignore its owner (TW.IgnoresPlayer).
function Inf.ConHostileTo(target, base)
	local ply = target.Ply
	if not IsValid(ply) or TW.IgnoresPlayer(ply, base) then return false end
	return TW.PlayerHostileTo(ply, base)
end

-- Attribution: which infantry weapon hurt a TW unit (guided missile or ACF SWEP), so kills can be credited ------------
local function InfantryKind(inflictor, attacker)
	if IsValid(inflictor) and inflictor.TW_ATMissile then return "missile", inflictor.TW_ATM, inflictor.TW_ATM and inflictor.TW_ATM.Squad end
	local own = IsValid(inflictor) and (inflictor.Owner or inflictor:GetOwner())
	local squad = IsValid(own) and own.TW_Squad or IsValid(attacker) and attacker.TW_Squad
	if not squad then return end
	local class = IsValid(inflictor) and inflictor:GetClass() or ""
	-- ACF SWEP rounds name the weapon or the pack's acf_missile (gone already when its HEAT jet lands, so a launch in
	-- the last 8 s counts too); anything else a soldier does is HL2 small arms.
	local shooter = IsValid(own) and own or attacker
	local atMissile = IsValid(inflictor) and inflictor.TW_ATM or IsValid(shooter) and shooter.TW_SwepM
	if atMissile and CurTime() - atMissile.Born > 8 then atMissile = nil end
	if class == "acf_missile" or string.sub(class, 1, 10) == "weapon_acf" or (class == "" and atMissile) then return "swep", atMissile, squad end
	return "smallarms", nil, squad
end

local function Amount(result)
	if not (istable(result) and result.Compute) then return 0 end
	local ok, computed = pcall(result.Compute, result)
	return ok and istable(computed) and tonumber(computed.Damage) or 0
end

hook.Add("ACF_OnDamageEntity", "TW_InfantryAT", function(ent, result, dmgInfo)
	local unit = ent.TW_Unit
	if not (unit and unit.Alive and dmgInfo and dmgInfo.GetInflictor) then return end
	local kind, missile, squad = InfantryKind(dmgInfo:GetInflictor(), dmgInfo.GetAttacker and dmgInfo:GetAttacker())
	if not kind then return end
	local dmg = Amount(result)
	if kind ~= "smallarms" then unit.InfHit, unit.InfHitBy, unit.InfHitM = kind, squad and "s" .. tostring(squad.Id), missile end
	if missile then
		missile.Dmg = missile.Dmg + dmg
		if missile.Squad then missile.Squad.ATDmg = (missile.Squad.ATDmg or 0) + dmg end -- squad composition score (Inf.ComposeAT)
	end
	hook.Run("TW_ATDamage", unit, kind, dmg)
end)

hook.Add("TW_UnitDied", "TW_InfantryAT", function(unit)
	if not (unit.InfHit and unit.InfHitBy ~= nil and unit.LastBy == unit.InfHitBy) then return end -- the squad hit it last
	local missile = unit.InfHitM
	if missile then
		missile.Killed = true
		if missile.Squad then missile.Squad.ATKills = (missile.Squad.ATKills or 0) + 1 end
	end
	hook.Run("TW_ATKill", unit, unit.InfHit)
end)

-- Hunting: squads go after lone hostile vehicles on purpose (owner: little units deliberately kill solo big units) ------
--- Gives a squad a standoff order against the best lone hostile vehicle within Radius. Returns true when it hunts.
--- Lone = at most one friendly vehicle near it; value and loneliness decide, the goal is half the launch range away.
--- Leash: a hunt is anchored where it began; a target farther than Radius + HUNT_LEASH from that anchor is let go (a
--- vehicle that keeps backing off cannot drag the squad across the map one re-centred hunt at a time), and the squad
--- returns to its escort or capture duty. The first search is unchanged (the anchor is where the squad stands).
--- Hunters: at most HUNTERS squads of a side and its allies go after one vehicle; the rest keep to their own work.
--- Creatures hunt none: nothing they carry hurts a hull.
local HUNT_LEASH = 1500
Inf.HUNT_LEASH = HUNT_LEASH
Inf.HUNTERS = 2
local function Hunters(squad, target)
	local n, eyes = 0, TW.Sectors and TW.Sectors.Eyes
	for _, other in ipairs(Inf.Squads or {}) do
		local ours = other.Base == squad.Base or eyes and other.Base and squad.Base and eyes(other.Base) == eyes(squad.Base)
		local order = other ~= squad and ours and other.Order
		if order and order.Type == "hunt" and order.Target and order.Target.Key == target.Key then n = n + 1 end
	end
	return n
end
function Inf.Hunt(squad, now, radius)
	local lead = squad.Members and squad.Members[1]
	local from = squad.Pos or IsValid(lead) and lead:GetPos()
	if squad.Swarm or not (from and Inf.ATTargets) then return false end
	local anchor = squad.HuntAnchor or from
	local leash2 = (radius + HUNT_LEASH) ^ 2
	local best, bestScore
	for _, target in ipairs(Inf.ATTargets(now)) do
		local escorts = target.Escorts or 0
		if escorts <= 1 and target.P and target.P:DistToSqr(anchor) < leash2 and Inf.ATHostile(squad, target) and Hunters(squad, target) < Inf.HUNTERS then
			local dist = target.P:Distance(from)
			local score = dist < radius and (target.Value or 100) / (1 + escorts) * (1 - 0.5 * dist / radius)
			if score and (not bestScore or score > bestScore) then best, bestScore = target, score end
		end
	end
	if not best then squad.HuntAnchor = nil return false end
	squad.HuntAnchor = anchor
	local away = Vector(from.x - best.P.x, from.y - best.P.y, 0)
	local awayLen = away:Length()
	local stand = math.min(TW.ATAim.Standoff(TW.CV.ATRange:GetFloat(), best.Role), awayLen)
	local goal = awayLen > 1 and best.P + away * (stand / awayLen) or from
	local vel = best.V
	local spd = vel and math.sqrt(vel.x * vel.x + vel.y * vel.y) or 0
	if spd > 150 then -- ambush: wait beside its predicted path (on the squad's side) instead of chasing it
		local fut = best.P + Vector(vel.x, vel.y, 0) * math.min(6, awayLen / spd)
		local side = Vector(-vel.y / spd, vel.x / spd, 0)
		if side:Dot(from - fut) < 0 then side = -side end
		goal = fut + side * TW.ATAim.Standoff(TW.CV.ATRange:GetFloat(), best.Role)
	end
	if not (squad.Order and squad.Order.Type == "hunt" and squad.Order.Target == best and squad.Order.Pos:DistToSqr(goal) < 250 * 250) then
		Inf.SetOrder(squad, { Type = "hunt", Pos = goal, Target = best })
	end
	return true
end

-- Targets: { Key, Unit? , Ent?, Ply?, Con?, Role, Value, Escorts } ----------------------------------------------------
local function TEnt(target) if target.Unit then return target.Unit.Baseplate end return target.Ent end
local function TAlive(target)
	if target.Unit then return target.Unit.Alive and IsValid(target.Unit.Baseplate) end
	return IsValid(target.Ent) and (not target.Ply or IsValid(target.Ply))
end
local function TPos(target) return TEnt(target):WorldSpaceCenter() + UP * 24 end -- the aim point; TState adds velocity
local function TState(target)
	local ent = TEnt(target)
	local ph = ent:GetPhysicsObject()
	return TPos(target), IsValid(ph) and ph:GetVelocity() or ent:GetVelocity()
end
local function Hostile(squad, target)
	local base = squad.Base
	if not IsValid(base) then return false end
	if target.Unit then return TW.BasesHostile(base, target.Unit.Base) end
	return Inf.ConHostileTo(target, base)
end
-- Every hostile-able target this second, with loneliness counted once (shared by all soldiers and missiles).
local function BuildCands(now)
	local out, units = {}, TW.Units.All()
	for _, unit in ipairs(units) do
		-- a unit in its own base safe zone takes no ACF damage (sv_factions.lua) and does not fire: no target, no threat
		if unit.Alive and unit.Activated and IsValid(unit.Baseplate) and unit.Pos and not (unit.InSafe and TW.CV.SafeZone:GetBool()) then
			local target = unit.TW_ATTarget or { Key = unit, Unit = unit, Role = unit.Role, Value = unit.Price or 150 }
			unit.TW_ATTarget = target
			local escorts = 0
			for _, other in ipairs(units) do
				if other ~= unit and other.Alive and other.Base == unit.Base and other.Pos and other.Pos:DistToSqr(unit.Pos) < 1500 * 1500 then escorts = escorts + 1 end
			end
			target.Escorts = escorts
			out[#out + 1] = target
		end
	end
	for _, target in ipairs(Inf.PlayerTargets(now)) do if TAlive(target) then out[#out + 1] = target end end
	for _, target in ipairs(out) do target.P, target.V = TState(target) end
	Inf.ATCands, Inf.ATCandsAt = out, now
	return out
end
--- Shared target list, rebuilt at most once a second. Inf.ATHostile(Squad, T) says whether a squad may shoot it.
function Inf.ATTargets(now) if now - (Inf.ATCandsAt or -1) < 1 then return Inf.ATCands end return BuildCands(now) end
Inf.ATHostile, Inf.ATEnt, Inf.ATAlive, Inf.ATState, Inf.ATPos = Hostile, TEnt, TAlive, TState, TPos

-- Sight and air checks shared by the soldiers and their missiles (world only: brushes block, props do not, except a
-- wreck hulk, which stands in the way like a wall: sv_memory.lua M.HulkBlocks).
local Trace = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local TraceOut = Trace.output
local function Visible(from, to)
	if TW.Strike and TW.Strike.Blocks(from, to) then return false end -- smoke screens (sv_strike.lua)
	Trace.start, Trace.endpos = from, to
	util.TraceLine(Trace)
	if TraceOut.Hit then return false end
	local memory = TW.Memory
	return not (memory and memory.HulkBlocks and memory.HulkBlocks(from, to))
end
local function Airborne(pos)
	Trace.start, Trace.endpos = pos, pos - UP * 300
	util.TraceLine(Trace)
	return not TraceOut.Hit
end
Inf.ATVisible, Inf.ATAirborne = Visible, Airborne
