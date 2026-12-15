-- Showroom (dev only): `tw_showroom <mission> [seed]` stands one generated design in the map as a full-size model to
-- look at: a frozen, non-solid prop2mesh (what TW's own vehicles show) away from every player, gone after three minutes or `tw_showroom clear`.
-- It is a model, not a vehicle: nothing in it drives or fires. The answer goes to data/tw_live/showroom.json.
for _, name in ipairs({ "sv_loft", "sv_views", "sv_arrange", "sv_mission", "sv_support", "sv_support_air", "sv_concept_parts",
	"sv_concept_form", "sv_concept", "sv_detail", "sv_detail_kinds", "sv_detail_air" }) do
	include("tw/" .. name .. ".lua")
end

local SLICE, LIFE = 0.003, 180
local PAINT = { paint = { 150, 164, 108 }, turret = { 168, 180, 122 }, gun = { 92, 98, 78 }, rubber = { 46, 46, 46 }, wheel = { 112, 122, 84 },
	blade = { 95, 98, 102 }, canvas = { 165, 154, 112 }, hatch = { 130, 142, 96 }, metal = { 84, 88, 86 }, glass = { 90, 140, 175 },
	light = { 230, 230, 190 }, red = { 170, 50, 40 }, wood = { 110, 80, 48 }, dark = { 20, 20, 20 } }

local Room = TW.Showroom or { Ents = {} }
TW.Showroom = Room

local function Report(data)
	file.CreateDir("tw_live")
	file.Write("tw_live/showroom.json", util.TableToJSON(data))
end

local function Clear()
	for _, e in ipairs(Room.Ents) do SafeRemoveEntity(e) end
	Room.Ents, Room.Job = {}, nil
	timer.Remove("TW_Showroom")
	timer.Remove("TW_ShowroomPaste")
end

local FLAT = { glass = true, light = true, red = true, dark = true }

-- The bodies as TW.Look takes them: one moving part, and an outward normal on every face.
local function Dupe(concept)
	local bodies = {}
	for i, body in ipairs(concept.bodies) do
		local mid, n = { x = 0, y = 0, z = 0 }, 0
		for _, face in ipairs(body.faces) do
			for _, p in ipairs(face.corners) do mid.x, mid.y, mid.z, n = mid.x + p.x, mid.y + p.y, mid.z + p.z, n + 1 end
		end
		local faces = {}
		for _, face in ipairs(body.faces) do
			local c, normal = face.corners, face.normal
			if not normal then
				local x, y, z = 0, 0, 0
				for k, p in ipairs(c) do
					local q = c[k % #c + 1]
					x, y, z = x + (p.y - q.y) * (p.z + q.z), y + (p.z - q.z) * (p.x + q.x), z + (p.x - q.x) * (p.y + q.y)
				end
				if x * (c[1].x - mid.x / n) + y * (c[1].y - mid.y / n) + z * (c[1].z - mid.z / n) < 0 then x, y, z = -x, -y, -z end
				local len = math.max(1e-9, math.sqrt(x * x + y * y + z * z))
				normal = { x = x / len, y = y / len, z = z / len }
			end
			faces[#faces + 1] = { corners = c, normal = normal }
		end
		bodies[i] = { name = body.name, part = "hull", paint = PAINT[body.paint] and body.paint or "paint", faces = faces }
	end
	local paints = {}
	for key, c in pairs(PAINT) do
		paints[key] = { colour = { r = c[1], g = c[2], b = c[3], a = 255 }, material = FLAT[key] and "models/debug/debugwhite" or TW.Look.MATERIAL }
	end
	local dupe = { Entities = {}, Constraints = {} }
	for i, part in ipairs(TW.Look.Parts(bodies)) do dupe.Entities[i] = TW.Look.DupeEntity(part, nil, paints) end
	return dupe, table.Count(dupe.Entities)
end

-- Open ground well away from the players, or empty air above it when the map has no room that size.
local function Spot(radius)
	local host = player.GetHumans()[1]
	local from = IsValid(host) and host:GetPos() or vector_origin
	local size = Vector(radius, radius, 60)
	for _, away in ipairs({ 1600, 2400, 3200 }) do
		for yaw = 0, 330, 30 do
			local at = from + Angle(0, yaw, 0):Forward() * away
			local down = util.TraceLine({ start = at + Vector(0, 0, 400), endpos = at - Vector(0, 0, 2000), mask = MASK_SOLID_BRUSHONLY })
			if down.Hit and not down.StartSolid and not down.HitSky then
				local up = down.HitPos + Vector(0, 0, 90)
				local box = util.TraceHull({ start = up, endpos = up + Vector(0, 0, 1), mins = -size, maxs = size, mask = MASK_SOLID })
				if not box.Hit then return down.HitPos + Vector(0, 0, 2), "ground" end
			end
		end
	end
	local at = from + Vector(1600, 0, 0)
	local up = util.TraceLine({ start = at, endpos = at + Vector(0, 0, 3000), mask = MASK_SOLID_BRUSHONLY })
	return at + Vector(0, 0, (up.HitPos.z - at.z) * 0.6), "air"
end

local function Stand(concept, name, seed)
	local dupe, count = Dupe(concept)
	local radius = 0
	for _, body in ipairs(concept.bodies) do
		if body.name ~= "blade" then
			for _, face in ipairs(body.faces) do
				for _, p in ipairs(face.corners) do radius = math.max(radius, math.abs(p.x), math.abs(p.z)) end
			end
		end
	end
	local pos, where = Spot(radius)
	local foot = pos - Vector(0, 0, concept.support.ground)
	local opts = { Done = function(list, err)
		for _, e in pairs(list or {}) do
			if IsValid(e) then
				local phys = e:GetPhysicsObject()
				if IsValid(phys) then phys:EnableMotion(false) end
				e:SetNotSolid(true)
				Room.Ents[#Room.Ents + 1] = e
			end
		end
		timer.Create("TW_Showroom", LIFE, 1, Clear)
		Report({ mission = name, seed = seed, props = #Room.Ents, asked = count, err = err, where = where, radius = radius,
			pos = { pos.x, pos.y, pos.z } })
	end }
	-- the war pastes its own vehicles one at a time: wait for a turn
	timer.Create("TW_ShowroomPaste", 0.5, 120, function()
		local ok, why = TW.Paste.Start(dupe, foot, Angle(0, 0, 0), opts)
		if ok then return timer.Remove("TW_ShowroomPaste") end
		if timer.RepsLeft("TW_ShowroomPaste") == 0 then Report({ mission = name, err = why }) end
	end)
end

concommand.Add("tw_showroom", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	Clear()
	if args[1] == "clear" then return Report({ cleared = true }) end
	local name, seed = args[1], math.Clamp(math.floor(tonumber(args[2]) or 1), 1, 100000)
	if not (name and TW.Mission.LIST[name]) then return Report({ err = "unknown mission" }) end
	local sliced = 0
	Room.Job = coroutine.create(function()
		local concept, why = TW.Concept.Design(name, seed, nil, { yield = function()
			if SysTime() - sliced > SLICE then coroutine.yield() end
		end })
		if not concept then return Report({ mission = name, err = why }) end
		coroutine.yield()
		Stand(concept, name, seed)
	end)
	hook.Add("Think", "TW_Showroom", function()
		local job = Room.Job
		if not job or coroutine.status(job) == "dead" then return hook.Remove("Think", "TW_Showroom") end
		sliced = SysTime()
		local ok, err = coroutine.resume(job)
		if not ok then
			Room.Job = nil
			Report({ mission = name, err = tostring(err) })
		end
	end)
end)
