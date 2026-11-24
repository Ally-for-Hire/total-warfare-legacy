-- Infantry anti-armour targets: the shared list (Inf.ATTargets: PB vehicles and players' contraptions, rebuilt at most
-- once a second), what a squad may shoot (Inf.ATHostile), hunts, and damage attribution for infantry weapons.
-- Players' contraptions come from CFW (an ACF-3 requirement) with every call guarded: the vehicle or aircraft a player
-- sits in, plus big ACF contraptions players own. Hostility is decided per squad by PB.PlayerHostileTo (sv_factions.lua).

local CurTime, IsValid = CurTime, IsValid
local Inf = PB.Infantry
local UP = Vector(0, 0, 1)

local function Root(e)
	for _ = 1, 8 do
		local p = e:GetParent()
		if not IsValid(p) then break end
		e = p
	end
	return e
end

-- Players' contraptions: the one a player sits in, plus big or armed ACF contraptions they own (CFW data; optional,
-- pcall).
local PlayerTargets, NextPlayerScan = {}, 0
function Inf.ConOf(e) local ok, con = pcall(e.CFW_GetContraption, e) return ok and con or nil end
--- Armed: an ACF ammo crate with rounds left, on a contraption that has a gun or a rack to fire them.
function Inf.ConArmed(con)
	local by = istable(con.entsbyclass) and con.entsbyclass
	if not (by and (by.acf_gun or by.acf_rack) and by.acf_ammo) then return false end
	for crate in pairs(by.acf_ammo) do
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
		if seen[con] or ent.PB_Unit then return end
		seen[con] = true
		local mass = tonumber(con.totalMass) or 0
		if armed == nil then armed = Inf.ConArmed(con) end
		PlayerTargets[#PlayerTargets + 1] = { Key = con, Ent = Root(ent), Ply = ply, Con = con, Role = mass >= 20000 and "MBT" or "LT",
			Value = math.Clamp(mass / 100, 40, 500) * (manned and 1.5 or 1), Escorts = 0, Manned = manned, Armed = armed }
	end
	for _, p in ipairs(player.GetAll()) do
		local veh = p:Alive() and p:InVehicle() and p:GetVehicle()
		local con = IsValid(veh) and Inf.ConOf(veh)
		if con then Add(con, veh, p, true) end
	end
	if CFW and istable(CFW.Contraptions) then
		local n = 0
		for con in pairs(CFW.Contraptions) do
			n = n + 1
			if n > 256 then break end
			local e = istable(con.ents) and next(con.ents)
			local owner = IsValid(e) and e.CPPIGetOwner and e:CPPIGetOwner()
			if IsValid(owner) and owner:IsPlayer() and not seen[con] and istable(con.entsbyclass) then
				local armed = Inf.ConArmed(con)
				if armed or (tonumber(con.totalMass) or 0) >= 3000
					and (con.entsbyclass.acf_engine or con.entsbyclass.acf_gun or con.entsbyclass.acf_turret) then
					Add(con, e, owner, false, armed)
				end
			end
		end
	end
	return PlayerTargets
end

--- Whether Base's side fights player contraption T: its owner is hostile to Base, or (pb_armed_hostile) it is armed
--- and its owner has joined no side. Owners in a side are fought by the sides hostile to theirs, as players are.
--- Never while NPCs ignore its owner (PB.IgnoresPlayer).
function Inf.ConHostileTo(t, base)
	local ply = t.Ply
	if not IsValid(ply) or PB.IgnoresPlayer(ply) then return false end
	if PB.PlayerHostileTo(ply, base) then return true end
	return t.Armed and PB.CV.ArmedHostile:GetBool() and not PB.PlayerBase(ply) or false
end

-- Attribution: which infantry weapon hurt a PB unit (guided missile or ACF SWEP), so kills can be credited ------------
local function InfantryKind(infl, att)
	if IsValid(infl) and infl.PB_ATMissile then return "missile", infl.PB_ATM, infl.PB_ATM and infl.PB_ATM.Squad end
	local own = IsValid(infl) and (infl.Owner or infl:GetOwner())
	local squad = IsValid(own) and own.PB_Squad or IsValid(att) and att.PB_Squad
	if not squad then return end
	local class = IsValid(infl) and infl:GetClass() or ""
	-- ACF SWEP rounds name the weapon or the pack's acf_missile (gone already when its HEAT jet lands, so a launch in
	-- the last 8 s counts too); anything else a soldier does is HL2 small arms.
	local shooter = IsValid(own) and own or att
	local sm = IsValid(infl) and infl.PB_ATM or IsValid(shooter) and shooter.PB_SwepM
	if sm and CurTime() - sm.Born > 8 then sm = nil end
	if class == "acf_missile" or string.sub(class, 1, 10) == "weapon_acf" or (class == "" and sm) then return "swep", sm, squad end
	return "smallarms", nil, squad
end

local function Amount(result)
	if not (istable(result) and result.Compute) then return 0 end
	local ok, r = pcall(result.Compute, result)
	return ok and istable(r) and tonumber(r.Damage) or 0
end

hook.Add("ACF_OnDamageEntity", "PB_InfantryAT", function(ent, result, dmgInfo)
	local u = ent.PB_Unit
	if not (u and u.Alive and dmgInfo and dmgInfo.GetInflictor) then return end
	local kind, m, squad = InfantryKind(dmgInfo:GetInflictor(), dmgInfo.GetAttacker and dmgInfo:GetAttacker())
	if not kind then return end
	local dmg = Amount(result)
	if kind ~= "smallarms" then u.InfHit, u.InfHitBy, u.InfHitM = kind, squad and "s" .. tostring(squad.Id), m end
	if m then
		m.Dmg = m.Dmg + dmg
		if m.Squad then m.Squad.ATDmg = (m.Squad.ATDmg or 0) + dmg end -- squad composition score (Inf.ComposeAT)
	end
	hook.Run("PB_ATDamage", u, kind, dmg)
end)

hook.Add("PB_UnitDied", "PB_InfantryAT", function(u)
	if not (u.InfHit and u.InfHitBy ~= nil and u.LastBy == u.InfHitBy) then return end -- the squad hit it last
	local m = u.InfHitM
	if m then
		m.Killed = true
		if m.Squad then m.Squad.ATKills = (m.Squad.ATKills or 0) + 1 end
	end
	hook.Run("PB_ATKill", u, u.InfHit)
end)

-- Hunting: squads go after lone hostile vehicles on purpose (owner: little units deliberately kill solo big units) ------
--- Gives a squad a standoff order against the best lone hostile vehicle within Radius. Returns true when it hunts.
--- Lone = at most one friendly vehicle near it; value and loneliness decide, the goal is half the launch range away.
--- Leash: a hunt is anchored where it began; a target farther than Radius + HUNT_LEASH from that anchor is let go (a
--- vehicle that keeps backing off cannot drag the squad across the map one re-centred hunt at a time), and the squad
--- returns to its escort or capture duty. The first search is unchanged (the anchor is where the squad stands).
local HUNT_LEASH = 1500
Inf.HUNT_LEASH = HUNT_LEASH
function Inf.Hunt(squad, now, radius)
	local lead = squad.Members and squad.Members[1]
	local from = squad.Pos or IsValid(lead) and lead:GetPos()
	if not (from and Inf.ATTargets) then return false end
	local anchor = squad.HuntAnchor or from
	local leash2 = (radius + HUNT_LEASH) ^ 2
	local best, bestS
	for _, t in ipairs(Inf.ATTargets(now)) do
		local esc = t.Escorts or 0
		if esc <= 1 and t.P and t.P:DistToSqr(anchor) < leash2 and Inf.ATHostile(squad, t) then
			local d = t.P:Distance(from)
			local s = d < radius and (t.Value or 100) / (1 + esc) * (1 - 0.5 * d / radius)
			if s and (not bestS or s > bestS) then best, bestS = t, s end
		end
	end
	if not best then squad.HuntAnchor = nil return false end
	squad.HuntAnchor = anchor
	local away = Vector(from.x - best.P.x, from.y - best.P.y, 0)
	local l = away:Length()
	local stand = math.min(PB.ATAim.Standoff(PB.CV.ATRange:GetFloat(), best.Role), l)
	local goal = l > 1 and best.P + away * (stand / l) or from
	local v = best.V
	local spd = v and math.sqrt(v.x * v.x + v.y * v.y) or 0
	if spd > 150 then -- ambush: wait beside its predicted path (on the squad's side) instead of chasing it
		local fut = best.P + Vector(v.x, v.y, 0) * math.min(6, l / spd)
		local side = Vector(-v.y / spd, v.x / spd, 0)
		if side:Dot(from - fut) < 0 then side = -side end
		goal = fut + side * PB.ATAim.Standoff(PB.CV.ATRange:GetFloat(), best.Role)
	end
	if not (squad.Order and squad.Order.Type == "hunt" and squad.Order.Target == best and squad.Order.Pos:DistToSqr(goal) < 250 * 250) then
		Inf.SetOrder(squad, { Type = "hunt", Pos = goal, Target = best })
	end
	return true
end

-- Targets: { Key, Unit? , Ent?, Ply?, Con?, Role, Value, Escorts } ----------------------------------------------------
local function TEnt(t) if t.Unit then return t.Unit.Baseplate end return t.Ent end
local function TAlive(t)
	if t.Unit then return t.Unit.Alive and IsValid(t.Unit.Baseplate) end
	return IsValid(t.Ent) and (not t.Ply or IsValid(t.Ply))
end
local function TPos(t) return TEnt(t):WorldSpaceCenter() + UP * 24 end -- the aim point; TState adds velocity
local function TState(t)
	local e = TEnt(t)
	local ph = e:GetPhysicsObject()
	return TPos(t), IsValid(ph) and ph:GetVelocity() or e:GetVelocity()
end
local function Hostile(squad, t)
	local base = squad.Base
	if not IsValid(base) then return false end
	if t.Unit then return PB.BasesHostile(base, t.Unit.Base) end
	return Inf.ConHostileTo(t, base)
end
-- Every hostile-able target this second, with loneliness counted once (shared by all soldiers and missiles).
local function BuildCands(now)
	local out, units = {}, PB.Units.All()
	for _, u in ipairs(units) do
		-- a unit in its own base safe zone takes no ACF damage (sv_factions.lua) and does not fire: no target, no threat
		if u.Alive and u.Activated and IsValid(u.Baseplate) and u.Pos and not (u.InSafe and PB.CV.SafeZone:GetBool()) then
			local t = u.PB_ATTarget or { Key = u, Unit = u, Role = u.Role, Value = u.Price or 150 }
			u.PB_ATTarget = t
			local e = 0
			for _, o in ipairs(units) do
				if o ~= u and o.Alive and o.Base == u.Base and o.Pos and o.Pos:DistToSqr(u.Pos) < 1500 * 1500 then e = e + 1 end
			end
			t.Escorts = e
			out[#out + 1] = t
		end
	end
	for _, t in ipairs(Inf.PlayerTargets(now)) do if TAlive(t) then out[#out + 1] = t end end
	for _, t in ipairs(out) do t.P, t.V = TState(t) end
	Inf.ATCands, Inf.ATCandsAt = out, now
	return out
end
--- Shared target list, rebuilt at most once a second. Inf.ATHostile(Squad, T) says whether a squad may shoot it.
function Inf.ATTargets(now) if now - (Inf.ATCandsAt or -1) < 1 then return Inf.ATCands end return BuildCands(now) end
Inf.ATHostile, Inf.ATEnt, Inf.ATAlive, Inf.ATState, Inf.ATPos = Hostile, TEnt, TAlive, TState, TPos

-- Sight and air checks shared by the soldiers and their missiles (world only: brushes block, props do not).
local Trace = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local TraceOut = Trace.output
local function Visible(from, to)
	if PB.Strike and PB.Strike.Blocks(from, to) then return false end -- smoke screens (sv_strike.lua)
	Trace.start, Trace.endpos = from, to
	util.TraceLine(Trace)
	return not TraceOut.Hit
end
local function Airborne(pos)
	Trace.start, Trace.endpos = pos, pos - UP * 300
	util.TraceLine(Trace)
	return not TraceOut.Hit
end
Inf.ATVisible, Inf.ATAirborne = Visible, Airborne
