-- Leading soldiers. E on a soldier (Escort.Use): the player fights for his side and his squad follows, any number of squads.
-- E on a man who follows: his squad holds where it is; again, and it comes along. Followers keep beside the player
-- (sv_infantry_support.lua), take cover round the spot where the player stops, shoot at whoever trades fire with the
-- player, and go for what the player points at (Escort.Spot). The goal of their order is set every squad think
-- (sv_infantry_brain.lua); the commander leaves them alone (sv_infantry.lua). They go back to their general when the
-- player leaves the side or the map, or was dead or out of REACH for WAIT_S.
--   tw_request_escort   the best squad within REACH comes to the player; again: all of theirs go back

TW = TW or {}
TW.Escort = TW.Escort or {}
local Escort = TW.Escort
local REACH2, WAIT_S = 8000 * 8000, 30
local MOVED2, STRAY2, MOVING, STILL_S = 150 * 150, 300 * 300, 120, 3

--- The squads Ply leads, riders on their vehicle too; not those that keep near them unasked (sv_infantry_support.lua).
function Escort.Led(ply)
	local led = {}
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		if squad.EscortPly == ply and not squad.Volunteer and #squad.Members > 0 then led[#led + 1] = squad end
	end
	return led
end

local function Forget(squad)
	squad.HoldPos, squad.SpotTarget, squad.Halt, squad.Place, squad.PlaceOf, squad.PlacedAt, squad.AloneSince = nil, nil, nil, nil, nil, nil, nil
	squad.Volunteer, squad.Hitch, squad.HuntAnchor, squad.Made, squad.Dug, squad.Behind = nil, nil, nil, nil, nil, nil
end

--- A squad farther than BEHIND from its place beside its player has fallen behind (squad.Behind): it comes along first, still
--- shooting at whom it sees, and picks its own ground again within CAUGHT of the place (sv_infantry_brain.lua, sv_mind.lua).
Escort.BEHIND, Escort.CAUGHT = 500, 200
function Escort.Lag(squad)
	local reach, follows = squad.Behind and Escort.CAUGHT or Escort.BEHIND, not (squad.Volunteer or squad.HoldPos or squad.SpotTarget)
	squad.Behind = follows and squad.Pos and squad.Pos:DistToSqr(squad.Order.Pos) > reach * reach or nil
end

--- Ply walked into Man (ENT:OnContact): a man of his own side lets him through and is solid again once he is clear, or
--- one soldier in a doorway shuts it for good. Bullets hit him all the while.
function Escort.Pass(man, ply)
	local mine, squad = TW.PlayerBase(ply), man.TW_Squad
	if man.TW_Pass or man.TW_Down or not (squad and IsValid(mine) and IsValid(squad.Base)) or TW.BasesHostile(squad.Base, mine) then return end
	local solid, reach = man:GetCollisionGroup(), (man:OBBMaxs().x + 16) * 1.5 -- 16: half a player's width; 1.5: corner to corner
	man.TW_Pass = true
	local function Step()
		if not IsValid(man) then return end
		if man.TW_Down then man.TW_Pass = nil return end -- the wounded have a group of their own (sv_wounded.lua)
		local by = IsValid(ply) and ply:Alive() and ply:GetPos():DistToSqr(man:GetPos()) < reach * reach
		man:SetCollisionGroup(by and COLLISION_GROUP_WEAPON or solid)
		if by then timer.Simple(0.25, Step) else man.TW_Pass = nil end
	end
	timer.Simple(0, Step) -- not inside the engine's own contact call
end

--- Squad follows Ply from now on, whatever it was doing: a squad on the run turns round.
function Escort.Lead(ply, squad)
	TW.Infantry.Attach(squad, nil)
	Forget(squad)
	squad.EscortPly, squad.BrokenUntil, squad.StageUntil = ply, nil, nil
	TW.Infantry.SetOrder(squad, { Type = "escort_player", Pos = ply:GetPos() })
end

--- Ends that; the commander gives the squad a job again on its next pass.
function Escort.Release(squad, why)
	if not squad then return end
	local ply = squad.EscortPly
	if squad.Riding and squad.Carrier then TW.Infantry.Dismount(squad, squad.Carrier) end
	Forget(squad)
	squad.EscortPly, squad.Carrier, squad.Order = nil, nil, nil
	if IsValid(ply) and TW.NotifyPlayer and why then TW.NotifyPlayer(ply, "Your squad is leaving (" .. why .. ").") end
end

-- The nearest man of Squads to Ply says his line for What (sv_infantry_occupy.lua VOICE).
local function Answer(ply, squads, what)
	local men, here = {}, ply:GetPos()
	for _, squad in ipairs(squads) do
		for _, man in ipairs(squad.Members) do if IsValid(man) and not man.TW_Down then men[#men + 1] = man end end
	end
	local man = TW.Least(men, function(man) return man:GetPos():DistToSqr(here) end)
	if man then TW.Infantry.Occupy.Say(man, what) end
end

--- Ply pressed E on Man (tw_soldier.lua): he gets up if he lies wounded, else his squad follows or holds. Nothing from an
--- enemy, a prisoner, a crew out of its wreck, a man at work or another player's squad.
function Escort.Use(ply, man)
	local squad = man.TW_Squad
	if not (squad and IsValid(squad.Base)) or squad.Captive or squad.Bailed or squad.Work or TW.PlayerHostileTo(ply, squad.Base) then return end
	if man.TW_Down then
		if TW.Wounded.Help(man) then TW.Infantry.Occupy.Say(man, "up") end
		return
	end
	local leader = squad.EscortPly
	if leader == ply and not (squad.Volunteer or squad.Hitch) then
		squad.HoldPos, squad.SpotTarget, squad.Place = not squad.HoldPos and Vector(squad.Pos or man:GetPos()) or nil, nil, nil
	elseif IsValid(leader) and leader ~= ply and not squad.Volunteer then
		return
	else
		if not IsValid(TW.PlayerBase(ply)) then TW.Join(ply, squad.Base) end
		Escort.Lead(ply, squad)
	end
	TW.Infantry.Occupy.Say(man, squad.HoldPos and "hold" or "follow")
end

--- Where Ply, who fell at Fell, comes back into the war, and the base that sends them: beside the nearest man they lead, else
--- at their base. Nil: where the map puts players.
function Escort.Back(ply, fell)
	local base, inf = TW.PlayerBase(ply), TW.Infantry
	if not (TW.CV.Respawn:GetBool() and IsValid(base)) or base.TW_FallAt or TW.Draw.Left(base) == 0 then return nil end
	local men = {}
	for _, squad in ipairs(Escort.Led(ply)) do
		for _, man in ipairs(squad.Members) do if IsValid(man) and not (man.TW_Down or man.TW_Ride) then men[#men + 1] = man end end
	end
	local man = TW.Least(men, function(man) return man:GetPos():DistToSqr(fell) end)
	local spot = man and inf.ClearSpot(man:GetPos(), 40, 0) or inf.ClearSpot(base:GetPos(), 150, ply:EntIndex())
	if spot then return spot, base end
end

local JOIN = "Join a side first: press E on one of its soldiers."
--- Calls a squad to Ply (or sends all of theirs back). Returns true and the squad, or false and why.
function Escort.Request(ply)
	if not (IsValid(ply) and ply:IsPlayer() and ply:Alive()) then return false, "Players only." end
	local led = Escort.Led(ply)
	for _, squad in ipairs(led) do Escort.Release(squad) end
	if led[1] then return false, "Your squads go back to their general." end
	local mine = TW.PlayerBase(ply)
	if not IsValid(mine) then return false, JOIN end
	local here, best, bestScore = ply:GetPos(), nil, math.huge
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do -- the best squad in reach: each veterancy tier counts as half the way
		if not (squad.EscortPly and not squad.Volunteer or squad.Bailed) and IsValid(squad.Base) and not TW.BasesHostile(squad.Base, mine) and squad.Pos and #squad.Members > 0 then
			local distSqr = squad.Pos:DistToSqr(here)
			local score = distSqr / (1 + (squad.Vet or 0)) ^ 2
			if distSqr < REACH2 and score < bestScore then best, bestScore = squad, score end
		end
	end
	if not best then return false, "No friendly squad is near enough to come." end
	Escort.Lead(ply, best)
	return true, best
end

-- Which place beside its player a squad has (Inf.SupportGoal): its turn among those that follow.
local function Slot(s, ply)
	if s.Volunteer then return s.Volunteer end
	local slot = 1
	for _, led in ipairs(Escort.Led(ply)) do
		if led == s then break end
		if not led.HoldPos then slot = slot + 1 end
	end
	return slot
end

--- Squad think hook: keeps a squad's goal on its player, or ends it. Returns true while it follows them.
function Escort.Think(s, now)
	local ply, inf = s.EscortPly, TW.Infantry
	if not ply then return false end
	if not IsValid(ply) then Escort.Release(s) return false end
	local mine, here, up = TW.PlayerBase(ply), ply:GetPos(), ply:Alive()
	if not s.Volunteer and (not IsValid(mine) or TW.BasesHostile(s.Base, mine)) then Escort.Release(s, "you left the side") return false end
	local near = up and (s.HoldPos or not s.Pos or s.Pos:DistToSqr(here) < REACH2)
	s.AloneSince = not near and (s.AloneSince or now) or nil
	if s.AloneSince and now - s.AloneSince > WAIT_S then Escort.Release(s, up and "you are too far away" or "you fell") return false end
	-- Its place moves along while the player walks, and stays when the player stops, lies dead or flies about.
	if up and inf.Afoot(ply) and (inf.Pace(ply) > MOVING or not s.Place or s.PlaceOf:DistToSqr(here) > STRAY2) then
		s.Place, s.PlaceOf, s.PlacedAt = inf.SupportGoal(ply, Slot(s, ply)), here, now
	end
	local target = Escort.AttackGoal(s, now)
	local goal = target or s.HoldPos or s.Place or s.Pos or here
	s.Halt = not target and (s.HoldPos ~= nil or now - (s.PlacedAt or now) > STILL_S) or nil -- then it takes up positions there (Inf.HoldGround)
	local order = s.Order
	if not (order and order.Type == "escort_player" and order.Pos:DistToSqr(goal) < MOVED2) then
		s.Order, s.Made, s.Dug = { Type = "escort_player", Pos = Vector(goal) }, nil, nil
	end
	Escort.Lag(s)
	Escort.Ride(s, ply)
	if up then inf.CoverFire(ply, s, now) end
	return true
end

-- Riding with the player: the escort mounts the player's vehicle (sv_infantry_board.lua, through a stand-in unit for
-- the vehicle's root entity, one for all squads: they share its seats) while the player sits in it, climbing on
-- whenever it stands, and gets down when the player gets out, the squad holds a spot, or a soldier fights.

function Escort.Ride(s, ply)
	local inf = TW.Infantry
	local veh = ply.InVehicle and ply:InVehicle() and ply:GetVehicle()
	local rootEnt = IsValid(veh) and veh
	while rootEnt and IsValid(rootEnt:GetParent()) do rootEnt = rootEnt:GetParent() end
	if not (rootEnt or s.Riding) then return end
	local fighting = false
	for _, member in ipairs(s.Members) do if IsValid(member) and member.GetEnemy and IsValid(member:GetEnemy()) then fighting = true break end end
	local carrier = s.Carrier
	if rootEnt and not (fighting or s.HoldPos) then
		carrier = rootEnt.TW_Carrier or { Alive = true, Baseplate = rootEnt }
		rootEnt.TW_Carrier, s.Carrier = carrier, carrier
		carrier.Pos, carrier.Vel = rootEnt:GetPos(), rootEnt:GetVelocity()
		inf.Mount(s, carrier)
	elseif s.Riding then
		if carrier then carrier.Pos, carrier.Alive = IsValid(carrier.Baseplate) and carrier.Baseplate:GetPos() or carrier.Pos, IsValid(carrier.Baseplate) end
		inf.Dismount(s, carrier)
		s.Carrier = nil
	end
end

--- Marks the region under Ply's crosshair (or Zone, a region) for Ply's side (Intel.Ping): Kind "push" (default) makes its
--- general value it more for a while, "ignore" writes it off.
local PING_REACH2 = 3000 * 3000
function Escort.Ping(ply, zone, kind)
	if not (IsValid(ply) and ply:IsPlayer()) then return false, "Players only." end
	local mine = TW.PlayerBase(ply)
	if not IsValid(mine) then return false, JOIN end
	-- A region named outright (the war map's click) needs no aim.
	local ignoreValue = kind == "ignore" and TW.Intel.IGNORE_VALUE or nil
	if zone and getmetatable(zone) == TW.Regions.Meta and zone:IsValid() then TW.Intel.Ping(mine, zone, CurTime(), ignoreValue) return true, zone end
	local tr = ply:GetEyeTrace()
	local at = tr and tr.Hit and tr.HitPos or ply:GetPos()
	local best, bestDistSqr = TW.Regions.At(at.x, at.y), PING_REACH2
	if best then bestDistSqr = 0 end
	for _, candidate in ipairs(best and {} or TW.Regions.All()) do
		local distSqr = candidate:GetPos():DistToSqr(at)
		if distSqr < bestDistSqr then best, bestDistSqr = candidate, distSqr end
	end
	if not best then return false, "Aim at a region of the map to ping it." end
	TW.Intel.Ping(mine, best, CurTime(), ignoreValue)
	return true, best
end

-- Wingman (tw_request_armor): the nearest free friendly vehicle (activated, not retreating) within REACH follows the
-- player as unit.WingPly, a goal behind and beside them refreshed every 3 s; the general counts it busy (sv_intel.lua) and
-- the commander leaves it alone. It ends when asked again, when the player dies or leaves the side, or when it
-- pulls back hurt or dies.
Escort.WING_BACK, Escort.WING_SIDE, Escort.WING_SLACK2, Escort.ATTACK_LIFE = 350, 250, 400 * 400, 30

--- A player's escort (wingman or squad) goes for the enemy its player last spotted (escort.SpotTarget, a unit or squad)
--- for ATTACK_LIFE s while it lives: its position, or nil (and the target forgotten) when that is over.
function Escort.AttackGoal(escort, now)
	local target = escort.SpotTarget
	if not target then return nil end
	local live = target.Members and #target.Members > 0 or target.Alive
	if not live or not target.Pos or now >= (escort.SpotTargetUntil or 0) then escort.SpotTarget = nil return nil end
	return target.Pos
end

--- The nearest vehicle in Units free to fly wing for a player of Base at Here, or nil.
function Escort.WingPick(here, units, base, hostile)
	return (TW.Least(units, function(unit)
		return unit.Alive and unit.Activated and unit.Pos and TW.Units.Commandable(unit) and not (unit.Order and unit.Order.Type == "retreat")
			and IsValid(unit.Base) and not hostile(unit.Base, base) and unit.Pos:DistToSqr(here)
	end, REACH2))
end

--- Where a wingman keeps station: behind and to the right of a player at Pos facing Fwd.
function Escort.WingGoal(pos, fwd)
	local fx, fy = fwd.x, fwd.y
	local len = math.sqrt(fx * fx + fy * fy)
	if len < 1e-3 then fx, fy, len = 1, 0, 1 end
	fx, fy = fx / len, fy / len
	return pos.x - fx * Escort.WING_BACK + fy * Escort.WING_SIDE, pos.y - fy * Escort.WING_BACK - fx * Escort.WING_SIDE, pos.z
end

local function WingOf(ply) for _, unit in ipairs(TW.Units.All()) do if unit.WingPly == ply then return unit end end end
local function WingRelease(unit, why)
	local ply = unit.WingPly
	unit.WingPly, unit.HoldPos = nil, nil
	if unit.Alive and unit.Order and unit.Order.Type == "escort_player" then unit:SetOrder(nil) end
	if IsValid(ply) and why and TW.NotifyPlayer then TW.NotifyPlayer(ply, "Your wingman is leaving (" .. why .. ").") end
end

--- Asks for a wingman vehicle (or dismisses the current one). Returns true and the unit, or false and why.
function Escort.Wing(ply)
	if not (IsValid(ply) and ply:IsPlayer() and ply:Alive()) then return false, "Players only." end
	local cur = WingOf(ply)
	if cur then WingRelease(cur, nil) return false, "Wingman dismissed." end
	local mine = TW.PlayerBase(ply)
	if not IsValid(mine) then return false, JOIN end
	local unit = Escort.WingPick(ply:GetPos(), TW.Units.All(), mine, TW.BasesHostile)
	if not unit then return false, "No free friendly vehicle is near enough to come." end
	unit.WingPly = ply
	return true, unit
end

local WingGoalV = Vector(0, 0, 0)
local function WingThink(now)
	for _, u in ipairs(TW.Units.All()) do
		local ply = u.WingPly
		if ply then
			local mine = IsValid(ply) and ply:Alive() and TW.PlayerBase(ply)
			if not u.Alive then u.WingPly = nil if IsValid(ply) and TW.NotifyPlayer then TW.NotifyPlayer(ply, "Your wingman is down.") end
			elseif not IsValid(mine) or TW.BasesHostile(u.Base, mine) then WingRelease(u, IsValid(ply) and ply:Alive() and "you left the side" or "you fell")
			elseif u.Order and u.Order.Type == "retreat" then WingRelease(u, "it is pulling back hurt")
			else
				local at, kind = Escort.AttackGoal(u, now or CurTime()), "attack"
				at = at or u.HoldPos
				if at then WingGoalV:SetUnpacked(at.x, at.y, at.z)
				else WingGoalV:SetUnpacked(Escort.WingGoal(ply:GetPos(), ply:GetAimVector())) kind = "escort_player" end
				local o = u.Order
				if not (o and o.Type == kind and o.Pos and o.Pos:DistToSqr(WingGoalV) < Escort.WING_SLACK2) then
					u:SetOrder({ Type = kind, Pos = Vector(WingGoalV.x, WingGoalV.y, WingGoalV.z) })
				end
			end
		end
	end
end
TW.Every("TW_WingFollow", 3, WingThink)

-- Pointing (tw_spot, or for a player who leads somebody their tw_order_key, middle mouse by default): the enemy vehicle
-- or squad closest to the crosshair within SPOT_COS and SPOT_RANGE, in terrain line of sight, is attacked by the
-- player's squads and wingman and reported to the player's side: its general learns of it and its players hear where it
-- is. With none there, they go and hold the ground pointed at, or follow again when that is at the player's feet.
Escort.SPOT_RANGE, Escort.SPOT_COS, Escort.SPOT_LIFE, Escort.SPOT_COOLDOWN = 12000, 0.985, 15, 1

--- The live unit or squad (no Alive field) hostile to Base nearest the line from Eye along Dir (unit vector), or nil.
function Escort.SpotPick(eye, dir, units, base, hostile)
	local best, bestCos, rangeSqr = nil, Escort.SPOT_COS, Escort.SPOT_RANGE * Escort.SPOT_RANGE
	for _, unit in ipairs(units) do
		if unit.Alive ~= false and unit.Pos and unit.Base ~= base and hostile(base, unit.Base) then
			local dx, dy, dz = unit.Pos.x - eye.x, unit.Pos.y - eye.y, unit.Pos.z - eye.z
			local distSqr = dx * dx + dy * dy + dz * dz
			if distSqr > 1 and distSqr < rangeSqr then
				local cosine = (dx * dir.x + dy * dir.y + dz * dir.z) / math.sqrt(distSqr)
				if cosine > bestCos then best, bestCos = unit, cosine end
			end
		end
	end
	return best
end

local spotAt = setmetatable({}, { __mode = "k" })
local Candidates = {}
local function Gather()
	local count = 0
	for _, unit in ipairs(TW.Units.All()) do count = count + 1 Candidates[count] = unit end
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do count = count + 1 Candidates[count] = squad end
	for i = count + 1, #Candidates do Candidates[i] = nil end
	return Candidates
end
--- Tags Unit (a unit or squad) on every HUD for Life s and tells Mine's general. Returns what it is, for the radio.
local function Reveal(unit, mine, ply, now, life)
	unit.SpotUntil, unit.SpotBy = now + life, ply
	if unit.Members then
		TW.Intel.For(mine):See("s" .. unit.Id, "inf", (TW.Infantry.Price and TW.Infantry.Price() or 45) * #unit.Members / math.max(TW.CV.SquadSize:GetInt(), 1), unit.Pos, now)
		return "infantry squad"
	end
	TW.Intel.For(mine):See(unit.Id, TW.General.ThreatClass(unit.Role, unit.Price), unit.Price or 100, unit.Pos, now)
	return unit.Role or "vehicle"
end

-- Captured orders: a player who kills an enemy officer takes his orders: every live vehicle and squad of the officer's
-- side within ORDERS_R of him is tagged for the player's side for ORDERS_LIFE s.
Escort.ORDERS_R, Escort.ORDERS_LIFE = 4000, 45
--- Units and squads of Base within ORDERS_R of Pos (alive, squads with soldiers).
function Escort.OrdersReveal(list, base, pos)
	local out, rangeSqr = {}, Escort.ORDERS_R * Escort.ORDERS_R
	for _, unit in ipairs(list) do
		if unit.Base == base and unit.Alive ~= false and unit.Pos and not (unit.Members and #unit.Members == 0) and unit.Pos:DistToSqr(pos) <= rangeSqr then out[#out + 1] = unit end
	end
	return out
end
--- Ply spots what they aim at. Returns true and the unit, or false and why (nil: still on cooldown, say nothing).
function Escort.Spot(ply, now)
	local mine = TW.PlayerBase(ply)
	if not IsValid(mine) then return false, JOIN end
	if not ply:Alive() then return false, "You cannot spot while you are down." end
	if now < (spotAt[ply] or 0) then return false, nil end
	spotAt[ply] = now + Escort.SPOT_COOLDOWN
	local eye = ply:GetShootPos()
	local unit = Escort.SpotPick(eye, ply:GetAimVector(), Gather(), mine, TW.BasesHostile)
	if unit and util.TraceLine({ start = eye, endpos = unit.Pos + Vector(0, 0, 60), mask = MASK_SOLID_BRUSHONLY }).Hit then unit = nil end
	local led = Escort.Led(ply)
	local escorts = { unpack(led) }
	escorts[#escorts + 1] = WingOf(ply)
	if not unit then
		local tr = util.TraceLine({ start = eye, endpos = eye + ply:GetAimVector() * Escort.SPOT_RANGE, filter = ply, mask = MASK_SOLID_BRUSHONLY })
		local r = tr.Hit and Escort.HoldOrder(escorts, tr.HitPos, ply:GetPos())
		if not r then return false, "No enemy in your sights." end
		Answer(ply, led, r == "hold" and "sent" or "follow")
		return false, r == "hold" and "Your squad moves up and holds where you pointed." or "Your squad falls back in on you."
	end
	local what = Reveal(unit, mine, ply, now, Escort.SPOT_LIFE)
	local meters = math.floor(eye:Distance(unit.Pos) * 0.01905)
	TW.NotifySide(mine, ply:Nick() .. " spotted an enemy " .. what .. " " .. meters .. " m away.", Color(255, 150, 60))
	for _, escort in ipairs(escorts) do escort.SpotTarget, escort.SpotTargetUntil = unit, now + Escort.ATTACK_LIFE end
	if escorts[1] and TW.NotifyPlayer then TW.NotifyPlayer(ply, "Your squad engages it.", Color(130, 230, 140)) end
	Answer(ply, led, "sent")
	return true, unit
end

--- Escorts (wingman, squads) go and hold At ("hold"), or follow again when that is within HOLD_NEAR of the player's Here
--- ("follow"); nobody to order: nil.
Escort.HOLD_NEAR = 400
function Escort.HoldOrder(escorts, at, here)
	local follow = at:DistToSqr(here) < Escort.HOLD_NEAR * Escort.HOLD_NEAR
	for _, escort in ipairs(escorts) do
		escort.HoldPos, escort.SpotTarget, escort.Place = not follow and Vector(at.x, at.y, at.z) or nil, nil, nil
	end
	return escorts[1] and (follow and "follow" or "hold") or nil
end

TW.Ask("tw_spot", "Point: the soldiers you lead attack the enemy under your crosshair and your side hears of it; at open ground they go and hold there, at your feet they follow again.", function(ply)
	local ok, why = Escort.Spot(ply, CurTime())
	return ok, not ok and why or nil
end)
TW.Ask("tw_ping", "Mark the region you are aiming at (or region number [push|ignore]) for your side for 2 minutes.", function(ply, args)
	local index, ignore = tonumber(args[1]), args[2] == "ignore"
	local ok, r = Escort.Ping(ply, index and TW.Regions.List[index] or nil, ignore and "ignore" or nil)
	if not ok then return false, r end
	local name = r.GetName and r:GetName() or "that region"
	return true, ignore and "Your side will leave " .. name .. " alone for 2 minutes." or "Your side will push for " .. name .. " for 2 minutes, when it can win it."
end)
TW.Ask("tw_request_armor", "Call the nearest free friendly vehicle to follow and fight beside you (again to dismiss).", function(ply)
	local ok, r = Escort.Wing(ply)
	return ok, ok and "A " .. (r.Role or "vehicle") .. " is coming to fly wing for you. Ask again to dismiss it." or r
end)
TW.Ask("tw_request_escort", "Call your side's best nearby squad to follow you; again to send all of yours back. E on a soldier does it by hand.", function(ply)
	local ok, r = Escort.Request(ply)
	return ok, ok and "A " .. (({ "veteran ", "elite " })[r.Vet or 0] or "") .. "squad is on its way to you. Ask again to send it back." or r
end)
if hook then
	hook.Add("PlayerDeath", "TW_Back", function(ply) ply.TW_Fell = ply:GetPos() end)
	hook.Add("PlayerSpawn", "TW_Back", function(ply)
		local fell = ply.TW_Fell
		ply.TW_Fell = nil
		if not fell or TW.Asleep then return end
		local spot, base = Escort.Back(ply, fell)
		if spot then
			ply:SetPos(spot)
			TW.Draw.Take(base, 1)
		end
	end)
	hook.Add("PlayerDisconnected", "TW_EscortRelease", function(ply) for _, squad in ipairs(Escort.Led(ply)) do Escort.Release(squad) end end)
	hook.Add("TW_NPCKilled", "TW_Orders", function(npc, attacker)
		local squad = npc.TW_Officer and npc.TW_Squad
		if not (squad and IsValid(attacker) and attacker:IsPlayer() and IsValid(squad.Base)) then return end
		local mine = TW.PlayerBase and TW.PlayerBase(attacker)
		if not (IsValid(mine) and TW.BasesHostile(mine, squad.Base)) then return end
		local list, now = Escort.OrdersReveal(Gather(), squad.Base, npc:GetPos()), CurTime()
		for _, unit in ipairs(list) do Reveal(unit, mine, attacker, now, Escort.ORDERS_LIFE) end
		if #list > 0 and TW.NotifySide then
			TW.NotifySide(mine, attacker:Nick() .. " took orders off a dead " .. squad.Base:GetFactionName() .. " officer: " .. #list .. " enemy positions marked.", Color(255, 150, 60))
		end
	end)
	hook.Add("PlayerButtonDown", "TW_Spot", function(ply, button)
		if button == ply:GetInfoNum("tw_order_key", 0) and (Escort.Led(ply)[1] or WingOf(ply)) then Escort.Spot(ply, CurTime()) end
	end)
end
