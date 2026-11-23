-- Fortifications: a side's held zones and its bases grow concrete cover. Every EVERY s each site whose owner can spare
-- COST (keeping RESERVE for vehicles) gets one piece, up to PER_ZONE (PER_BASE), on an arc of the site's radius facing
-- the nearest hostile base, filling outward from the middle with GAP between pieces so vehicles drive through. Pieces
-- belong to the site, not the side: a captured zone's cover serves its new owner. Each piece is two low sight blockers
-- (PB.Strike.Block, BLOCK_R at hull height), so hull-down search, infantry cover and vehicle sight use it while the
-- prop stands (ACF damages props like any other).
-- Engineers: a squad of the owner's side (or an ally's) inside a site is its work crew (F.Crew): pieces go up every
-- CREW_EVERY s instead of EVERY, and every piece rises out of the ground over RISE s in dust, so players see who digs in.

PB.Fort = PB.Fort or {}
local F = PB.Fort
F.MODEL = "models/props_c17/concrete_barrier001a.mdl"
F.COST, F.RESERVE, F.EVERY, F.PER_ZONE, F.PER_BASE = 15, 150, 20, 6, 8
F.GAP, F.LEN, F.BLOCK_R, F.BASE_R = 180, 100, 45, 700
F.Pieces = F.Pieces or setmetatable({}, { __mode = "k" }) -- site -> { ent, ... }
F.Next = F.Next or setmetatable({}, { __mode = "k" })
F.CREW_EVERY, F.RISE, F.SINK = 5, 2, 60

--- The first squad in Squads ({Pos, Base, Members}) friendly to Owner within R of Pos, or nil.
function F.Crew(squads, owner, pos, r, hostile)
	local r2 = r * r
	for _, s in ipairs(squads) do
		if s.Pos and s.Members and #s.Members > 0 and not hostile(owner, s.Base) and s.Pos:DistToSqr(pos) < r2 then return s end
	end
end

--- Seconds until a site's next piece, with or without a crew.
function F.Every(crew) return crew and F.CREW_EVERY or F.EVERY end

-- Raises E from F.SINK under ground G to G over F.RISE s.
local function Rise(e, x, y, g)
	local start, id = CurTime(), "PB_FortRise" .. e:EntIndex()
	local ed = EffectData()
	ed:SetOrigin(Vector(x, y, g))
	ed:SetScale(1)
	util.Effect("ThumperDust", ed, true, true)
	timer.Create(id, 0.1, F.RISE * 10 + 1, function()
		if not IsValid(e) then timer.Remove(id) return end
		local f = math.min((CurTime() - start) / F.RISE, 1)
		e:SetPos(Vector(x, y, g - F.SINK * (1 - f)))
	end)
end

--- Slot I of a site's arc around Cx, Cy at radius R facing Yaw (degrees): X, Y and the piece's yaw.
function F.Slot(i, cx, cy, r, yaw)
	local k = math.floor(i / 2) * (i % 2 == 0 and 1 or -1)
	local a = math.rad(yaw) + k * (F.LEN + F.GAP) / r
	return cx + math.cos(a) * r, cy + math.sin(a) * r, math.deg(a) + 90
end

--- Whether a site with N of Cap pieces builds one now.
function F.Want(n, cap, points, now, nextAt)
	return n < cap and points >= F.COST + F.RESERVE and now >= nextAt
end

local function Alive(site)
	local list = F.Pieces[site]
	if not list then list = {} F.Pieces[site] = list end
	for i = #list, 1, -1 do if not IsValid(list[i]) then table.remove(list, i) end end
	return list
end

-- A PB explosion (PB.Blast) wrecks the barriers within BREAK_R: each is thrown clear and removed WRECK_LIFE s later,
-- its blockers going with it; the site builds a new piece in its slot.
F.BREAK_R, F.WRECK_LIFE, F.THROW = 160, 8, 450

--- The pieces of List within R of Pos.
function F.Hit(list, pos, r)
	local out, r2 = {}, r * r
	for _, e in ipairs(list) do if IsValid(e) and e:GetPos():DistToSqr(pos) < r2 then out[#out + 1] = e end end
	return out
end

--- Wrecks every placed barrier within R of Pos.
function F.Wreck(pos, r)
	for _, list in pairs(F.Pieces) do
		for _, e in ipairs(F.Hit(list, pos, r)) do
			if not e.PB_Wrecked then
				e.PB_Wrecked = true
				e:SetNW2Bool("PB_Fort", false)
				local ph = e:GetPhysicsObject()
				if IsValid(ph) then
					ph:EnableMotion(true)
					local d = e:GetPos() - pos
					d.z = math.abs(d.z) + 60
					d:Normalize()
					ph:ApplyForceCenter(d * ph:GetMass() * F.THROW)
				end
				SafeRemoveEntityDelayed(e, F.WRECK_LIFE)
			end
		end
	end
end

local function EnemyYaw(owner, pos)
	local best, bd = nil, math.huge
	for _, b in ipairs(PB.ActiveBases()) do
		if PB.BasesHostile(owner, b) then
			local d = b:GetPos():DistToSqr(pos)
			if d < bd then best, bd = b:GetPos(), d end
		end
	end
	return best and math.deg(math.atan2(best.y - pos.y, best.x - pos.x))
end

local function Build(site, owner, pos, r, cap, now)
	local list = Alive(site)
	if not F.Want(#list, cap, owner:GetPoints(), now, F.Next[site] or 0) then return end
	local crew = PB.Infantry and F.Crew(PB.Infantry.Squads or {}, owner, pos, r + 300, PB.BasesHostile)
	F.Next[site] = now + F.Every(crew)
	local yaw = EnemyYaw(owner, pos)
	if not yaw then return end
	local x, y, pyaw = F.Slot(#list + 1, pos.x, pos.y, r, yaw)
	local g = PB.Units.GroundAt(x, y, pos.z)
	if not g or PB.Units.Wet(x, y, g, true) then return end
	local e = ents.Create("prop_physics")
	if not IsValid(e) then return end
	e:SetModel(F.MODEL)
	e:SetPos(Vector(x, y, g - F.SINK))
	e:SetAngles(Angle(0, pyaw, 0))
	e:Spawn()
	Rise(e, x, y, g)
	e:SetNW2Bool("PB_Fort", true) -- the war map draws it (cl_warmap.lua)
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	e.PB_Fort = site
	owner:SetPoints(owner:GetPoints() - F.COST)
	list[#list + 1] = e
	local ta = math.rad(pyaw)
	local tx, ty = math.cos(ta) * F.LEN * 0.3, math.sin(ta) * F.LEN * 0.3
	PB.Strike.Block(x + tx, y + ty, g + 20, F.BLOCK_R, e)
	PB.Strike.Block(x - tx, y - ty, g + 20, F.BLOCK_R, e)
end

--- One pass over every held zone and active base.
function F.Think(now)
	for _, z in ipairs(PB.Zones and PB.Zones.All() or {}) do
		local o = z:GetOwnerBase()
		if IsValid(o) and not z:GetContested() then Build(z, o, z:GetPos(), z:GetRadius() * 0.6, F.PER_ZONE, now) end
	end
	for _, b in ipairs(PB.ActiveBases()) do Build(b, b, b:GetPos(), F.BASE_R, F.PER_BASE, now) end
end

if timer and timer.Create then timer.Create("PB_Fort", 5, 0, function() F.Think(CurTime()) end) end
