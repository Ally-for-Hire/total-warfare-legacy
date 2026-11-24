-- Mounted infantry: an escort squad (Inf.Attach) rides its vehicle while it travels out of contact to a goal more than
-- DISMOUNT_R away, so soldiers keep up with armour instead of falling past the escort leash, and do not path across
-- the map on foot. Riders sit on the hull, parented to the baseplate (tank riders players can see). They get off on
-- contact (a visible target, the vehicle under fire, a rider fighting), near the goal, when the vehicle stops,
-- retreats or dies: off a dead vehicle they bail out hurt. Soldiers board only within BOARD_R; the rest keep running
-- to their escort slots and board when they catch up.
-- Bail-out: when a PB vehicle dies, its ACF crew seats still standing (Inf.CrewLeft, at most BAIL_MAX) climb out
-- BAIL_DELAY s later beside the wreck, on the side toward home, as a hurt squad worth nothing that falls back to its
-- base. A player's own vehicle (pb_ai_insert) keeps its crew. The crew carry their vehicle's kills: a veteran crew
-- (PB.Units.Veterancy >= 1) that reaches home (CREW_HOME_R) leaves the field and waits at the base, and the next vehicle
-- the base readies takes the best waiting crew, kills and veterancy included. A green crew stays on as infantry.
-- Veteran squads: every squad counts Kills (enemy soldiers and players its men kill; a bailed crew starts with its
-- vehicle's), and each PB.Units.Veterancy tier raises its men's weapon proficiency one step above the base's difficulty.
-- Squad merge: two squads of a side both at half strength or less, within MERGE_R of each other and free (no player
-- escort, not riding, not a crew going home), join into one of at most the larger spawn size: value adds up, the better
-- kill record and veterancy stay, a lost officer is replaced. Checked every MERGE_EVERY s.
-- Surrender: a broken squad (officer dead) down to SURRENDER_MAX men with a hostile player on foot within SURRENDER_R
-- gives up to that player: disarmed, it joins the player's side as prisoners walking to its HQ (Bailed: no other job),
-- and arriving there (CREW_HOME_R) is worth PRISONER_SUPPLY per man to that side and an assist to the captor. A hostile
-- PB squad of at least CAPTOR_MIN men within SURRENDER_R takes prisoners the same way (Inf.SquadCaptor).

PB.Infantry = PB.Infantry or {}
local Inf = PB.Infantry
local DISMOUNT_R, BOARD_R, SEAT_R, BAIL_DAMAGE = 1500, 600, 45, 35

--- Whether Squad should be riding Unit now.
function Inf.RideWant(squad, u, now)
	if not (u and u.Alive and u.Activated and u.Pos and IsValid(u.Baseplate)) then return false end
	local o = u.Order
	if not (o and o.Pos) or o.Type == "retreat" or u.Arrived or u.InHold then return false end
	if (u.Target and u.Target.Visible) or PB.Units.Threatened(u, now) then return false end
	for _, n in ipairs(squad.Members) do
		if IsValid(n) and n.GetEnemy and IsValid(n:GetEnemy()) then return false end
	end
	return u.Pos:DistToSqr(o.Pos) > DISMOUNT_R * DISMOUNT_R
end

local function HullTop(u, x, y)
	local z = u.Pos.z + 60
	local tr = util and util.TraceLine and util.TraceLine({ start = Vector(x, y, u.Pos.z + 400), endpos = Vector(x, y, u.Pos.z - 50) })
	if tr and tr.Hit and tr.HitPos then z = tr.HitPos.z end
	return z + 2
end

--- Puts every soldier of Squad within BOARD_R of Unit onto its hull.
function Inf.Mount(squad, u)
	local bp, r2 = u.Baseplate, BOARD_R * BOARD_R
	for i, n in ipairs(squad.Members) do
		if IsValid(n) and not n.PB_Ride and n:GetPos():DistToSqr(u.Pos) < r2 then
			local a = i * 2.39996 -- golden angle: seats spread over the hull
			local x, y = u.Pos.x + math.cos(a) * SEAT_R, u.Pos.y + math.sin(a) * SEAT_R
			n:SetMoveType(MOVETYPE_NONE or 0)
			n:SetParent(bp)
			n:SetLocalPos(bp:WorldToLocal(Vector(x, y, HullTop(u, x, y))))
			n.PB_Ride = u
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
	if PB.Units.Veterancy(squad.Kills or 0) < 1 then return false end
	pool[#pool + 1] = squad.Kills
	return true
end

--- Takes the waiting crew with the most kills from Pool (their kill count), or nil.
function Inf.TakeCrew(pool)
	local best
	for i, k in ipairs(pool or {}) do if not best or k > pool[best] then best = i end end
	return best and table.remove(pool, best)
end

--- Weapon proficiency (0 poor .. 4 perfect) for a base difficulty and a squad's kills.
function Inf.Proficiency(diff, kills) return math.min(4, math.Clamp(diff, 1, 4) - 1 + PB.Units.Veterancy(kills or 0)) end
local function Train(squad)
	local p = Inf.Proficiency(squad.Base:GetDifficulty(), squad.Kills)
	for _, n in ipairs(squad.Members) do if IsValid(n) then n:SetCurrentWeaponProficiency(p) end end
end
local VET_WORD = { "veteran", "elite" }
--- A kill by one of Squad's men. Returns the new veterancy tier when this kill earned one (its men aim better).
function Inf.CreditKill(squad)
	squad.Kills = (squad.Kills or 0) + 1
	local tier = PB.Units.Veterancy(squad.Kills)
	if tier <= (squad.Vet or 0) then return end
	squad.Vet = tier
	Train(squad)
	if PB.NotifySide then PB.NotifySide(squad.Base, "A squad of yours is now " .. VET_WORD[tier] .. " (" .. squad.Kills .. " kills): its men shoot straighter.", Color(130, 230, 140)) end
	return tier
end

Inf.MERGE_R, Inf.MERGE_EVERY = 600, 5
Inf.SURRENDER_R, Inf.SURRENDER_MAX, Inf.PRISONER_SUPPLY, Inf.CAPTOR_MIN = 400, 2, 25, 3
local function Ripe(squad, now) -- broken, down to its last men, on foot, not already walking somewhere
	local n = #squad.Members
	return (squad.BrokenUntil or 0) > now and not (squad.Bailed or squad.Riding) and n > 0 and n <= Inf.SURRENDER_MAX and squad.Pos ~= nil
end
--- The hostile PB squad Squad gives up to now, or nil. Hostile(a, b) says bases a and b are at war.
function Inf.SquadCaptor(squad, squads, now, hostile)
	if not Ripe(squad, now) then return end
	local r2 = Inf.SURRENDER_R * Inf.SURRENDER_R
	for _, s in ipairs(squads) do
		if s ~= squad and not (s.Bailed or s.Captive) and #s.Members >= Inf.CAPTOR_MIN and s.Pos and hostile(s.Base, squad.Base)
			and s.Pos:DistToSqr(squad.Pos) <= r2 then return s end
	end
end
--- The player Squad gives up to now, or nil. Hostile(ply, base) says the player is at war with the squad.
function Inf.SurrenderTo(squad, players, now, hostile)
	if not Ripe(squad, now) then return end
	local r2 = Inf.SURRENDER_R * Inf.SURRENDER_R
	for _, p in ipairs(players) do
		if p:Alive() and not p:InVehicle() and hostile(p, squad.Base) and p:GetPos():DistToSqr(squad.Pos) <= r2 then return p end
	end
end
--- Squad gives up to Ply of side Captor: disarmed prisoners of Captor walking to its HQ.
function Inf.Surrender(squad, ply, captor)
	local old = squad.Base
	if squad.Escort then Inf.Attach(squad, nil) end
	squad.Base, squad.Captive, squad.Bailed, squad.Price, squad.EscortPly = captor, ply or true, true, 0, nil -- true: taken by a PB squad
	squad.Satchel, squad.Launcher = nil, nil -- no prisoner plants a charge or takes up a launcher
	for _, n in ipairs(squad.Members) do
		if IsValid(n) then
			local w = n:GetActiveWeapon()
			if IsValid(w) then w:Remove() end
			if n.CapabilitiesRemove then n:CapabilitiesRemove(CAP_USE_WEAPONS) end -- and none picked up off the ground
			n.PB_AT, n.PB_Officer = nil, nil
			n:SetColor(Color(235, 235, 235))
			Inf.RelateAll(n, captor)
		end
	end
	local home = captor:GetPos()
	Inf.SetOrder(squad, { Type = "retreat", Pos = Vector(home.x, home.y, home.z) })
	if PB.NotifySide then
		PB.NotifySide(captor, (IsValid(ply) and ply:Nick() or "Our infantry") .. " took " .. #squad.Members .. " " .. (IsValid(old) and old:GetFactionName() or "enemy") .. " prisoners: they walk to our HQ.", Color(255, 200, 60))
	end
end
local function Weak(s)
	local n = #s.Members
	return n > 0 and n * 2 <= (s.Size or n) and s.Pos and not (s.EscortPly or s.Riding or s.Bailed) and IsValid(s.Base)
end
--- Pairs { from, to } of Squads to merge this pass; each squad in at most one pair.
function Inf.MergePlan(squads)
	local plan, used, r2 = {}, {}, Inf.MERGE_R * Inf.MERGE_R
	for i, a in ipairs(squads) do
		if not used[a] and Weak(a) then
			for j = i + 1, #squads do
				local b = squads[j]
				if not used[b] and b.Base == a.Base and Weak(b) and a.Pos:DistToSqr(b.Pos) <= r2
					and #a.Members + #b.Members <= math.max(a.Size or 0, b.Size or 0) then
					used[a], used[b] = true, true
					plan[#plan + 1] = { a, b }
					break
				end
			end
		end
	end
	return plan
end
--- Moves every man of From into To; From leaves the squad list (not wiped: no PB_SquadWiped).
function Inf.Merge(from, to)
	for _, n in ipairs(from.Members) do
		if IsValid(n) then
			n.PB_Squad = to
			if n.SetSquad then n:SetSquad(to.Name) end
			to.Members[#to.Members + 1] = n
		end
	end
	from.Members = {}
	to.Price = (to.Price or 0) + (from.Price or 0)
	if (from.Kills or 0) > (to.Kills or 0) then to.Kills = from.Kills end
	to.Vet = math.max(to.Vet or 0, from.Vet or 0)
	to.Launcher = to.Launcher or from.Launcher -- a launcher one half dropped is still picked up
	to.LastLoss = math.max(to.LastLoss or -99, from.LastLoss or -99) -- quiet only when both halves are
	local o = from.Officer
	if not IsValid(to.Officer) then to.Officer = IsValid(o) and o or nil
	elseif IsValid(o) then -- one officer leads: the other is a soldier now, his death breaks nobody
		o.PB_Officer = nil
		if o.SetColor and to.Base.GetColorObj then o:SetColor(to.Base:GetColorObj()) end
	end
	if from.Escort then Inf.Attach(from, nil) end
	for i = #Inf.Squads, 1, -1 do if Inf.Squads[i] == from then table.remove(Inf.Squads, i) end end
	Train(to)
end

--- Standing ACF crew seats among Ents, capped at BAIL_MAX.
function Inf.CrewLeft(ents)
	local n = 0
	for _, e in ipairs(ents or {}) do if IsValid(e) and e:GetClass() == "acf_crew" then n = n + 1 end end
	return math.min(n, Inf.BAIL_MAX)
end

function Inf.BailOut(u)
	local n = not u.Inserted and Inf.CrewLeft(u.Ents) or 0
	if n == 0 or not (u.Pos and IsValid(u.Base)) then return end
	local base, home = u.Base, u.Base:GetPos()
	local d = home - u.Pos
	d.z = 0
	local len = math.max(d:Length(), 1)
	local side = (u.Footprint or 150) * 0.6 + 80
	local at, kills = u.Pos + d * (side / len) + Vector(0, 0, 10), u.Kills or 0
	timer.Simple(Inf.BAIL_DELAY, function()
		if not IsValid(base) then return end
		local s = Inf.SpawnSquad(base, at, "rifle", n)
		if not s then return end
		s.Price, s.Bailed, s.Kills, s.Vet = 0, true, kills, PB.Units.Veterancy(kills)
		if s.Vet > 0 then Train(s) end
		for _, m in ipairs(s.Members) do m:SetHealth(math.max(1, m:Health() - BAIL_DAMAGE)) end
		Inf.SetOrder(s, { Type = "retreat", Pos = Vector(home.x, home.y, home.z) })
	end)
end
if hook and hook.Add then
	hook.Add("PB_UnitDied", "PB_BailOut", function(u) Inf.BailOut(u) end)
	local function Credit(attacker, victimBase)
		local sq = IsValid(attacker) and attacker.PB_Squad
		if sq and IsValid(sq.Base) and victimBase ~= sq.Base then Inf.CreditKill(sq) end
	end
	hook.Add("PB_NPCKilled", "PB_SquadVet", function(npc, attacker) Credit(attacker, npc.PB_Squad and npc.PB_Squad.Base) end)
	hook.Add("PlayerDeath", "PB_SquadVet", function(ply, _, attacker) Credit(attacker, PB.PlayerBase and PB.PlayerBase(ply)) end)
	hook.Add("PB_UnitReady", "PB_VetCrew", function(u)
		local k = IsValid(u.Base) and not u.Inserted and Inf.TakeCrew(u.Base.PB_Crews)
		if not k then return end
		u.Kills = math.max(u.Kills or 0, k)
		if PB.NotifySide then PB.NotifySide(u.Base, "A veteran crew (" .. k .. " kills) takes the new " .. tostring(u.Entry and u.Entry.Name or "vehicle") .. ".", Color(130, 230, 140)) end
	end)
end
if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("squad_merge", Inf.MERGE_EVERY, function()
		for _, p in ipairs(Inf.MergePlan(Inf.Squads or {})) do Inf.Merge(p[1], p[2]) end
	end)
	PB.Sched.Every("surrender", 2, function()
		local players, now, squads = player.GetHumans(), CurTime(), Inf.Squads or {}
		for _, s in ipairs(squads) do
			local p = Inf.SurrenderTo(s, players, now, PB.PlayerHostileTo)
			local captor = p and PB.PlayerBase and PB.PlayerBase(p)
			if not IsValid(captor) then
				p = nil
				local cs = Inf.SquadCaptor(s, squads, now, PB.BasesHostile)
				captor = cs and cs.Base
			end
			if IsValid(captor) then Inf.Surrender(s, p, captor) end
		end
	end)
	PB.Sched.Every("crew_home", 3, function()
		for i = #(Inf.Squads or {}), 1, -1 do
			local s = Inf.Squads[i]
			if s and s.Captive and IsValid(s.Base) and s.Pos and s.Pos:DistToSqr(s.Base:GetPos()) <= Inf.CREW_HOME_R * Inf.CREW_HOME_R then
				local got = Inf.PRISONER_SUPPLY * #s.Members
				s.Base:SetPoints(s.Base:GetPoints() + got)
				if s.Captive ~= true and IsValid(s.Captive) and PB.Campaign then PB.Campaign.Award(s.Captive, "a") end
				if PB.NotifySide then PB.NotifySide(s.Base, "Prisoners brought in: +" .. got .. " supply.", Color(255, 200, 60)) end
				Inf.RemoveSquad(s)
			elseif s and s.Bailed and not s.Captive and IsValid(s.Base) then
				s.Base.PB_Crews = s.Base.PB_Crews or {}
				if Inf.CrewHome(s.Base.PB_Crews, s, s.Base:GetPos()) then Inf.RemoveSquad(s) end
			end
		end
	end)
end

--- Puts every rider of Squad back on its feet beside Unit (hurt when the vehicle is dead).
function Inf.Dismount(squad, u)
	local side = (u and u.Footprint or 150) * 0.6 + 80
	local c = u and u.Pos or squad.Pos
	for i, n in ipairs(squad.Members) do
		if IsValid(n) and n.PB_Ride then
			n.PB_Ride = nil
			n:SetParent(nil)
			local a = i * 2.39996
			n:SetPos(Vector(c.x + math.cos(a) * side, c.y + math.sin(a) * side, c.z + 20))
			n:SetMoveType(MOVETYPE_STEP or 3)
			if not (u and u.Alive) then n:TakeDamage(BAIL_DAMAGE) end
		end
	end
	squad.Riding = nil
end
