-- Player escort (PLAN Phase 5 "request escort"): a player who has joined a side asks for infantry, and the nearest free
-- squad of that side (within REACH) comes to them and follows. The squad's order goal is the player's position, refreshed
-- every squad think (sv_infantry_brain.lua); the commander leaves the squad alone while it escorts (sv_infantry.lua).
-- One squad per player. It ends when the player asks again (toggle), dies, leaves the side or disconnects.
--   tw_request_escort   ask for (or dismiss) an infantry escort

TW = TW or {}
TW.Escort = TW.Escort or {}
local Escort = TW.Escort
local REACH2 = 8000 * 8000

--- The squad escorting Ply, if any.
function Escort.Of(ply)
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do if squad.EscortPly == ply and not squad.Volunteer then return squad end end -- asked for, not self-appointed (sv_infantry_support.lua)
end

--- Ends an escort; the commander gives the squad a job again on its next pass.
function Escort.Release(squad, why)
	if not squad then return end
	local ply = squad.EscortPly
	squad.EscortPly, squad.HoldPos, squad.Volunteer = nil, nil, nil
	squad.Order = nil
	if IsValid(ply) and TW.NotifyPlayer and why then TW.NotifyPlayer(ply, "Your escort is leaving (" .. why .. ").") end
end

--- Asks for an escort (or dismisses the current one). Returns true and the squad, or false and why.
function Escort.Request(ply)
	if not (IsValid(ply) and ply:IsPlayer() and ply:Alive()) then return false, "Players only." end
	local cur = Escort.Of(ply)
	if cur then Escort.Release(cur, "dismissed") return false, "Escort dismissed." end
	local mine = TW.PlayerBase and TW.PlayerBase(ply)
	if not IsValid(mine) then return false, "Join a side first (hold C, TW Command), then call for an escort." end
	local here, best, bestScore = ply:GetPos(), nil, math.huge
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do -- the best squad in reach: each veterancy tier counts as half the way
		if not (squad.EscortPly and not squad.Volunteer or squad.Bailed) and IsValid(squad.Base) and not TW.BasesHostile(squad.Base, mine) and squad.Pos and #squad.Members > 0 then
			local distSqr = squad.Pos:DistToSqr(here)
			local score = distSqr / (1 + (squad.Vet or 0)) ^ 2
			if distSqr < REACH2 and score < bestScore then best, bestScore = squad, score end
		end
	end
	if not best then return false, "No friendly squad is near enough to come." end
	if TW.Infantry.Attach then TW.Infantry.Attach(best, nil) end
	best.EscortPly, best.Volunteer, best.HuntAnchor = ply, nil, nil
	TW.Infantry.SetOrder(best, { Type = "escort_player", Pos = here })
	return true, best
end

--- Squad think hook: keeps an escort's goal on its player, or ends it. Returns true while it escorts.
function Escort.Think(s)
	local ply = s.EscortPly
	if not ply then return false end
	if not (IsValid(ply) and ply:Alive()) then Escort.Release(s, "you fell") return false end
	local mine = TW.PlayerBase and TW.PlayerBase(ply)
	if not s.Volunteer and (not IsValid(mine) or TW.BasesHostile(s.Base, mine)) then Escort.Release(s, "you left the side") return false end
	if not (s.Order and s.Order.Type == "escort_player") then s.Order = { Type = "escort_player" } end
	s.Order.Pos = Escort.AttackGoal(s, CurTime()) or s.HoldPos or ply:GetPos() -- a target its player spotted, a spot it holds, else the player
	if s.Volunteer and not (s.SpotTarget or s.HoldPos) and TW.Infantry.SupportGoal then s.Order.Pos = TW.Infantry.SupportGoal(ply, s.Volunteer) end -- beside them
	Escort.Ride(s, ply)
	return true
end

-- Riding with the player: the escort mounts the player's vehicle (sv_infantry_board.lua, through a stand-in unit for
-- the vehicle's root entity) while the player sits in it, climbing on whenever it stands, and gets down when the player
-- gets out, the squad holds a spot, or a soldier fights.
function Escort.RideWant(inVehicle, fighting)
	return inVehicle and not fighting or false
end

function Escort.Ride(s, ply)
	local inf = TW.Infantry
	local veh = ply.InVehicle and ply:InVehicle() and ply:GetVehicle()
	local rootEnt = IsValid(veh) and veh
	while rootEnt and IsValid(rootEnt:GetParent()) do rootEnt = rootEnt:GetParent() end
	if not (rootEnt or s.Riding) then return end
	local fighting = false
	for _, member in ipairs(s.Members) do if IsValid(member) and member.GetEnemy and IsValid(member:GetEnemy()) then fighting = true break end end
	local carrier = s.Carrier
	if rootEnt and Escort.RideWant(true, fighting or s.HoldPos ~= nil) then
		if not (carrier and carrier.Baseplate == rootEnt) then carrier = { Alive = true, Baseplate = rootEnt } s.Carrier = carrier end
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
	local mine = TW.PlayerBase and TW.PlayerBase(ply)
	if not IsValid(mine) then return false, "Join a side first (hold C, TW Command), then ping an objective." end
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
	local best, bestDistSqr = nil, REACH2
	for _, unit in ipairs(units) do
		if unit.Alive and unit.Activated and unit.Pos and TW.Units.Commandable(unit) and not (unit.Order and unit.Order.Type == "retreat")
			and IsValid(unit.Base) and not hostile(unit.Base, base) then
			local distSqr = unit.Pos:DistToSqr(here)
			if distSqr < bestDistSqr then best, bestDistSqr = unit, distSqr end
		end
	end
	return best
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
	local mine = TW.PlayerBase and TW.PlayerBase(ply)
	if not IsValid(mine) then return false, "Join a side first (hold C, TW Command), then call for armour." end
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
timer.Create("TW_WingFollow", 3, 0, function() if TW.CV.Enabled:GetBool() then WingThink(CurTime()) end end)

-- Spotting (tw_spot, or the player's tw_spot_key, middle mouse by default): the enemy vehicle or squad closest to a player's crosshair within SPOT_COS and SPOT_RANGE, in terrain line
-- of sight, is tagged on every HUD for SPOT_LIFE s (unit feed Spot) and reported to the player's side: its general
-- learns of it and its players hear where it is.
Escort.SPOT_RANGE, Escort.SPOT_COS, Escort.SPOT_LIFE, Escort.SPOT_COOLDOWN = 12000, 0.985, 15, 3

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
	local mine = TW.PlayerBase and TW.PlayerBase(ply)
	if not IsValid(mine) then return false, "Join a side first (hold C, TW Command)." end
	if not ply:Alive() then return false, "You cannot spot while you are down." end
	if now < (spotAt[ply] or 0) then return false, nil end
	spotAt[ply] = now + Escort.SPOT_COOLDOWN
	local eye = ply:GetShootPos()
	local unit = Escort.SpotPick(eye, ply:GetAimVector(), Gather(), mine, TW.BasesHostile)
	if unit and util.TraceLine({ start = eye, endpos = unit.Pos + Vector(0, 0, 60), mask = MASK_SOLID_BRUSHONLY }).Hit then unit = nil end
	if not unit then
		-- Nothing to spot: at open ground the player's escort holds there; at their feet it falls back in (Escort.HoldOrder).
		local tr = util.TraceLine({ start = eye, endpos = eye + ply:GetAimVector() * Escort.SPOT_RANGE, filter = ply, mask = MASK_SOLID_BRUSHONLY })
		local r = tr.Hit and Escort.HoldOrder({ WingOf(ply) or false, Escort.Of(ply) or false }, tr.HitPos, ply:GetPos())
		if r == "hold" then return false, "Your escort moves up and holds where you pointed." end
		if r == "follow" then return false, "Your escort falls back in on you." end
		return false, "No enemy in your sights."
	end
	local what = Reveal(unit, mine, ply, now, Escort.SPOT_LIFE)
	local meters = math.floor(eye:Distance(unit.Pos) * 0.01905)
	TW.NotifySide(mine, ply:Nick() .. " spotted an enemy " .. what .. " " .. meters .. " m away.", Color(255, 150, 60))
	local wing, squad, sent = WingOf(ply), Escort.Of(ply), nil
	for _, escort in ipairs({ wing or false, squad or false }) do
		if escort then escort.SpotTarget, escort.SpotTargetUntil, sent = unit, now + Escort.ATTACK_LIFE, true end
	end
	if sent and TW.NotifyPlayer then TW.NotifyPlayer(ply, "Your escort engages it.", Color(130, 230, 140)) end
	return true, unit
end

--- Hold orders for a player's escort escorts (wingman, squad; false skipped): pointing at At farther than HOLD_NEAR from
--- the player's Here makes them hold there ("hold"); nearer calls them back to follow ("follow"); no escort: nil.
Escort.HOLD_NEAR = 400
function Escort.HoldOrder(escorts, at, here)
	local follow, any = at:DistToSqr(here) < Escort.HOLD_NEAR * Escort.HOLD_NEAR, false
	for _, escort in ipairs(escorts) do
		if escort then escort.HoldPos, any = not follow and Vector(at.x, at.y, at.z) or nil, true end
	end
	return any and (follow and "follow" or "hold") or nil
end

if concommand then
	concommand.Add("tw_spot", function(ply)
		if not IsValid(ply) then return end
		local ok, why = Escort.Spot(ply, CurTime())
		if not ok and why and TW.NotifyPlayer then TW.NotifyPlayer(ply, why) end
	end, nil, "Spot the enemy under your crosshair for your side; at open ground your escort holds there, at your feet it follows again (bind a key to it).")
	concommand.Add("tw_ping", function(ply, _, args)
		local idx = tonumber(args and args[1])
		local ignore = args and args[2] == "ignore"
		local ok, r = Escort.Ping(ply, idx and TW.Regions.List[idx] or nil, ignore and "ignore" or nil)
		if TW.NotifyPlayer then
			local name = ok and (r.GetName and r:GetName() or "that region")
			TW.NotifyPlayer(ply, ok and (ignore and ("Your side will leave " .. name .. " alone for 2 minutes.")
				or ("Your side will push for " .. name .. " for 2 minutes, when it can win it.")) or r,
				ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Mark the region you are aiming at (or region number [push|ignore]) for your side for 2 minutes.")
	concommand.Add("tw_request_armor", function(ply)
		local ok, r = Escort.Wing(ply)
		if TW.NotifyPlayer then
			TW.NotifyPlayer(ply, ok and ("A " .. (r.Role or "vehicle") .. " is coming to fly wing for you. Ask again to dismiss it.") or r, ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Call the nearest free friendly vehicle to follow and fight beside you (again to dismiss).")
	concommand.Add("tw_request_escort", function(ply)
		local ok, r = Escort.Request(ply)
		if TW.NotifyPlayer then
			local vet = ok and ({ "veteran ", "elite " })[r.Vet or 0] or ""
			TW.NotifyPlayer(ply, ok and ("A " .. vet .. "squad is on its way to escort you. Ask again to dismiss it.") or r, ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Call your side's best nearby infantry squad to escort you (again to dismiss).")
end
if hook then
	hook.Add("PlayerDisconnected", "TW_EscortRelease", function(ply) Escort.Release(Escort.Of(ply)) end)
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
		if button ~= ply:GetInfoNum("tw_spot_key", MOUSE_MIDDLE or 109) then return end
		local ok, why = Escort.Spot(ply, CurTime())
		if not ok and why and TW.NotifyPlayer and IsValid(TW.PlayerBase(ply)) then TW.NotifyPlayer(ply, why) end
	end)
end
