-- The Rival (tw_rival): the side that fights a player's war vehicle studies it through its own fighters' eyes, sends the
-- answer sv_rival_plan.lua picks (a missile team, or the cheapest of its own vehicles whose gun beats what it saw), and
-- escalates when the player beats it. Real parts only: the face it knows is one a fighter saw, the millimetres are ACF's
-- on the vehicle itself, the hunter is pasted part by part where no player is looking, and it is paid for like any other
-- purchase.
if not SERVER then return end

local Rival = TW.Rival
Rival.Watch = Rival.Watch or {} -- [player] = state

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
					if mm then state.Faces[face], state.Heat[face] = mm, heat end
				end
			end
		end
	end
	state.Turn = state.Turn + TRACES
end

-- Deciding and sending ------------------------------------------------------------------------------------------------

--- The vehicles Base's side may buy now whose best round is known (measured when one was first fielded), cheapest first.
local function Vehicles(base)
	local out = {}
	for _, entry in ipairs(TW.Commander.Roster(base)) do
		local profile = entry.Profile
		if profile and (profile.Pen or 0) > 0 then out[#out + 1] = { Entry = entry, Pen = profile.Pen, Price = TW.Vehicles.Price(entry) } end
	end
	table.sort(out, function(a, b) if a.Price ~= b.Price then return a.Price < b.Price end return a.Entry.ID < b.Entry.ID end)
	return out
end

local function Swarm(base)
	local kind = TW.Infantry.Kinds[TW.Infantry.KindFor(base)]
	return kind and kind.Swarm
end

local function Decide(state, now)
	-- with nothing ordered yet, a front seen for the first time or a weaker face than the one answered changes the choice
	local late = state.Plan and not (state.Unit or state.Queued or state.Squad)
		and (state.Plan.None or (not state.SawFront and state.Faces.front) or TW.Rival.Weakest(state.Faces) ~= state.Plan.Face)
	if (state.Plan and not late) or not (state.FirstSeen and IsValid(state.Base)) then return end
	local watched = now - state.FirstSeen
	local seen = (state.Faces.front and 1 or 0) + (state.Faces.side and 1 or 0) + (state.Faces.rear and 1 or 0)
	local pace = TW.SkillScale and TW.SkillScale.Rival() or 1 -- tw_skill_rival: below 4 it studies longer
	if watched < STUDY_MIN * pace or (seen < 2 and watched < STUDY_MAX * pace) then return end
	state.Plan = TW.Rival.Plan({ Faces = state.Faces, Heat = state.Heat, AntiInfantry = state.Kit.AntiInfantry }, {
		Level = state.Level, Vehicles = TW.Quota.CapNow(state.Base) > 0 and Vehicles(state.Base) or {},
		Team = not Swarm(state.Base) and TW.CV.ATSquads:GetInt() > 0,
	})
	if not state.Plan then return end
	if state.Base.TWState then state.Base.TWState.RivalHold, state.Base.TWState.RivalSlot = nil, nil end -- the old choice's price; OrderVehicle sets the new one
	state.SawFront = state.Faces.front ~= nil
	state.Need = { Vehicle = state.Plan.Vehicle ~= nil, Team = state.Plan.Team }
	state.Phase = state.Plan.None and "helpless" or "ordering"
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

local function Film(state, spot, title, sub, ent)
	local cam = TW.Cam
	if not (cam and cam.Moment) then return end
	local _, color = cam.SideOf(state.Base)
	cam.Moment(cam.KIND.Move, "rival:" .. state.Base:EntIndex() .. ":" .. math.floor(CurTime()), 250, spot, title, sub, color, ent, 45)
end

--- Tells the hunted player once (his console: cl_hud.lua).
local function Say(ply, state, text)
	if state.Status == text then return end
	state.Status = text
	TW.NotifyPlayer(ply, text, Color(255, 176, 72))
end

local function OrderVehicle(ply, state)
	local base = state.Base
	local tw = base.TWState
	local q = TW.Quota
	if q.Filled() >= q.GlobalCap() then
		tw.RivalSlot = true
		return
	end
	local price = state.Plan.Vehicle.Price
	if base:GetPoints() < price then
		tw.RivalHold = price -- other spenders leave it alone (sv_quota.lua Q.Held)
		return
	end
	local spot = HiddenSpot(base)
	if not spot then return end
	local entry = state.Plan.Vehicle.Entry
	tw.RivalHold, tw.RivalSlot = nil, nil
	base:SetPoints(base:GetPoints() - price)
	tw.Pending = (tw.Pending or 0) + 1
	state.Need.Vehicle, state.Queued = false, CurTime()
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
			Say(ply, state, base:GetFactionName() .. " has sent a " .. entry.Name .. " to hunt you.")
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
	if not state.Queued and not state.Unit then Say(ply, state, base:GetFactionName() .. " has sent a missile team to hunt you.") end
	Film(state, spot, base:GetFactionName() .. " sends a missile team", "Told to take your " .. state.Plan.Face)
end

-- Where a hunter goes: round to the face it was sent to shoot, then straight at the player.
local function Goal(state, veh, from)
	local target = veh.Root:GetPos()
	local face = state.Plan.Head and "front" or state.Plan.Face
	local out = FaceOut(veh, face)
	if face == "side" and out:Dot(from - target) < 0 then out = -out end
	local flank = target + out * 1600
	local close = from:DistToSqr(flank) < 700 * 700 or from:DistToSqr(target) < 2500 * 2500
	local goal = close and target or flank
	local nav = TW.Nav
	local node = nav and nav.Ready and nav.Nearest(goal)
	return node and nav.Pos[node] or goal
end

local function Hunt(state, veh, now)
	if now < (state.NextOrder or 0) then return end
	state.NextOrder = now + 5
	local unit, squad = state.Unit, state.Squad
	if unit and unit.Alive and unit.Pos and not (unit.Order and unit.Order.Type == "retreat") then
		unit.Errand = "rival"
		unit:SetOrder({ Type = "attack", Pos = Goal(state, veh, unit.Pos) })
	end
	if squad and #squad.Members > 0 then
		squad.Errand = now + 30
		TW.Infantry.SetOrder(squad, { Type = "attack", Pos = Goal(state, veh, squad.Pos or squad.Members[1]:GetPos()) }, now)
	end
end

-- Lets the hunters go back to the war.
local function Release(state)
	local unit, squad = state.Unit, state.Squad
	if unit and unit.Alive and unit.Errand == "rival" then unit.Errand, unit.TW_Rival = nil, nil unit:SetOrder(nil) end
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
		Say(ply, state, "Their hunter never reached you.")
		return
	end
	if state.Queued or (unit and unit.Alive) or (squad and #squad.Members > 0) or (state.Need and (state.Need.Vehicle or state.Need.Team)) then return end
	if state.Phase ~= "hunting" then return end
	state.Level, state.Phase, state.RestUntil = state.Level + 1, "beaten", now + REST_S
	state.Unit, state.Squad = nil, nil
	Say(ply, state, "You beat it. They will send something worse.")
end

local function Fresh(level)
	return { Faces = {}, Heat = {}, Level = level or 1, Phase = "study", Turn = 0 }
end

local function Clear_(ply)
	local state = Rival.Watch[ply]
	if not state then return end
	Release(state)
	Rival.Watch[ply] = nil
end
Rival.Forget = Clear_

local function Step(ply, now)
	local veh = Vehicle(ply)
	local state = Rival.Watch[ply]
	if not veh then
		if not state then return end
		if not ply:Alive() and state.Phase == "hunting" then
			Release(state)
			state.Phase, state.Gone = "won", now - AWAY_S + 8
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
		if now >= state.RestUntil then state.Plan, state.Need, state.Phase, state.FirstSeen, state.Kit = nil, nil, "study", now, Kit(veh.Con) end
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
end

local function Tick()
	local cv = TW.CV.Rival
	if not (TW.CV.Enabled:GetBool() and cv and cv:GetBool() and TW.Matchup and TW.Commander and TW.Infantry and TW.Units) then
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
