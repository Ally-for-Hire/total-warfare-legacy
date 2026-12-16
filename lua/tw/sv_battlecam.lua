-- The battle cam's news desk (rules: sh_battlecam.lua; camera: cl_battlecam.lua). While someone is watching it ranks
-- once a second what is worth filming and sends it to them, keeps the shot they are on (and the next one) networked to
-- them, and counts their camera as a viewer so what it films is simulated in full. Officers' falls and successions are
-- read from the commanders' roster. With nobody watching, only that roster check runs.
TW = TW or {}
local Cam = TW.Cam
local K = Cam.KIND

if util.AddNetworkString then util.AddNetworkString(Cam.NET_WATCH) util.AddNetworkString(Cam.NET_LIST) end

local MAX_SEND, MAX_VEHICLES, LEASE, HIT_LIFE, DUEL_RANGE2 = 18, 40, 6, 8, 6000 * 6000
Cam.Watchers = Cam.Watchers or setmetatable({}, { __mode = "k" }) -- player -> { Until, Cur, Next }
Cam.Events = Cam.Events or {}     -- moments that outlive what caused them
Cam.Ids = Cam.Ids or {}           -- story key -> id on the wire
Cam.NextId = Cam.NextId or 0
Cam.Where = Cam.Where or {}       -- story id -> where it is
Cam.Officers = Cam.Officers or {} -- officer id -> { Npc, Pos, Title, Side, Color }
Cam.Chiefs = Cam.Chiefs or {}     -- side name -> officer id in command
Cam.Eyes = Cam.Eyes or {}         -- places on camera now

local function IdOf(key)
	local id = Cam.Ids[key]
	if not id then
		Cam.NextId = Cam.NextId % 50000 + 1 -- ids from 60000 up are the client's own (aircraft)
		id = Cam.NextId
		Cam.Ids[key] = id
	end
	return id
end

local function SideOf(base)
	if not IsValid(base) then return "", nil end
	return base.GetFactionName and base:GetFactionName() or "", base.GetColorObj and base:GetColorObj() or nil
end

-- How far brush stands above a place, 0 where there is none. Reeds stop no trace, so the camera has to be told.
local function Cover(pos)
	local brush = TW.Brush
	local spot = brush and brush.Spot and brush.Spot(pos, 256)
	return spot and math.Clamp(math.floor(spot.z + 120 - pos.z), 0, 255) or 0
end

local function Story(list, kind, key, score, pos, title, sub, color, ent, other)
	list[#list + 1] = { Id = IdOf(key), Kind = kind, Score = math.Clamp(math.floor(score), 1, 255), Pos = pos, Cover = Cover(pos),
		Title = title:sub(1, 60), Sub = (sub or ""):sub(1, 90), Color = color, Ent = ent, Other = other }
end

Cam.Story, Cam.SideOf = Story, SideOf -- the war reporter files its stories through them (sv_battlecam_action.lua)

--- Keeps a moment for `life` seconds.
function Cam.Moment(kind, key, score, pos, title, sub, color, ent, life)
	if #Cam.Events >= 12 then table.remove(Cam.Events, 1) end
	Cam.Events[#Cam.Events + 1] = { Kind = kind, Key = key, Score = score, Pos = pos, Title = title, Sub = sub, Color = color,
		Ent = ent, At = CurTime(), Until = CurTime() + life }
end

local function NameOf(unit) return tostring(unit.Entry and unit.Entry.Name or "Vehicle") end

-- Vehicles: duels first, then whoever is under fire.
local function Vehicles(list, now)
	local units, hot, plates = TW.Units and TW.Units.All() or {}, {}, {}
	for _, unit in ipairs(units) do
		if unit.Alive and IsValid(unit.Baseplate) then
			if #plates < MAX_VEHICLES then plates[#plates + 1] = unit.Baseplate end
			hot[unit] = now - (unit.LastHit or -999) < HIT_LIFE or nil
		end
	end
	local paired = {}
	for _, unit in ipairs(units) do
		if unit.Alive and IsValid(unit.Baseplate) then
			local aim = unit.Target
			local foe = aim and aim.Visible and aim.Unit
			local pos = unit.Baseplate:GetPos()
			local side, color = SideOf(unit.Base)
			if foe and foe ~= unit and foe.Alive and IsValid(foe.Baseplate) and (hot[unit] or hot[foe])
				and pos:DistToSqr(foe.Baseplate:GetPos()) < DUEL_RANGE2 then
				if not paired[unit] and not paired[foe] then
					paired[unit], paired[foe] = true, true
					local foeSide = SideOf(foe.Base)
					Story(list, K.Duel, "duel:" .. unit.Baseplate:EntIndex() .. ":" .. foe.Baseplate:EntIndex(),
						(hot[unit] and hot[foe]) and 95 or 80, pos, NameOf(unit) .. " vs " .. NameOf(foe),
						side .. " against " .. foeSide, color, unit.Baseplate, foe.Baseplate)
					list[#list].Fresh = now - math.max(unit.LastHit or -999, foe.LastHit or -999) < 3
				end
			elseif hot[unit] and not paired[unit] then
				Story(list, K.Fire, "fire:" .. unit.Baseplate:EntIndex(), 55 + math.min((unit.Price or 100) / 40, 15), pos,
					NameOf(unit) .. " under fire", side, color, unit.Baseplate)
				list[#list].Fresh = now - unit.LastHit < 3
			end
		end
	end
	return plates
end

--- Reads the commanders' roster: who is on the field, who has just fallen, who has just taken command.
function Cam.WatchOfficers(now)
	local n = TW.Nemesis
	if not (n and n.State and n.State.Sides) then return end
	for id, npc in pairs(n.Field) do
		if IsValid(npc) and npc:Health() > 0 then
			local officer, _, side = n.Find(id)
			if officer then
				local _, color = SideOf(npc.TW_Base)
				Cam.Officers[id] = { Npc = npc, Pos = npc:GetPos(), Title = n.Title(officer), Side = side, Color = color }
			end
		end
	end
	for id, seen in pairs(Cam.Officers) do
		if n.Field[id] ~= seen.Npc then
			if (n.Away[id] or 0) > now then
				Cam.Moment(K.Fall, "fall:" .. id .. ":" .. math.floor(now), 105, seen.Pos, seen.Title .. " is down", "Carried off the field, " .. seen.Side, seen.Color, nil, 20)
			elseif not n.Find(id) then
				Cam.Moment(K.Fall, "fall:" .. id, 120, seen.Pos, seen.Title .. " has fallen", seen.Side, seen.Color, nil, 25)
			end
			Cam.Officers[id] = nil
		end
	end
	for _, base in ipairs(TW.ActiveBases()) do
		local name, color = SideOf(base)
		local side = n.State.Sides[name]
		local chief = side and side.Chief ~= "" and side.Chief
		if chief then
			local before = Cam.Chiefs[name]
			Cam.Chiefs[name] = chief
			local officer = before and before ~= chief and n.Find(chief)
			if officer then
				local npc = n.Field[chief]
				npc = IsValid(npc) and npc or nil
				Cam.Moment(K.Command, "command:" .. chief .. ":" .. math.floor(now), 90, (npc or base):GetPos(),
					n.Title(officer) .. " takes command", name, color, npc, 25)
			end
		end
	end
end

--- Everything worth filming now, best first (at most MAX_SEND), and every vehicle (the camera keeps out of them).
function Cam.Gather(now)
	local list = {}
	local plates = Vehicles(list, now)
	if Cam.Hotspots then Cam.Hotspots(list, now) end
	if Cam.Clashes then Cam.Clashes(list, now) end
	for i = #Cam.Events, 1, -1 do
		local event = Cam.Events[i]
		if now >= event.Until then
			table.remove(Cam.Events, i)
		else
			local ent = IsValid(event.Ent) and event.Ent or nil
			local pos = ent and ent:GetPos() or event.Pos
			-- a wreck or an officer's news stands alone; any other moment needs men near it, or the picture is empty
			if event.Kind == K.Wreck or Cam.PEOPLE[event.Kind] or not Cam.Near or Cam.Near(pos) then
				Story(list, event.Kind, event.Key, event.Score, pos, event.Title, event.Sub, event.Color, ent)
				list[#list].Fresh = now - (event.At or now) < 5
			end
		end
	end
	if Cam.Anchor then Cam.Anchor(list) end
	if Cam.Settle then Cam.Settle(list, now) end
	table.sort(list, function(a, b)
		if a.Score ~= b.Score then return a.Score > b.Score end
		return a.Id < b.Id
	end)
	for i = #list, MAX_SEND + 1, -1 do list[i] = nil end
	return list, plates
end

local function Send(ply, list, plates)
	net.Start(Cam.NET_LIST)
	net.WriteUInt(#list, 5)
	for _, story in ipairs(list) do
		net.WriteUInt(story.Id, 16)
		net.WriteUInt(story.Kind, 4)
		net.WriteUInt(story.Score, 8)
		net.WriteVector(story.Pos)
		net.WriteUInt(IsValid(story.Ent) and story.Ent:EntIndex() or 0, 16)
		net.WriteUInt(IsValid(story.Other) and story.Other:EntIndex() or 0, 16)
		net.WriteUInt(story.Cover, 8)
		net.WriteString(story.Title)
		net.WriteString(story.Sub)
		local color = story.Color
		net.WriteUInt(color and color.r or 200, 8)
		net.WriteUInt(color and color.g or 190, 8)
		net.WriteUInt(color and color.b or 160, 8)
	end
	net.WriteUInt(#plates, 6)
	for _, plate in ipairs(plates) do net.WriteUInt(plate:EntIndex(), 16) end
	net.Send(ply)
end

-- The camera counts as a viewer: soldiers it can see animate, and far fights near it are made real.
local function CameraSees(cell)
	return #Cam.Eyes > 0 and TW.Rules.Tier(cell, Cam.Eyes.Viewers) == "Body"
end
local function Hook()
	local r, ff = TW.Rules, TW.FarFight
	if r and r.IsBody and r.IsBody ~= Cam.IsBodyWrap then
		local base = r.IsBody
		Cam.IsBodyWrap = function(cell) return base(cell) or CameraSees(cell) end
		r.IsBody = Cam.IsBodyWrap
	end
	if ff and ff.NearestHuman and ff.NearestHuman ~= Cam.NearestWrap then
		local base = ff.NearestHuman
		Cam.NearestWrap = function(pos)
			local best = base(pos)
			for _, eye in ipairs(Cam.Eyes) do
				best = math.min(best, math.sqrt((eye.x - pos.x) ^ 2 + (eye.y - pos.y) ^ 2))
			end
			return best
		end
		ff.NearestHuman = Cam.NearestWrap
	end
end

local function Look(now)
	local eyes, viewers = {}, {}
	local know = TW.Know
	for ply, watch in pairs(Cam.Watchers) do
		if not IsValid(ply) or now >= watch.Until then
			Cam.Watchers[ply] = nil
		else
			local pos = Cam.Where[watch.Cur] or Cam.Where[watch.Next] -- an aircraft is the client's own story
			if pos then
				eyes[#eyes + 1] = pos
				local cell = know and know.Map and know.Map.Ready and know.CellAt(pos.x, pos.y, pos.z + 8)
				if cell and cell > 0 then viewers[#viewers + 1] = { Now = know.Map.Vis[cell] } end
			end
		end
	end
	eyes.Viewers = viewers
	Cam.Eyes = eyes
end

function Cam.Tick(now)
	Cam.WatchOfficers(now)
	if not next(Cam.Watchers) then
		if #Cam.Eyes > 0 then Cam.Eyes = {} end
		return
	end
	Hook()
	local list, plates = Cam.Gather(now)
	local where, ids = {}, {}
	for _, story in ipairs(list) do where[story.Id] = story.Pos end
	for _, watch in pairs(Cam.Watchers) do -- a shot whose story is over keeps its place until the cut
		where[watch.Cur] = where[watch.Cur] or Cam.Where[watch.Cur]
		where[watch.Next] = where[watch.Next] or Cam.Where[watch.Next]
	end
	Cam.Where = where
	for key, id in pairs(Cam.Ids) do if where[id] then ids[key] = id end end
	Cam.Ids = ids
	Look(now)
	for ply in pairs(Cam.Watchers) do Send(ply, list, plates) end
end

net.Receive(Cam.NET_WATCH, function(_, ply)
	if not IsValid(ply) then return end
	if not net.ReadBool() then Cam.Watchers[ply] = nil return end
	local current, upcoming = net.ReadUInt(16), net.ReadUInt(16)
	local now = CurTime()
	local watch = Cam.Watchers[ply]
	if watch and now < watch.Heard + 0.1 then return end
	if not watch then watch = { Heard = 0 } Cam.Watchers[ply] = watch end
	local fresh = watch.Until == nil
	watch.Heard, watch.Until, watch.Cur, watch.Next = now, now + LEASE, current, upcoming
	if fresh and TW.CV.Enabled:GetBool() then Cam.Tick(now) end -- no second of black before the first shot
end)

-- Only places the server chose are ever opened: a client names a story, never a position.
hook.Add("SetupPlayerVisibility", "TW_BattleCam", function(ply)
	local watch = Cam.Watchers[ply]
	if not watch then return end
	local pos = Cam.Where[watch.Cur]
	if pos then AddOriginToPVS(pos + Vector(0, 0, 56)) end -- head height: higher is inside the ceiling of a low room
	pos = watch.Next ~= watch.Cur and Cam.Where[watch.Next]
	if pos then AddOriginToPVS(pos + Vector(0, 0, 56)) end
end)

hook.Add("TW_UnitDied", "TW_BattleCam", function(unit, killer)
	if not (unit and unit.Pos) then return end
	local side, color = SideOf(unit.Base)
	Cam.Moment(K.Wreck, "wreck:" .. math.floor(CurTime() * 10), 100, unit.Pos, NameOf(unit) .. " destroyed",
		side .. (killer and killer.Entry and (", by " .. NameOf(killer)) or ""), color, nil, 18)
end)
hook.Add("TW_AssaultLaunched", "TW_BattleCam", function(base, region)
	if not (IsValid(base) and IsValid(region)) then return end
	local side, color = SideOf(base)
	local place = region.GetName and region:GetName() or ""
	Cam.Moment(K.Assault, "assault:" .. base:EntIndex(), 38, region:GetPos(), side .. " launches an assault", place, color, nil, 30)
end)
hook.Add("TW_RegionTaken", "TW_BattleCam", function(region, base)
	if not (IsValid(base) and IsValid(region)) then return end
	local side, color = SideOf(base)
	local place = region.GetName and region:GetName() or ""
	Cam.Moment(K.Taken, "taken:" .. tostring(region), 35, region:GetPos(), side .. " takes ground", place, color, nil, 20)
end)

timer.Remove("TW_BattleAction")
timer.Create("TW_BattleCam", 1, 0, function() if TW.CV.Enabled:GetBool() then Cam.Tick(CurTime()) end end)
