-- The Rival (tw_rival): the side that fights a player's war vehicle studies it through its own fighters' eyes, sends the
-- answer sv_rival_plan.lua picks (a missile team, or a hunter vehicle the foundry designs for the job), and escalates when
-- the player beats it. Real parts only: the face it knows is one a fighter saw, the millimetres are ACF's on the vehicle
-- itself, the hunter is pasted part by part where no player is looking, and it is paid for like any other purchase.
if not SERVER then return end

local Rival = TW.Rival
Rival.Watch = Rival.Watch or {} -- [player] = state
util.AddNetworkString("TW_Rival")

local SIGHT, TRACES = 9000, 6 -- how far a fighter makes out a vehicle's build; sight lines a player costs per pass
local STUDY_MIN, STUDY_MAX = 12, 25 -- s of watching before it decides (sooner once two faces are seen)
local AWAY_S, REST_S = 45, 12 -- out of the vehicle this long ends the hunt; pause after being beaten
local FACE_DIR = { front = 0, side = 90, rear = 180 }
local OVER, UP = 6, 4 -- rays each way from a face's middle: 13 across, 9 high
local Sight = { mask = MASK_SOLID_BRUSHONLY, output = {} }

local function Clear(from, to)
	if TW.Strike and TW.Strike.Blocks(from, to) then return false end
	Sight.start, Sight.endpos = from, to
	util.TraceLine(Sight)
	return not Sight.output.Hit
end

-- The player's vehicle ------------------------------------------------------------------------------------------------

--- What the player drives: { Con, Root (baseplate or seat), Seat } or nil.
local function Vehicle(ply)
	if not (ply:Alive() and TW.InWarVehicle and TW.InWarVehicle(ply)) then return nil end
	local seat = ply:GetVehicle()
	local con = IsValid(seat) and TW.Infantry.ConOf(seat)
	if not (con and istable(con.ents)) then return nil end
	local plates = con.entsbyclass and con.entsbyclass.acf_baseplate
	local root = plates and next(plates)
	return { Con = con, Seat = seat, Root = IsValid(root) and root or seat }
end

local function Forward(veh)
	local root = veh.Root
	local fwd = root == veh.Seat and -root:GetRight() or root:GetForward() -- a pod faces its local +Y
	fwd.z = 0
	if fwd:LengthSqr() < 0.01 then return Vector(1, 0, 0) end
	return fwd:GetNormalized()
end

--- The vehicle's size about its root, measured once: centre (local), half length, half width, height.
local function Measure(veh)
	local lo, hi = Vector(1e9, 1e9, 1e9), Vector(-1e9, -1e9, -1e9)
	local n = 0
	for ent in pairs(veh.Con.ents) do
		n = n + 1
		if n > 400 then break end
		if IsValid(ent) then
			local a, b = ent:WorldSpaceAABB()
			lo.x, lo.y, lo.z = math.min(lo.x, a.x), math.min(lo.y, a.y), math.min(lo.z, a.z)
			hi.x, hi.y, hi.z = math.max(hi.x, b.x), math.max(hi.y, b.y), math.max(hi.z, b.z)
		end
	end
	if lo.x > hi.x then return nil end
	local centre, half = (lo + hi) / 2, (hi - lo) / 2
	local fwd = Forward(veh)
	local along = math.abs(fwd.x) * half.x + math.abs(fwd.y) * half.y
	local across = math.abs(fwd.y) * half.x + math.abs(fwd.x) * half.y
	return { Centre = veh.Root:WorldToLocal(centre), Along = along, Across = across, Height = half.z * 2 }
end

local function FaceOut(veh, face)
	local fwd = Forward(veh)
	local ang = math.rad(math.deg(math.atan2(fwd.y, fwd.x)) + FACE_DIR[face])
	return Vector(math.cos(ang), math.sin(ang), 0)
end

--- The armour (mm) on one face, against shells and against HEAT: the middle of what the rays that reach crew or ammo
--- have to get through (every ray's near half, on a face none of them reaches from). ACF's own thicknesses.
local function FaceArmour(veh, size, face)
	local out = FaceOut(veh, face)
	local across = Vector(-out.y, out.x, 0)
	local centre = veh.Root:LocalToWorld(size.Centre)
	local half = face == "side" and size.Along or size.Across
	local reach = math.max(size.Along, size.Across) + 60
	local ents_ = veh.Con.ents
	local function Owns(ent) return ents_[ent] ~= nil end
	local vital, any = { {}, {} }, { {}, {} }
	for up = -UP, UP do
		for over = -OVER, OVER do
			local start = centre + out * reach + across * (half * over / (OVER + 0.5)) + Vector(0, 0, size.Height * up / (2 * UP + 1))
			local ok, mm, heat, reaches = pcall(TW.Matchup.Through, Owns, start, -out, reach * 2)
			if ok and mm then
				local into = reaches and vital or any
				into[1][#into[1] + 1], into[2][#into[2] + 1] = mm, heat
			end
		end
	end
	local read = vital[1][1] and vital or any
	table.sort(read[1])
	table.sort(read[2])
	local mid = math.ceil(#read[1] / 2)
	return read[1][mid], read[2][mid]
end

Rival.FaceRead = FaceArmour -- for the test bench

--- What its guns, engines and crew are: { Pen, Caliber, AntiInfantry, Tonnes, HpT, Crew }.
local function Kit(con)
	local kit = { Crew = 0, Caliber = 0 }
	local kw, n = 0, 0
	for ent in pairs(con.ents) do
		n = n + 1
		if n > 600 then break end
		if IsValid(ent) then
			local class = ent:GetClass()
			if class == "acf_gun" then
				local calibre = tonumber(ent.Caliber) or 0
				kit.Caliber = math.max(kit.Caliber, calibre)
				if calibre > 0 and calibre <= 20 then kit.AntiInfantry = true end
			elseif class == "acf_ammo" and (tonumber(ent.Amount) or 0) > 0 then
				local pen = TW.Matchup.RoundPen(ent.BulletData)
				if pen and (not kit.Pen or pen > kit.Pen) then kit.Pen = pen end
				if ent.BulletData and ent.BulletData.AmmoType == "ACF.Ammunition.HE" then kit.AntiInfantry = true end
			elseif class == "acf_engine" then
				kw = kw + (tonumber(ent.PeakPower) or 0)
			elseif class == "acf_crew" then
				kit.Crew = kit.Crew + 1
			end
		end
	end
	kit.Tonnes = (tonumber(con.totalMass) or 0) / 1000
	kit.HpT = kit.Tonnes > 0 and kw * 1.341 / kit.Tonnes or 0
	return kit
end

-- Watching ------------------------------------------------------------------------------------------------------------

local function Eyes(ply)
	local out = {}
	for _, unit in ipairs(TW.Units.All()) do
		if unit.Alive and unit.Activated and unit.Pos and IsValid(unit.Base) and TW.PlayerHostileTo(ply, unit.Base) then
			out[#out + 1] = { Pos = unit:Muzzle(), Base = unit.Base }
		end
	end
	for _, squad in ipairs(TW.Infantry.Squads) do
		if IsValid(squad.Base) and TW.PlayerHostileTo(ply, squad.Base) then
			for _, man in ipairs(squad.Members) do
				if IsValid(man) and man:Health() > 0 then out[#out + 1] = { Pos = man:GetPos() + Vector(0, 0, 60), Base = squad.Base } end
			end
		end
	end
	return out
end

local function Look(ply, state, veh, now)
	local centre = veh.Root:LocalToWorld(state.Size.Centre)
	local eyes = Eyes(ply)
	local traced = 0
	for i = 1, #eyes do
		if traced >= TRACES then break end
		local eye = eyes[(state.Turn + i) % #eyes + 1]
		if eye.Pos:DistToSqr(centre) < SIGHT * SIGHT then
			traced = traced + 1
			if Clear(eye.Pos, centre) then
				state.SeenAt, state.SeenPos, state.FirstSeen = now, centre, state.FirstSeen or now
				state.Base = IsValid(state.Base) and state.Base or eye.Base
				local face = TW.Matchup.Face(centre, Forward(veh), eye.Pos)
				if state.Faces[face] == nil and state.ReadAt ~= now then -- one face a pass: a reading is a hundred rays
					state.ReadAt = now
					local mm, heat = FaceArmour(veh, state.Size, face)
					if mm then state.Faces[face], state.Heat[face] = mm, heat state.Dirty = true end
				end
			end
		end
	end
	state.Turn = state.Turn + TRACES
end

-- Deciding and building -----------------------------------------------------------------------------------------------

local function Faction(base)
	local name = base:GetFactionName()
	local fallback
	for _, faction in ipairs(TW.FactionData.List) do
		local style = TW.Foundry.StyleOf(faction)
		if style then
			if faction.Name == name then return faction, style end
			fallback = fallback or faction
		end
	end
	if fallback then return fallback, TW.Foundry.StyleOf(fallback) end
end

local function Loads(class, tier, mm)
	local gun = TW.Chassis.GUNS[class]
	local caliber = gun and gun.calibers[tier + 1]
	local pick = caliber and TW.Rounds.Pick(gun.weapon, caliber, mm)
	if pick then return pick.pen, caliber, pick.ammo end
end
local function BestPen(class, tier) return Loads(class, tier, 1e9) end -- nothing meets that: the hardest hitter comes back

-- The missile carrier on offer: an IFV's hull and gun with a launcher, its penetration from ACF's own warhead; nil where
-- ACF has no such missile.
local function Carrier()
	local missile = TW.Chassis and TW.Chassis.MISSILES and TW.Chassis.MISSILES.hellfire
	local missiles = ACF and ACF.Missiles
	if not (missile and missiles and missiles.CreateSpec) then return nil end
	local ok, pen = pcall(function()
		local spec = missiles.CreateSpec({ Missile = missile.id, AmmoType = "ACF.Ammunition.HEAT",
			Ammo = { StandoffRatio = missile.standoff, LinerAngleRatio = missile.liner } })
		return spec.Ammo:GetPenetration(spec.BulletData, spec.BulletData.Standoff)
	end)
	if ok and type(pen) == "number" and pen > 0 then
		return { Class = "ifv", Tier = 2, Pen = pen, Caliber = missile.caliber, Ammo = missile.label, Missile = "hellfire" }
	end
end

local function Swarm(base)
	local kind = TW.Infantry.Kinds[TW.Infantry.KindFor(base)]
	return kind and kind.Swarm
end

local function Decide(state, now)
	-- with nothing ordered yet, a front seen for the first time or a weaker face than the one answered changes the choice
	local late = state.Plan and not (state.Unit or state.Queued or state.Squad)
		and ((not state.SawFront and state.Faces.front) or TW.Rival.Weakest(state.Faces) ~= state.Plan.Face)
	if (state.Plan and not late) or not (state.FirstSeen and IsValid(state.Base)) then return end
	local watched = now - state.FirstSeen
	local seen = (state.Faces.front and 1 or 0) + (state.Faces.side and 1 or 0) + (state.Faces.rear and 1 or 0)
	local pace = TW.SkillScale and TW.SkillScale.Rival() or 1 -- tw_skill_rival: below 4 it studies longer
	if watched < STUDY_MIN * pace or (seen < 2 and watched < STUDY_MAX * pace) then return end
	state.Plan = TW.Rival.Plan({ Faces = state.Faces, Heat = state.Heat, AntiInfantry = state.Kit.AntiInfantry }, {
		Level = state.Level, BestPen = BestPen, Loads = Loads, Carrier = Carrier(),
		Vehicles = TW.Foundry ~= nil and TW.Quota.CapNow(state.Base) > 0 and Faction(state.Base) ~= nil,
		Team = not Swarm(state.Base) and TW.CV.ATSquads:GetInt() > 0,
	})
	if not state.Plan then return end
	if state.Base.TWState then state.Base.TWState.RivalHold, state.Base.TWState.RivalSlot = nil, nil end -- the old choice's price; OrderVehicle sets the new one
	state.SawFront = state.Faces.front ~= nil
	state.Need = { Vehicle = state.Plan.Vehicle ~= nil, Team = state.Plan.Team }
	state.Phase, state.Dirty = state.Plan.None and "helpless" or "ordering", true
end

--- True when no player would see something appear at pos.
local function Hidden(pos)
	local target = pos + Vector(0, 0, 90)
	for _, ply in ipairs(player.GetAll()) do
		if ply:Alive() then
			local eye = ply:EyePos()
			local to = target - eye
			local dist = to:Length()
			if dist < 1500 then return false end
			local ahead = ply:GetAimVector():Dot(to / dist) > 0.3
			if (dist < 3500 or ahead and dist < 14000) and Clear(eye, target) then return false end
		end
	end
	return true
end

local OFFSETS = { { 0, 0 }, { 600, 0 }, { -600, 0 }, { 0, 600 }, { 0, -600 }, { 1200, 600 }, { -1200, -600 }, { -600, 1200 }, { 600, -1200 } }
local function HiddenSpot(base)
	local origin = base:GetPos()
	for _, off in ipairs(OFFSETS) do
		local at = Vector(origin.x + off[1], origin.y + off[2], origin.z + 16)
		if util.IsInWorld(at) and Hidden(at) then return at end
	end
	-- the yard is in view: somewhere else on the walking graph, the nearest to home of a few drawn places
	local nodes = TW.Nav and TW.Nav.Ready and TW.Nav.Pos
	local best, bestD
	for _ = 1, nodes and #nodes > 0 and 24 or 0 do
		local at = nodes[math.random(#nodes)]
		local d = at:DistToSqr(origin)
		if (not bestD or d < bestD) and Hidden(at) then best, bestD = at, d end
	end
	return best
end

local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII" }
local function HunterName(state) return state.Base:GetFactionName() .. " Hunter " .. (ROMAN[state.Level] or state.Level) end

local function Entry(ply, state)
	local faction, style = Faction(state.Base)
	local build = state.Plan.Vehicle
	Rival.Built = (Rival.Built or 0) + 1
	local index = 1
	for i, class in ipairs(style.Classes or {}) do if class == build.Class then index = i end end
	return { ID = "rival:" .. Rival.Built, Name = HunterName(state), Pack = "works_" .. faction.Id, PackName = faction.Name .. " works",
		Author = "TW foundry", Type = TW.Foundry.TYPES[build.Class] or "MBT", Mobility = "Tracked", Enabled = true, Role = "auto",
		Generated = { Class = build.Class, Seed = math.random(1, 2147000000), Fallback = TW.Foundry.Seed(faction.Id, index), Tier = build.Tier,
			Livery = style.Livery or "woodland", Schools = style.Schools, Bias = style.Bias, Form = style.Form, Version = 1,
			Threat = state.Plan.Head and not build.Missile and state.Faces.front or state.Plan.Armour, Missile = build.Missile } }
end

-- What it costs: what the side's own vehicle of that class costs, a fifth more each tier of gun.
local function Price(state)
	local faction = Faction(state.Base)
	local build = state.Plan.Vehicle
	local class = build.Missile and "tank" or build.Class -- a tank killer costs what a tank does
	local known = TW.Vehicles.Library["gen:" .. faction.Id .. "/" .. class]
	local base = known and known.Profile and TW.Vehicles.Price(known) or (class == "tank" and 120 or 60)
	return math.min(math.floor(base * (1 + 0.2 * build.Tier)), TW.CV.SupplyCap:GetFloat())
end

local function Film(state, spot, title, sub, ent)
	local cam = TW.Cam
	if not (cam and cam.Moment) then return end
	local _, color = cam.SideOf(state.Base)
	cam.Moment(cam.KIND.Move, "rival:" .. state.Base:EntIndex() .. ":" .. math.floor(CurTime()), 250, spot, title, sub, color, ent, 45)
end

local function Say(state, text) if state.Status ~= text then state.Status, state.Dirty = text, true end end

local function OrderVehicle(ply, state)
	local base = state.Base
	local tw = base.TWState
	local q = TW.Quota
	if q.Filled() >= q.GlobalCap() then
		tw.RivalSlot = true
		return Say(state, "Waiting for a free vehicle slot")
	end
	local price = Price(state)
	if base:GetPoints() < price then
		tw.RivalHold = price -- other spenders leave it alone (sv_quota.lua Q.Held)
		return Say(state, string.format("Saving for it: %d of %d supply", math.max(0, math.floor(base:GetPoints())), price))
	end
	local spot = HiddenSpot(base)
	if not spot then return Say(state, "Waiting until you look away") end
	local plan, entry = state.Plan, Entry(ply, state)
	tw.RivalHold, tw.RivalSlot = nil, nil
	base:SetPoints(base:GetPoints() - price)
	tw.Pending = (tw.Pending or 0) + 1
	state.Need.Vehicle, state.Queued = false, CurTime()
	Say(state, "Assembling " .. entry.Name)
	Film(state, spot, base:GetFactionName() .. " is building your killer", string.format("%.0f mm %s, made for your %s", plan.Vehicle.Caliber, plan.Vehicle.Ammo, plan.Face))
	local function Done() tw.Pending = math.max(0, (tw.Pending or 0) - 1) end
	TW.Vehicles.Enqueue({ Base = base, Entry = entry, At = spot, Yaw = base:GetAngles().y, SpotOK = Hidden,
		OnSpawned = function(items, controllers)
			Done()
			state.Queued = nil
			local unit = TW.Units.Create(base, entry, items, controllers)
			if not unit then return end
			if Rival.Watch[ply] ~= state then return end -- the player moved on: an ordinary vehicle of the war now
			unit.TW_Rival, unit.Errand, unit.Price = ply, "rival", price
			state.Unit, state.Phase = unit, "hunting"
			Say(state, entry.Name .. " is hunting you")
			Film(state, unit.Pos or spot, entry.Name .. " rolls out", "It is coming for you", unit.Baseplate)
		end,
		OnFail = function(err)
			Done()
			state.Queued, state.Need.Vehicle = nil, true
			if IsValid(base) then base:SetPoints(base:GetPoints() + price) end
			TW.Print("[TW] rival: build failed: " .. tostring(err))
		end })
end

local function OrderTeam(ply, state)
	local base = state.Base
	if base.TWState and not state.Need.Vehicle then base.TWState.RivalHold, base.TWState.RivalSlot = nil, nil end -- no hunter is wanted: stop saving for one
	local price = TW.CV.ATSquadPrice:GetFloat()
	if base:GetPoints() < price then return end
	local spot = HiddenSpot(base)
	if not spot then return end
	local squad = TW.Infantry.SpawnSquad(base, spot, "at")
	if not squad then return end
	base:SetPoints(base:GetPoints() - price)
	squad.TW_Rival = ply
	state.Squad, state.Need.Team = squad, false
	state.Phase = "hunting"
	if not state.Queued and not state.Unit then Say(state, "A missile team is hunting you") end
	Film(state, spot, base:GetFactionName() .. " sends a missile team", "Told to take your " .. state.Plan.Face)
end

-- Where a hunter goes: round to the face it was built to shoot, then straight at the player.
local STANDOFF = 5000 -- u: how far off a missile carrier holds
-- Where a missile carrier holds: the walkable point nearest its standoff from the mark, off the side out, never under
-- half of it (the point straight out to the side can lie off the map, and the walkable point nearest it under the gun). Of
-- the best few, one that sees the mark; nil when the map offers none.
local NEAREST, SIDE_WORTH, LOOK = 0.5, 2500, 24 -- share of the standoff, u a fully wrong face costs, points tried for sight
local BLIND_R = 500 -- u: points this close to a blind one are passed over too
local function Blinded(blind, p)
	for _, at in ipairs(blind or {}) do
		if p:DistToSqr(at) < BLIND_R * BLIND_R then return true end
	end
	return false
end
local function HoldPoint(nodes, target, out, standoff, blind)
	local best = {}
	for _, p in ipairs(nodes) do
		local dx, dy = p.x - target.x, p.y - target.y
		local d = math.sqrt(dx * dx + dy * dy)
		if d >= standoff * NEAREST and not Blinded(blind, p) then
			local score = math.abs(d - standoff) + (1 - math.max(0, (dx * out.x + dy * out.y) / d)) * SIDE_WORTH
			if #best < LOOK or score < best[#best].Score then
				best[#best + 1] = { P = p, Score = score }
				table.sort(best, function(a, b) return a.Score < b.Score end)
				best[LOOK + 1] = nil
			end
		end
	end
	local up = Vector(0, 0, 80)
	for _, cand in ipairs(best) do
		if Clear(cand.P + up, target + up) then return cand.P end
	end
	return best[1] and best[1].P
end

local function Goal(state, veh, from, standoff)
	local target = veh.Root:GetPos()
	-- a missile carrier (standoff) fires from off the side, out of the gun's line, and never closes
	local face = standoff and "side" or state.Plan.Head and "front" or state.Plan.Face
	local out = FaceOut(veh, face)
	if face == "side" and out:Dot(from - target) < 0 then out = -out end
	local flank = target + out * (standoff or 1600)
	local close = not standoff and (from:DistToSqr(flank) < 700 * 700 or from:DistToSqr(target) < 2500 * 2500)
	local goal = close and target or flank
	local nav = TW.Nav
	if standoff and nav and nav.Ready and nav.Pos then return HoldPoint(nav.Pos, target, out, standoff, state.Blind) or from end
	local node = nav and nav.Ready and nav.Nearest(goal)
	return node and nav.Pos[node] or goal
end

-- A carrier parked on its point with nothing in sight cannot fire from there: after BLIND_LOOKS looks the point is
-- blind, until the mark has moved far enough to open other ground.
local BLIND_LOOKS, PARKED, MOVED = 3, 400, 1000
local PATIENCE = 10 -- s the hunting carrier holds a missile for its own foot soldiers
local function LookAround(state, unit, mark)
	if state.BlindMark and state.BlindMark:DistToSqr(mark) > MOVED * MOVED then state.Blind, state.BlindFor = nil, 0 end
	local at = unit.Order and unit.Order.Pos
	if (unit.Target and unit.Target.Visible) or not (at and unit.Pos:DistToSqr(at) < PARKED * PARKED) then state.BlindFor = 0 return end
	state.BlindFor = (state.BlindFor or 0) + 1
	if state.BlindFor < BLIND_LOOKS then return end
	state.Blind = state.Blind or {}
	state.Blind[#state.Blind + 1], state.BlindMark, state.BlindFor = at, mark, 0
end

local CLEAR = 900 -- u: how far a side's infantry keeps from a missile carrier's mark (the splash veto reaches 350)
-- The hunting side's own infantry stands clear of the mark, or its carrier would hold its missiles for them.
local function StandClear(state, target, now)
	for _, squad in pairs(TW.Infantry.Squads or {}) do
		local at
		if squad.Base and not TW.BasesHostile(squad.Base, state.Base) then
			for _, man in ipairs(squad.Members) do
				if IsValid(man) and man:GetPos():DistToSqr(target) < CLEAR * CLEAR then at = man:GetPos() break end
			end
		end
		if at then
			local away = at - target
			away.z = 0
			local dir = away:LengthSqr() > 1 and away:GetNormalized() or Vector(1, 0, 0)
			squad.Errand = now + 30 -- its own tactics leave the order alone (sv_infantry.lua)
			TW.Infantry.SetOrder(squad, { Type = "retreat", Pos = target + dir * (CLEAR * 1.5), Clear = now + 30 }, now)
		end
	end
end

local function Hunt(state, veh, now)
	if now < (state.NextOrder or 0) then return end
	state.NextOrder = now + 5
	local unit, squad = state.Unit, state.Squad
	if unit and unit.Alive and unit.Pos and not (unit.Order and unit.Order.Type == "retreat") then
		unit.Errand = "rival"
		local missile = state.Plan.Vehicle and state.Plan.Vehicle.Missile
		if missile then
			unit.Patience = PATIENCE
			LookAround(state, unit, veh.Root:GetPos())
		end
		unit:SetOrder({ Type = "attack", Pos = Goal(state, veh, unit.Pos, missile and STANDOFF) })
	end
	if squad and #squad.Members > 0 then
		squad.Errand = now + 30
		TW.Infantry.SetOrder(squad, { Type = "attack", Pos = Goal(state, veh, squad.Pos or squad.Members[1]:GetPos()) }, now)
	end
	-- last, so it outranks the team's own order above
	if unit and unit.Alive and state.Plan.Vehicle and state.Plan.Vehicle.Missile then StandClear(state, veh.Root:GetPos(), now) end
end

-- Lets the hunters go back to the war.
local function Release(state)
	local unit, squad = state.Unit, state.Squad
	if unit and unit.Alive and unit.Errand == "rival" then unit.Errand, unit.TW_Rival, unit.Patience = nil, nil, nil unit:SetOrder(nil) end
	if squad then squad.Errand, squad.TW_Rival = nil, nil end
	if IsValid(state.Base) and state.Base.TWState then state.Base.TWState.RivalHold, state.Base.TWState.RivalSlot = nil, nil end
	state.Unit, state.Squad = nil, nil
end

-- A hunter lost to something that was not the player: stuck, broken on the map, or another side's guns. A player who
-- hurt it (LastPly, sv_unit_health.lua) owns the kill, whoever else hit it first.
local NOT_YOURS = { removed = true, flipped = true, errors = true }
local function Mishap(unit, ply)
	if unit.LastPly == ply then return false end
	return unit.Stalled or NOT_YOURS[unit.DeathWhy or ""] or (unit.LastAttacker and unit.LastAttacker.Base ~= nil) or false
end

-- The player beat what was sent: it goes back to study, one level up.
local function Beaten(ply, state, now)
	local unit, squad = state.Unit, state.Squad
	if unit and not unit.Alive and state.Need and Mishap(unit, ply) then -- built again, no harder
		state.Unit, state.Need.Vehicle, state.Phase = nil, true, "ordering"
		Say(state, "Their hunter never reached you")
		return
	end
	if state.Queued or (unit and unit.Alive) or (squad and #squad.Members > 0) or (state.Need and (state.Need.Vehicle or state.Need.Team)) then return end
	if state.Phase ~= "hunting" then return end
	state.Level, state.Phase, state.RestUntil = state.Level + 1, "beaten", now + REST_S
	state.Unit, state.Squad = nil, nil
	Say(state, "You beat it. They are redesigning.")
end

local function Fresh(level)
	return { Faces = {}, Heat = {}, Level = level or 1, Phase = "study", Turn = 0, Status = "Someone is watching you" }
end

local function Send(ply, state, veh, now)
	if not (state.Dirty or now >= (state.NextSend or 0)) then return end
	state.Dirty, state.NextSend = false, now + 2
	local msg = { Phase = state.Phase, Level = state.Level, Status = state.Status }
	if veh and state.FirstSeen then
		local size, kit, plan = state.Size, state.Kit, state.Plan
		msg.Root = veh.Root:EntIndex()
		msg.Faces, msg.Heat, msg.Kit = state.Faces, state.Heat, kit
		msg.Weak = plan and plan.Face or TW.Rival.Weakest(state.Faces)
		msg.Why = plan and plan.Why
		local fwd = veh.Root:WorldToLocal(veh.Root:GetPos() + Forward(veh))
		msg.Size = { x = size.Centre.x, y = size.Centre.y, z = size.Centre.z, Along = size.Along, Across = size.Across, Height = size.Height, Fx = fwd.x, Fy = fwd.y }
	end
	net.Start("TW_Rival")
	net.WriteString(util.TableToJSON(msg))
	net.Send(ply)
end

local function Clear_(ply)
	local state = Rival.Watch[ply]
	if not state then return end
	Release(state)
	Rival.Watch[ply] = nil
	if IsValid(ply) then
		net.Start("TW_Rival")
		net.WriteString("{}")
		net.Send(ply)
	end
end
Rival.Forget = Clear_

local function Step(ply, now)
	local veh = Vehicle(ply)
	local state = Rival.Watch[ply]
	if not veh then
		if not state then return end
		if not ply:Alive() and state.Phase == "hunting" then
			Say(state, "It found your weakness.")
			Release(state)
			state.Phase, state.Gone = "won", now - AWAY_S + 8
			Send(ply, state, nil, now)
		end
		state.Gone = state.Gone or now
		if now - state.Gone > AWAY_S then Clear_(ply) end
		return
	end
	if not state or state.Root ~= veh.Root then
		local size = Measure(veh)
		if not size then return end
		local level = state and state.Level
		if state then Release(state) end
		state = Fresh(level)
		state.Root, state.Size, state.Kit = veh.Root, size, Kit(veh.Con)
		Rival.Watch[ply] = state
	end
	state.Gone = nil
	if state.Phase == "won" then state = Fresh(state.Level) state.Root, state.Size, state.Kit = veh.Root, Measure(veh), Kit(veh.Con) Rival.Watch[ply] = state end
	if state.Phase == "beaten" then
		if now >= state.RestUntil then state.Plan, state.Need, state.Phase, state.FirstSeen, state.Kit = nil, nil, "study", now, Kit(veh.Con) Say(state, "They are watching you again") end
	else
		Look(ply, state, veh, now)
		Decide(state, now)
		if state.Need and IsValid(state.Base) then
			if state.Need.Vehicle then OrderVehicle(ply, state) end
			if state.Need.Team then OrderTeam(ply, state) end
		end
		Hunt(state, veh, now)
		Beaten(ply, state, now)
		-- a side with a hunt on does not forgive the player it hunts: the hostility their attacks earned would lapse
		-- minutes after their last kill, and the hunter and its side would stop shooting
		if state.Phase ~= "won" and IsValid(state.Base) and TW.Attacked and TW.Attacked(ply, state.Base) then TW.Provoke(ply, state.Base, false) end
	end
	if state.Base and not IsValid(state.Base) then Release(state) state.Base, state.Plan, state.Need, state.Phase = nil, nil, nil, "study" end
	Send(ply, state, veh, now)
end

local function Tick()
	local cv = TW.CV.Rival
	if not (TW.CV.Enabled:GetBool() and cv and cv:GetBool() and TW.Matchup and TW.Foundry and TW.Infantry and TW.Units) then
		for ply in pairs(Rival.Watch) do Clear_(ply) end
		return
	end
	local now = CurTime()
	for ply in pairs(Rival.Watch) do if not IsValid(ply) then Release(Rival.Watch[ply]) Rival.Watch[ply] = nil end end
	for _, ply in ipairs(player.GetAll()) do Step(ply, now) end
end

-- A fault in here must never reach the war: after three, the Rival stands down for the map.
Rival.Faults = 0
timer.Create("TW_Rival", 0.5, 0, function()
	local ok, err = pcall(Tick)
	if ok then return end
	Rival.Faults = Rival.Faults + 1
	TW.Print("[TW] rival: " .. tostring(err))
	if Rival.Faults >= 3 then
		timer.Remove("TW_Rival")
		TW.Print("[TW] rival: stood down after 3 errors")
	end
end)
