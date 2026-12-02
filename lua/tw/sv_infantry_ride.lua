-- Mounted infantry: an escort squad (Inf.Attach) rides its vehicle while it travels out of contact to a goal more than
-- DISMOUNT_R away, so soldiers keep up with armour instead of falling past the escort leash, and do not path across
-- the map on foot. Riders sit on the hull, parented to the baseplate (tank riders players can see). They get off on
-- contact (a visible target, the vehicle under fire, a rider fighting), near the goal, when the vehicle stops,
-- retreats or dies: off a dead vehicle they bail out hurt. Soldiers board only within BOARD_R; the rest keep running
-- to their escort slots and board when they catch up.
-- Bail-out: when a TW vehicle dies, its ACF crew seats still standing (Inf.CrewLeft, at most BAIL_MAX) climb out
-- BAIL_DELAY s later beside the wreck, on the side toward home, as a hurt squad worth nothing that falls back to its
-- base. A player's own vehicle (tw_ai_insert) keeps its crew. The crew carry their vehicle's kills: a veteran crew
-- (TW.Units.Veterancy >= 1) that reaches home (CREW_HOME_R) leaves the field and waits at the base, and the next vehicle
-- the base readies takes the best waiting crew, kills and veterancy included. A green crew stays on as infantry.
-- Veteran squads: every squad counts Kills (enemy soldiers and players its men kill; a bailed crew starts with its
-- vehicle's), and each TW.Units.Veterancy tier raises its men's weapon proficiency one step above the base's difficulty.
-- Squad merge: two squads of a side both at half strength or less, within MERGE_R of each other and free (no player
-- escort, not riding, not a crew going home), join into one of at most the larger spawn size: value adds up, the better
-- kill record and veterancy stay, a lost officer is replaced. Checked every MERGE_EVERY s.
-- Surrender: a broken squad (officer dead) down to SURRENDER_MAX men with a hostile player on foot within SURRENDER_R
-- gives up to that player: disarmed, it joins the player's side as prisoners walking to its HQ (Bailed: no other job),
-- and arriving there (CREW_HOME_R) is worth PRISONER_SUPPLY per man to that side and an assist to the captor. A hostile
-- TW squad of at least CAPTOR_MIN men within SURRENDER_R takes prisoners the same way (Inf.SquadCaptor).

TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
local DISMOUNT_R, BOARD_R, BAIL_DAMAGE, SLIP_SQR = 1500, 600, 35, 4 * 4
-- Deck seats (Inf.DeckRows): rows looked at along the hull (shares of its length), each rider DECK_SIDE of the
-- half-width out from the centre line; a row is deck when both its seats are flat (normal z over DECK_FLAT) and no more
-- than DECK_STEP above the lowest flat row (higher is a turret roof).
Inf.DECK_SHARES, Inf.DECK_SIDE, Inf.DECK_FLAT, Inf.DECK_STEP = { 0.1, 0.23, 0.36, 0.49, 0.62, 0.75, 0.88 }, 0.7, 0.85, 24

--- Whether Squad should be riding Unit now.
function Inf.RideWant(squad, unit, now)
	if not (unit and unit.Alive and unit.Activated and unit.Pos and IsValid(unit.Baseplate)) then return false end
	local order = unit.Order
	if not (order and order.Pos) or order.Type == "retreat" or unit.Arrived or unit.InHold then return false end
	if (unit.Target and unit.Target.Visible) or TW.Units.Threatened(unit, now) then return false end
	for _, member in ipairs(squad.Members) do
		if IsValid(member) and member.GetEnemy and IsValid(member:GetEnemy()) then return false end
	end
	return unit.Pos:DistToSqr(order.Pos) > DISMOUNT_R * DISMOUNT_R
end

local function HullTop(unit, x, y)
	local z = unit.Pos.z + 60
	local trace = util and util.TraceLine and util.TraceLine({ start = Vector(x, y, unit.Pos.z + 400), endpos = Vector(x, y, unit.Pos.z - 50),
		filter = function(ent) return not ent.TW_Squad end })
	if trace and trace.Hit and trace.HitPos then z = trace.HitPos.z end
	return z + 2
end

--- The deck rows riders may sit on, best first: Rows ({ X, Z, Flat }) that are flat and level with the lowest flat row
--- (not a turret roof, not a sloped glacis), the ones farthest from the gun at GunX first (riders behind the turret,
--- clear of the barrel). Pure.
function Inf.DeckRows(rows, gunX)
	local low
	for _, row in ipairs(rows) do
		if row.Flat and (not low or row.Z < low) then low = row.Z end
	end
	local deck = {}
	for _, row in ipairs(rows) do
		if row.Flat and row.Z <= low + Inf.DECK_STEP then deck[#deck + 1] = row end
	end
	table.sort(deck, function(a, b) return math.abs(a.X - gunX) > math.abs(b.X - gunX) end)
	return deck
end

-- Where a rider at local X, Y of Baseplate would stand: the hull's top there (a trace down at the hull's pose now) and
-- whether it is flat.
local function DeckHit(baseplate, x, y)
	local top = baseplate:OBBMaxs().z + 2
	if not (util and util.TraceLine) then return top, true end
	local trace = util.TraceLine({ start = baseplate:LocalToWorld(Vector(x, y, top + 300)), endpos = baseplate:LocalToWorld(Vector(x, y, top - 60)),
		filter = function(ent) return not ent.TW_Squad end })
	if not (trace and trace.Hit and IsValid(trace.Entity)) then return top, true end -- over the plate but no hull found: its top
	local up = baseplate:GetUp()
	return baseplate:WorldToLocal(trace.HitPos).z + 2, trace.HitNormal:Dot(up) > Inf.DECK_FLAT
end

-- The deck seats of Unit's hull, best first: { X, Y, Z, Yaw }, a pair (left, right, each facing out) per deck row.
local function DeckSeats(unit)
	local baseplate = unit.Baseplate
	local mins, maxs = baseplate:OBBMins(), baseplate:OBBMaxs()
	local mid, half = (mins.y + maxs.y) / 2, (maxs.y - mins.y) / 2 * Inf.DECK_SIDE
	local rows = {}
	for _, share in ipairs(Inf.DECK_SHARES) do
		local x = mins.x + (maxs.x - mins.x) * share
		local zLeft, flatLeft = DeckHit(baseplate, x, mid + half)
		local zRight, flatRight = DeckHit(baseplate, x, mid - half)
		if zLeft and zRight then rows[#rows + 1] = { X = x, Z = math.max(zLeft, zRight), Flat = flatLeft and flatRight } end
	end
	local gun = unit.Gun1
	local gunX = IsValid(gun) and baseplate:WorldToLocal(gun:GetPos()).x or (mins.x + maxs.x) / 2
	local seats = {}
	for _, row in ipairs(Inf.DeckRows(rows, gunX)) do
		seats[#seats + 1] = { X = row.X, Y = mid + half, Z = row.Z, Yaw = 90 }
		seats[#seats + 1] = { X = row.X, Y = mid - half, Z = row.Z, Yaw = -90 }
	end
	return seats
end

--- Puts every soldier of Squad within BOARD_R of Unit onto its hull: a deck seat each (DeckSeats), parented to the
--- baseplate; with every seat taken the rest stay on foot. A rider more than 4 u off his seat is put back on it.
function Inf.Mount(squad, unit)
	local baseplate, boardRangeSqr = unit.Baseplate, BOARD_R * BOARD_R
	local seats, taken = nil, 0
	for _, member in ipairs(squad.Members) do
		if IsValid(member) and member.TW_Ride then
			taken = taken + 1
			local seat = member.TW_RideAt -- the NextBot body can still slide off it (speed it boarded with): put it back
			if seat and member.GetLocalPos and member:GetLocalPos():DistToSqr(seat) > SLIP_SQR then member:SetLocalPos(seat) end
		end
	end
	for _, member in ipairs(squad.Members) do
		if IsValid(member) and not member.TW_Ride and member:GetPos():DistToSqr(unit.Pos) < boardRangeSqr then
			seats = seats or DeckSeats(unit)
			local free = seats[taken + 1]
			if not free then break end
			taken = taken + 1
			local seat = Vector(free.X, free.Y, free.Z)
			if member.StopGoal then member:StopGoal() end
			if member.loco then member.loco:SetVelocity(Vector(0, 0, 0)) end -- no run speed carried onto the seat
			member.TW_RideMT = member:GetMoveType()
			member:SetMoveType(MOVETYPE_NONE or 0)
			member:SetParent(baseplate)
			member:SetLocalPos(seat)
			member:SetLocalAngles(Angle(0, free.Yaw, 0))
			member.TW_RideAt, member.TW_RideYaw = seat, free.Yaw -- his seat (Inf.Settle)
			member.TW_Ride = unit
			squad.Riding = true
		end
	end
end

Inf.BAIL_MAX, Inf.BAIL_DELAY, Inf.CREW_HOME_R = 3, 1.5, 700

--- Whether bailed Squad is home at Home; a veteran crew joins Pool (its kills) and the caller retires the squad.
function Inf.CrewHome(pool, squad, home)
	if not (squad.Bailed and squad.Pos) then return false end
	local dx, dy = squad.Pos.x - home.x, squad.Pos.y - home.y
	if dx * dx + dy * dy > Inf.CREW_HOME_R * Inf.CREW_HOME_R then return false end
	squad.Bailed = nil
	if TW.Units.Veterancy(squad.Kills or 0) < 1 then return false end
	pool[#pool + 1] = squad.Kills
	return true
end

--- Takes the waiting crew with the most kills from Pool (their kill count), or nil.
function Inf.TakeCrew(pool)
	local best
	for i, kills in ipairs(pool or {}) do if not best or kills > pool[best] then best = i end end
	return best and table.remove(pool, best)
end

--- Weapon proficiency (0 poor .. 4 perfect) for a base difficulty and a squad's kills.
function Inf.Proficiency(diff, kills) return math.min(4, math.Clamp(diff, 1, 4) - 1 + TW.Units.Veterancy(kills or 0)) end
local function Train(squad)
	local proficiency = Inf.Proficiency(squad.Base:GetDifficulty(), squad.Kills)
	for _, member in ipairs(squad.Members) do if IsValid(member) then member:SetCurrentWeaponProficiency(proficiency) end end
end
local VET_WORD = { "veteran", "elite" }
--- A kill by one of Squad's men. Returns the new veterancy tier when this kill earned one (its men aim better).
function Inf.CreditKill(squad)
	squad.Kills = (squad.Kills or 0) + 1
	local tier = TW.Units.Veterancy(squad.Kills)
	if tier <= (squad.Vet or 0) then return end
	squad.Vet = tier
	Train(squad)
	if TW.NotifySide then TW.NotifySide(squad.Base, "A squad of yours is now " .. VET_WORD[tier] .. " (" .. squad.Kills .. " kills): its men shoot straighter.", Color(130, 230, 140)) end
	return tier
end

Inf.MERGE_R, Inf.MERGE_EVERY = 600, 5
Inf.SURRENDER_R, Inf.SURRENDER_MAX, Inf.PRISONER_SUPPLY, Inf.CAPTOR_MIN = 400, 2, 25, 3
local function Ripe(squad, now) -- broken, down to its last men, on foot, not already walking somewhere
	local memberCount = #squad.Members
	return (squad.BrokenUntil or 0) > now and not (squad.Bailed or squad.Riding) and memberCount > 0 and memberCount <= Inf.SURRENDER_MAX and squad.Pos ~= nil
end
--- The hostile TW squad Squad gives up to now, or nil. Hostile(a, b) says bases a and b are at war.
function Inf.SquadCaptor(squad, squads, now, hostile)
	if not Ripe(squad, now) then return end
	local rangeSqr = Inf.SURRENDER_R * Inf.SURRENDER_R
	for _, other in ipairs(squads) do
		if other ~= squad and not (other.Bailed or other.Captive) and #other.Members >= Inf.CAPTOR_MIN and other.Pos and hostile(other.Base, squad.Base)
			and other.Pos:DistToSqr(squad.Pos) <= rangeSqr then return other end
	end
end
--- The player Squad gives up to now, or nil. Hostile(ply, base) says the player is at war with the squad.
function Inf.SurrenderTo(squad, players, now, hostile)
	if not Ripe(squad, now) then return end
	local rangeSqr = Inf.SURRENDER_R * Inf.SURRENDER_R
	for _, ply in ipairs(players) do
		if ply:Alive() and not ply:InVehicle() and hostile(ply, squad.Base) and ply:GetPos():DistToSqr(squad.Pos) <= rangeSqr then return ply end
	end
end
--- Squad gives up to Ply of side Captor: disarmed prisoners of Captor walking to its HQ.
function Inf.Surrender(squad, ply, captor)
	local old = squad.Base
	if squad.Escort then Inf.Attach(squad, nil) end
	squad.Base, squad.Captive, squad.Bailed, squad.Price, squad.EscortPly = captor, ply or true, true, 0, nil -- true: taken by a TW squad
	squad.Satchel, squad.Launcher = nil, nil -- no prisoner plants a charge or takes up a launcher
	for _, member in ipairs(squad.Members) do
		if IsValid(member) then
			local weapon = member:GetActiveWeapon()
			if IsValid(weapon) then weapon:Remove() end
			if member.CapabilitiesRemove then member:CapabilitiesRemove(CAP_USE_WEAPONS) end -- and none picked up off the ground
			member.TW_AT, member.TW_Officer = nil, nil
			member:SetColor(Color(235, 235, 235))
			Inf.RelateAll(member, captor)
		end
	end
	local home = captor:GetPos()
	Inf.SetOrder(squad, { Type = "retreat", Pos = Vector(home.x, home.y, home.z) })
	if TW.NotifySide then
		TW.NotifySide(captor, (IsValid(ply) and ply:Nick() or "Our infantry") .. " took " .. #squad.Members .. " " .. (IsValid(old) and old:GetFactionName() or "enemy") .. " prisoners: they walk to our HQ.", Color(255, 200, 60))
	end
end
local function Weak(squad)
	local count = #squad.Members
	return count > 0 and count * 2 <= (squad.Size or count) and squad.Pos and not (squad.EscortPly or squad.Riding or squad.Bailed) and IsValid(squad.Base)
end
--- Pairs { from, to } of Squads to merge this pass; each squad in at most one pair.
function Inf.MergePlan(squads)
	local plan, used, rangeSqr = {}, {}, Inf.MERGE_R * Inf.MERGE_R
	for i, first in ipairs(squads) do
		if not used[first] and Weak(first) then
			for j = i + 1, #squads do
				local second = squads[j]
				if not used[second] and second.Base == first.Base and Weak(second) and first.Pos:DistToSqr(second.Pos) <= rangeSqr
					and #first.Members + #second.Members <= math.max(first.Size or 0, second.Size or 0) then
					used[first], used[second] = true, true
					plan[#plan + 1] = { first, second }
					break
				end
			end
		end
	end
	return plan
end
--- Moves every man of From into To; From leaves the squad list (not wiped: no TW_SquadWiped).
function Inf.Merge(from, to)
	for _, member in ipairs(from.Members) do
		if IsValid(member) then
			member.TW_Squad = to
			if member.SetSquad then member:SetSquad(to.Name) end
			to.Members[#to.Members + 1] = member
		end
	end
	from.Members = {}
	to.Price = (to.Price or 0) + (from.Price or 0)
	if (from.Kills or 0) > (to.Kills or 0) then to.Kills = from.Kills end
	to.Vet = math.max(to.Vet or 0, from.Vet or 0)
	to.Launcher = to.Launcher or from.Launcher -- a launcher one half dropped is still picked up
	to.LastLoss = math.max(to.LastLoss or -99, from.LastLoss or -99) -- quiet only when both halves are
	local officer = from.Officer
	if not IsValid(to.Officer) then to.Officer = IsValid(officer) and officer or nil
	elseif IsValid(officer) then -- one officer leads: the other is a soldier now, his death breaks nobody
		officer.TW_Officer = nil
		local tint = TW.FactionData and TW.FactionData.Tint(to.Base)
		if officer.SetColor then officer:SetColor(tint or color_white) end
	end
	if from.Escort then Inf.Attach(from, nil) end
	for i = #Inf.Squads, 1, -1 do if Inf.Squads[i] == from then table.remove(Inf.Squads, i) end end
	Train(to)
end

--- Standing ACF crew seats among Ents, capped at BAIL_MAX.
function Inf.CrewLeft(ents)
	local count = 0
	for _, ent in ipairs(ents or {}) do if IsValid(ent) and ent:GetClass() == "acf_crew" then count = count + 1 end end
	return math.min(count, Inf.BAIL_MAX)
end

function Inf.BailOut(unit)
	local crewCount = not unit.Inserted and Inf.CrewLeft(unit.Ents) or 0
	if crewCount == 0 or not (unit.Pos and IsValid(unit.Base)) then return end
	local base, home = unit.Base, unit.Base:GetPos()
	local offset = home - unit.Pos
	offset.z = 0
	local len = math.max(offset:Length(), 1)
	local reach = unit.Footprint or 200
	local spawnAt = Inf.ClearSpot and Inf.ClearSpot(unit.Pos, reach, math.atan2(offset.y, offset.x) / 2.39996, nil)
		or Vector(unit.Pos.x, unit.Pos.y, HullTop(unit, unit.Pos.x, unit.Pos.y)) -- on the wreck: a spot beside it could be in a hill
	local kills = unit.Kills or 0
	timer.Simple(Inf.BAIL_DELAY, function()
		if not IsValid(base) then return end
		local squad = Inf.SpawnSquad(base, spawnAt, "rifle", crewCount)
		if not squad then return end
		squad.Price, squad.Bailed, squad.Kills, squad.Vet = 0, true, kills, TW.Units.Veterancy(kills)
		if squad.Vet > 0 then Train(squad) end
		for _, member in ipairs(squad.Members) do member:SetHealth(math.max(1, member:Health() - BAIL_DAMAGE)) end
		Inf.SetOrder(squad, { Type = "retreat", Pos = Vector(home.x, home.y, home.z) })
	end)
end
if hook and hook.Add then
	hook.Add("TW_UnitDied", "TW_BailOut", function(unit) Inf.BailOut(unit) end)
	local function Credit(attacker, victimBase)
		local squad = IsValid(attacker) and attacker.TW_Squad
		if squad and IsValid(squad.Base) and victimBase ~= squad.Base then Inf.CreditKill(squad) end
	end
	hook.Add("TW_NPCKilled", "TW_SquadVet", function(npc, attacker) Credit(attacker, npc.TW_Squad and npc.TW_Squad.Base) end)
	hook.Add("PlayerDeath", "TW_SquadVet", function(ply, _, attacker) Credit(attacker, TW.PlayerBase and TW.PlayerBase(ply)) end)
	hook.Add("TW_UnitReady", "TW_VetCrew", function(unit)
		local kills = IsValid(unit.Base) and not unit.Inserted and Inf.TakeCrew(unit.Base.TW_Crews)
		if not kills then return end
		unit.Kills = math.max(unit.Kills or 0, kills)
		if TW.NotifySide then TW.NotifySide(unit.Base, "A veteran crew (" .. kills .. " kills) takes the new " .. tostring(unit.Entry and unit.Entry.Name or "vehicle") .. ".", Color(130, 230, 140)) end
	end)
end
timer.Create("TW_SquadMerge", Inf.MERGE_EVERY, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	for _, pair in ipairs(Inf.MergePlan(Inf.Squads or {})) do Inf.Merge(pair[1], pair[2]) end
end)
timer.Create("TW_Surrender", 2, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	local players, now, squads = player.GetHumans(), CurTime(), Inf.Squads or {}
	for _, squad in ipairs(squads) do
		local ply = Inf.SurrenderTo(squad, players, now, TW.PlayerHostileTo)
		local captor = ply and TW.PlayerBase and TW.PlayerBase(ply)
		if not IsValid(captor) then
			ply = nil
			local captorSquad = Inf.SquadCaptor(squad, squads, now, TW.BasesHostile)
			captor = captorSquad and captorSquad.Base
		end
		if IsValid(captor) then Inf.Surrender(squad, ply, captor) end
	end
end)
timer.Create("TW_CrewHome", 3, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	for i = #(Inf.Squads or {}), 1, -1 do
		local squad = Inf.Squads[i]
		if squad and squad.Captive and IsValid(squad.Base) and squad.Pos and squad.Pos:DistToSqr(squad.Base:GetPos()) <= Inf.CREW_HOME_R * Inf.CREW_HOME_R then
			local got = Inf.PRISONER_SUPPLY * #squad.Members
			squad.Base:SetPoints(squad.Base:GetPoints() + got)
			if squad.Captive ~= true and IsValid(squad.Captive) and TW.Campaign then TW.Campaign.Award(squad.Captive, "a") end
			if TW.NotifySide then TW.NotifySide(squad.Base, "Prisoners brought in: +" .. got .. " supply.", Color(255, 200, 60)) end
			Inf.RemoveSquad(squad)
		elseif squad and squad.Bailed and not squad.Captive and IsValid(squad.Base) then
			squad.Base.TW_Crews = squad.Base.TW_Crews or {}
			if Inf.CrewHome(squad.Base.TW_Crews, squad, squad.Base:GetPos()) then Inf.RemoveSquad(squad) end
		end
	end
end)

--- Puts a soldier the physgun let go of back the way he belongs: a rider on his seat facing as he boarded, anyone else
--- upright on his own yaw (the physgun turns a body any way and nothing else ever levels it).
function Inf.Settle(member)
	if member.TW_Ride and member.TW_RideAt then
		member:SetLocalPos(member.TW_RideAt)
		member:SetLocalAngles(Angle(0, member.TW_RideYaw or 0, 0))
		return
	end
	local ang = member:GetAngles()
	member:SetAngles(Angle(0, ang.y, 0))
end

--- Puts every rider of Squad back on its feet beside Unit (hurt when the vehicle is dead): on clear ground outside the
--- hull (Inf.ClearSpot), upright, with the movetype it boarded with.
function Inf.Dismount(squad, unit)
	local reach = unit and unit.Footprint or 200
	for i, member in ipairs(squad.Members) do
		if IsValid(member) and member.TW_Ride then
			local center = unit and unit.Pos or member:GetPos()
			member.TW_Ride, member.TW_RideAt = nil, nil
			member:SetParent(nil)
			local spot = Inf.ClearSpot and Inf.ClearSpot(center, reach, i, member)
			if not spot then -- no clear ground near: off the hull's top (a spot beside it could be inside a hill)
				spot = unit and unit.Pos and Vector(center.x, center.y, HullTop(unit, center.x, center.y)) or member:GetPos()
			end
			member:SetPos(spot)
			member:SetAngles(Angle(0, member:GetAngles().y, 0))
			member:SetMoveType(member.TW_RideMT or MOVETYPE_STEP or 3)
			member.TW_RideMT = nil
			if not (unit and unit.Alive) then member:TakeDamage(BAIL_DAMAGE) end
		end
	end
	squad.Riding = nil
end
