-- Fortifications: a side's held frontier (sv_sectors.lua) and its bases grow concrete cover. Each side fortifies up to
-- CELLS_MAX of its frontier cells, the most valuable and exposed first (Sectors.FortCells: no enemy standing in them).
-- Every EVERY s each site whose owner can spare COST (keeping RESERVE for vehicles) gets one piece, up to PER_CELL
-- (PER_BASE), of one joined wall planned from the ground around it (F.PlanWall): pieces are always joined into walls, never scattered; the wall faces
-- out (a cell: toward the ground the side does not hold; a base: the nearest hostile base) at about CELL_R (BASE_R),
-- covers only the open approaches (where a building or a cliff already closes the view out, the wall ends against it),
-- takes the crest when higher ground is near, breaks at a cliff step or water, and is laid end to end in one model,
-- from the middle outward, so every new piece joins one already standing; a lost piece is rebuilt in its own place.
-- Its ends stay open: the side's vehicles drive round them. Pieces belong to the site, not the side: a captured cell's cover serves its new owner; cells laid
-- again take their cover with them. Each piece is two low sight blockers
-- (TW.Strike.Block, BLOCK_R at hull height), so hull-down search, infantry cover and vehicle sight use it while the
-- prop stands (vehicle weapons damage props like any other).
-- Engineers: cover is built by infantry: a squad of the owner's side (or an ally's) inside a site is its work crew
-- (F.Crew), and without one the site builds nothing. The crew's kind picks the look (F.CoverModel: Combine barricades,
-- Resistance scrap); swarm kinds (zombies, antlions) build nothing. Each piece rises out of the ground over RISE s in dust where the
-- crew digs it in.
-- Minefields: once a cell's cover is complete its crew buries AT mines (MINES per cell, MINE_COST each) a ring MINE_OUT
-- beyond the cover, facing the enemy. A mine is a frozen debris-group prop (vehicles roll over it) that belongs to the
-- side that laid it: a hostile TW vehicle, or a player of a hostile side in a vehicle, within MINE_R of it (and level
-- with it) sets it off as a TW.Blast of MINE_FILLER kg. A capture does not change sides: the old owner's mines stay live.
-- Counterplay: a hostile squad within SAP_R of a mine defuses it (one per squad per fort pass), and any damage to a mine
-- (a shot, a blast) sets it off where it lies. Either way the field is known (F.Known).
-- Players lay mines too (tw_mine, TW menu): on the ground they aim at within PLACE_R, out of a vehicle, MINE_COST from
-- their side's supply (no reserve kept), up to PLAYER_MINES each; the mine is their side's, like an engineer's.

TW.Fort = TW.Fort or {}
local F = TW.Fort
F.MODEL = "models/props_c17/concrete_barrier001a.mdl"
F.COST, F.RESERVE, F.EVERY, F.PER_CELL, F.PER_BASE, F.CELLS_MAX, F.CELL_R = 15, 150, 8, 4, 8, 6, 450
F.GAP, F.LEN, F.BLOCK_R, F.BASE_R = 180, 100, 45, 700
F.Pieces = F.Pieces or setmetatable({}, { __mode = "k" }) -- site -> { ent, ... }
F.Next = F.Next or setmetatable({}, { __mode = "k" })
F.RISE, F.SINK = 2, 60
-- The wall plan: WALL_SPAN degrees either side of the facing, sampled every WALL_STEP; at each the ground at WALL_RADII
-- of the radius, the crest taken when WALL_CREST higher; a step over WALL_STEP_Z or world between two samples breaks
-- the wall; pieces overlap to WALL_FIT of their length (no light between them). The middle, where the side's own troops
-- go out toward the enemy, is left open as a gate WALL_GATE wide: a wall with no way through traps its own army.
F.WALL_GATE, F.WALL_BAR = 180, 2
F.WALL_SPAN, F.WALL_STEP, F.WALL_RADII, F.WALL_CREST, F.WALL_STEP_Z, F.WALL_EYE, F.WALL_FIT = 80, 4, { 1, 0.85, 1.15 }, 16, 48, 40, 0.95
F.Plans = F.Plans or setmetatable({}, { __mode = "k" }) -- site -> { Model, Pieces }

--- One sample of the wall line in direction Deg (degrees from the facing): the ground at the radius, or a crest WALL_CREST
--- higher at another of WALL_RADII; nil when there is no dry ground there or the world already closes that way.
local function WallPoint(cx, cy, cz, radius, yaw, deg, ground, blocked)
	local angle = math.rad(yaw + deg)
	local cosA, sinA = math.cos(angle), math.sin(angle)
	local best
	for _, scale in ipairs(F.WALL_RADII) do
		local x, y = cx + cosA * radius * scale, cy + sinA * radius * scale
		local z = ground(x, y, cz)
		if z and (not best or z > best.Z + F.WALL_CREST) then best = { X = x, Y = y, Z = z, Deg = deg } end
	end
	if best and blocked(Vector(cx, cy, cz + F.WALL_EYE), Vector(best.X, best.Y, best.Z + F.WALL_EYE)) then return nil end
	return best
end

--- Pieces laid end to end along a run of wall points: each Stride long, at the mid of its chord, Yaw its direction.
local function CutRun(run, stride, out)
	local dense = 4
	local ax, ay, az, adeg = run[1].X, run[1].Y, run[1].Z, run[1].Deg
	for i = 2, #run do
		local from, to = run[i - 1], run[i]
		local steps = math.max(1, math.ceil(math.sqrt((to.X - from.X) ^ 2 + (to.Y - from.Y) ^ 2) / dense))
		for s = 1, steps do
			local f = s / steps
			local x, y = from.X + (to.X - from.X) * f, from.Y + (to.Y - from.Y) * f
			if (x - ax) ^ 2 + (y - ay) ^ 2 >= stride * stride then
				local z, deg = from.Z + (to.Z - from.Z) * f, from.Deg + (to.Deg - from.Deg) * f
				out[#out + 1] = { X = (ax + x) / 2, Y = (ay + y) / 2, Z = (az + z) / 2, Deg = (adeg + deg) / 2,
					Yaw = math.deg(math.atan2(y - ay, x - ax)) }
				ax, ay, az, adeg = x, y, z, deg
			end
		end
	end
end

--- Plans a site's wall around Cx, Cy, Cz facing Yaw (degrees) at about Radius, from pieces PieceLen long. Ground(x, y, z):
--- the dry ground height there, else nil; Blocked(a, b): world between two points. Returns the pieces in build order,
--- { X, Y, Z, Yaw (the wall's direction), Deg (off the facing) }: the gateposts first, then outward, so each new piece
--- joins one already built (or starts against what closes the way).
function F.PlanWall(cx, cy, cz, radius, yaw, pieceLen, ground, blocked)
	local runs, run = {}, {}
	local gate = math.deg(F.WALL_GATE / 2 / radius)
	for deg = -F.WALL_SPAN, F.WALL_SPAN, F.WALL_STEP do
		local point = math.abs(deg) >= gate and WallPoint(cx, cy, cz, radius, yaw, deg, ground, blocked) or nil
		local last = run[#run]
		if point and last and (math.abs(point.Z - last.Z) > F.WALL_STEP_Z
			or blocked(Vector(last.X, last.Y, last.Z + 30), Vector(point.X, point.Y, point.Z + 30))) then
			runs[#runs + 1], run = run, {}
		end
		if point then run[#run + 1] = point elseif #run > 0 then runs[#runs + 1], run = run, {} end
	end
	if #run > 0 then runs[#runs + 1] = run end
	local pieces = {}
	for _, points in ipairs(runs) do
		if #points >= 2 then
			-- Cut from the end nearest the facing, so a gatepost stands right at the gate; a reversed run keeps its pieces'
			-- faces outward by turning them back
			local reversed = math.abs(points[#points].Deg) < math.abs(points[1].Deg)
			if reversed then
				local back = {}
				for i = #points, 1, -1 do back[#back + 1] = points[i] end
				points = back
			end
			local first = #pieces + 1
			CutRun(points, pieceLen * F.WALL_FIT, pieces)
			if reversed then for i = first, #pieces do pieces[i].Yaw = (pieces[i].Yaw + 360) % 360 - 180 end end
		end
	end
	table.sort(pieces, function(a, b) return math.abs(a.Deg) < math.abs(b.Deg) end)
	return pieces
end

--- The model a kind builds its walls from: the longest installed piece of its Cover list (short pieces read as a row of
--- teeth, not a wall), else F.MODEL. Valid (optional) rejects a model that is not installed.
function F.WallModel(kindDef, valid)
	local best, bestLength = nil, 0
	for _, model in ipairs(kindDef and kindDef.Cover or {}) do
		if not valid or valid(model) then
			local length = F.ModelSpan(model)
			if length > bestLength then best, bestLength = model, length end
		end
	end
	return best or F.MODEL
end

--- A model's length along the wall, the yaw to add so it runs along the wall, and its depth (cached). A prop faces its
--- +X (a barricade's shield, a barrier's face), so its wall runs along its Y even when a floor plate makes it deeper
--- than wide; only a bar clearly longer along X (WALL_BAR times its Y) is laid along X.
F.Spans = F.Spans or {}
function F.ModelSpan(model)
	local span = F.Spans[model]
	if not span then
		local ent = ents.Create("prop_physics")
		local mins, maxs = Vector(-50, -10, 0), Vector(50, 10, 40)
		if IsValid(ent) then
			ent:SetModel(model)
			mins, maxs = ent:OBBMins(), ent:OBBMaxs()
			ent:Remove()
		end
		local sizeX, sizeY = maxs.x - mins.x, maxs.y - mins.y
		span = sizeX >= sizeY * F.WALL_BAR and { sizeX, 0, sizeY } or { sizeY, -90, sizeX }
		F.Spans[model] = span
	end
	return span[1], span[2], span[3] or 20
end

--- Where a piece Length long and Depth thick, centred at X, Y along Yaw, sits on sloping ground (a level piece on a slope
--- buries its corners and is drawn black): the ground
--- under its two ends and its two faces (Ground(x, y, z) as in F.PlanWall, near Z). Returns the height of its centre
--- on that ground and the rise from end to end and from face to face; nil when any of them has no dry ground (it then
--- stands level).
function F.Footing(x, y, yaw, length, depth, z, ground)
	local radians = math.rad(yaw)
	local alongX, alongY = math.cos(radians) * length / 2, math.sin(radians) * length / 2
	local acrossX, acrossY = -math.sin(radians) * depth / 2, math.cos(radians) * depth / 2
	local endA, endB = ground(x - alongX, y - alongY, z + 30), ground(x + alongX, y + alongY, z + 30)
	local faceA, faceB = ground(x - acrossX, y - acrossY, z + 30), ground(x + acrossX, y + acrossY, z + 30)
	if not (endA and endB and faceA and faceB) then return nil end
	return (endA + endB + faceA + faceB) / 4, endB - endA, faceB - faceA
end

--- The cover model the Index-th piece of Kind's wall uses: the kind's Cover list in turn (sv_infantry.lua), else F.MODEL.
--- Valid (optional) rejects a model that is not installed.
function F.CoverModel(kindDef, index, valid)
	local list = kindDef and kindDef.Cover
	local model = list and list[(index - 1) % #list + 1]
	if model and (not valid or valid(model)) then return model end
	return F.MODEL
end

--- The first squad in Squads ({Pos, Base, Members}) friendly to Owner within R of Pos, or nil.
function F.Crew(squads, owner, pos, radius, hostile)
	local radiusSqr = radius * radius
	for _, squad in ipairs(squads) do
		if squad.Pos and not squad.Bailed and squad.Members and #squad.Members > 0 and not hostile(owner, squad.Base) and squad.Pos:DistToSqr(pos) < radiusSqr then return squad end -- Bailed: prisoners, crews going home
	end
end

-- Raises ent from F.SINK under ground to ground over F.RISE s.
local function Rise(ent, x, y, ground)
	local start, id = CurTime(), "TW_FortRise" .. ent:EntIndex()
	ent.TW_RiseEnd = start + F.RISE -- still coming up until then (the ledger probe skips it)
	local effect = EffectData()
	effect:SetOrigin(Vector(x, y, ground))
	effect:SetScale(1)
	util.Effect("ThumperDust", effect, true, true)
	timer.Create(id, 0.1, F.RISE * 10 + 1, function()
		if not IsValid(ent) then timer.Remove(id) return end
		local frac = math.min((CurTime() - start) / F.RISE, 1)
		ent:SetPos(Vector(x, y, ground - F.SINK * (1 - frac)))
	end)
end

--- Slot index of a site's arc around Cx, Cy at the given radius facing Yaw (degrees): X, Y and the piece's yaw. The
--- barrier model is long along its local Y, so its yaw is the radial direction: the wall runs along the arc.
function F.Slot(index, cx, cy, radius, yaw)
	local step = math.floor(index / 2) * (index % 2 == 0 and 1 or -1)
	local angle = math.rad(yaw) + step * (F.LEN + F.GAP) / radius
	return cx + math.cos(angle) * radius, cy + math.sin(angle) * radius, math.deg(angle)
end

--- Whether anything solid but the world stands where a barrier would rise at X, Y (ground Ground): a vehicle part, a
--- prop, a player or a soldier.
function F.Occupied(x, y, ground)
	for _, ent in ipairs(ents.FindInSphere(Vector(x, y, ground + 40), F.LEN * 0.7)) do
		if IsValid(ent) and not ent.TW_Fort and (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or IsValid(ent:GetPhysicsObject())) then return true end
	end
	return false
end

--- Whether a site with count of Cap pieces builds one now (Cost: F.COST unless given).
function F.Want(count, cap, points, now, nextAt, cost)
	return count < cap and points >= (cost or F.COST) + F.RESERVE and now >= nextAt
end

F.MINE_MODEL = "models/props_combine/combine_mine01.mdl"
F.MINES, F.MINE_MAX, F.MINE_OUT, F.MINE_R, F.MINE_DZ, F.MINE_FILLER, F.MINE_COST = 3, 40, 450, 110, 150, 8, 10
F.Mines = F.Mines or {} -- { Ent, Base, Site, X, Y, Z }
-- A blown mine gives its field away: for KNOWN_LIFE s routes of sides hostile to the layer avoid KNOWN_R around it.
F.KNOWN_LIFE, F.KNOWN_R, F.KNOWN_W, F.KNOWN_MAX = 600, 650, 15, 12
F.Known = F.Known or {} -- { X, Y, Base, Until }

--- Appends flat A* avoidances (sv_nav.lua NodePenalty) for the live known fields hostile to Base.
function F.MineAvoid(known, base, avoid, now, hostile)
	for _, field in ipairs(known) do
		if field.Until > now and hostile(field.Base, base) then avoid[#avoid + 1] = { Vector(field.X, field.Y, 0), F.KNOWN_R * F.KNOWN_R, F.KNOWN_W, true } end
	end
end

--- Standing cover for a vehicle's route (Unit:Repath): the nav graph is built before any wall rises, so routes ran into
--- the barriers and wedged hulls on them. Each piece is a flat avoid circle half its length plus most of the hull's
--- footprint across (the circles of one wall join; its open ends stay drivable), the nearest COVER_AVOID_MAX to From.
F.COVER_AVOID_W, F.COVER_AVOID_MAX = 6, 32
local CoverNear = {}
function F.CoverAvoid(pieces, from, footprint, avoid)
	local count = 0
	for _, list in pairs(pieces) do
		for _, ent in ipairs(list) do
			if IsValid(ent) then
				count = count + 1
				local pos = ent:GetPos()
				CoverNear[count] = { pos, (pos.x - from.x) ^ 2 + (pos.y - from.y) ^ 2 }
			end
		end
	end
	for i = count + 1, #CoverNear do CoverNear[i] = nil end
	table.sort(CoverNear, function(a, b) return a[2] < b[2] end)
	local r = F.LEN / 2 + footprint * 0.6
	for i = 1, math.min(count, F.COVER_AVOID_MAX) do avoid[#avoid + 1] = { CoverNear[i][1], r * r, F.COVER_AVOID_W, true } end
end

--- Index of the first of Mines that a vehicle of Base at X, Y, Z sets off, or nil.
function F.Tripped(mines, x, y, z, base, radius, hostile)
	local radiusSqr = radius * radius
	for i, mine in ipairs(mines) do
		local dx, dy = mine.X - x, mine.Y - y
		if dx * dx + dy * dy < radiusSqr and math.abs(mine.Z - z) < F.MINE_DZ and hostile(mine.Base, base) then return i end
	end
end

local function MinesAt(site, owner)
	local count = 0
	for _, mine in ipairs(F.Mines) do if mine.Site == site and mine.Base == owner then count = count + 1 end end
	return count
end

local function Lay(site, owner, x, y, ground)
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return end
	ent:SetModel(F.MINE_MODEL)
	ent:SetPos(Vector(x, y, ground - 4))
	ent:Spawn()
	ent:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	ent:SetNW2Bool("TW_Mine", true)
	ent.TW_Mine = true
	ent:SetNW2Entity("TW_MineBase", owner) -- the war map tints it (cl_warmap.lua)
	owner:SetPoints(owner:GetPoints() - F.MINE_COST)
	local ply = site.IsPlayer and site:IsPlayer() and site or nil -- tw_mine: its kills are the player's (TW.DamageCredit)
	F.Mines[#F.Mines + 1] = { Ent = ent, Base = owner, Site = site, Ply = ply, X = x, Y = y, Z = ground }
	local effect = EffectData()
	effect:SetOrigin(Vector(x, y, ground))
	util.Effect("ThumperDust", effect, true, true)
end

F.SAP_R = 220

--- The first squad hostile to Mine's side within SAP_R of it, or nil.
function F.Sapper(squads, mine, hostile)
	return F.Crew(squads, mine.Base, Vector(mine.X, mine.Y, mine.Z), F.SAP_R, function(a, b) return not hostile(a, b) end)
end

local function Blow(i, defused)
	local m = table.remove(F.Mines, i)
	if not IsValid(m.Ent) then return end
	local pos = m.Ent:GetPos() + Vector(0, 0, 8)
	m.Ent:Remove()
	if defused then
		local effect = EffectData()
		effect:SetOrigin(pos)
		util.Effect("ThumperDust", effect, true, true)
	else
		TW.Boom(pos, F.MINE_FILLER, IsValid(m.Ply) and m.Ply or nil)
	end
	local now, known = CurTime(), F.Known
	for index = #known, 1, -1 do if known[index].Until <= now then table.remove(known, index) end end
	if #known >= F.KNOWN_MAX then table.remove(known, 1) end
	known[#known + 1] = { X = m.X, Y = m.Y, Base = m.Base, Until = now + F.KNOWN_LIFE }
end

F.PLACE_R, F.PLAYER_MINES = 250, 4

--- Whether a player may bury a mine Dist from them on ground (HitWorld) with Points of side supply and Laid mines down.
--- Returns true, or false and why.
function F.CanPlace(dist, hitWorld, points, laid)
	if laid >= F.PLAYER_MINES then return false, "You already have " .. laid .. " mines down." end
	if dist > F.PLACE_R then return false, "Aim at the ground closer to you." end
	if not hitWorld then return false, "Mines go in the ground." end
	if points < F.MINE_COST then return false, "Your side needs " .. F.MINE_COST .. " supply for a mine." end
	return true
end

function F.PlayerMine(ply)
	local side = IsValid(ply) and TW.PlayerBase(ply)
	if not IsValid(side) then return false, "Join a side first (TW menu)." end
	if not ply:Alive() then return false, "You cannot dig a mine while you are down." end
	if ply:InVehicle() then return false, "Get out of the vehicle to dig a mine in." end
	if #F.Mines >= F.MINE_MAX then return false, "The map holds as many mines as it can." end
	local trace = ply:GetEyeTrace()
	local ok, why = F.CanPlace(trace.HitPos:Distance(ply:GetPos()), trace.HitWorld and trace.HitNormal.z > 0.7, side:GetPoints(), MinesAt(ply, side))
	if not ok then return false, why end
	if TW.Units.Wet(trace.HitPos.x, trace.HitPos.y, trace.HitPos.z, true) then return false, "Not in water." end
	Lay(ply, side, trace.HitPos.x, trace.HitPos.y, trace.HitPos.z)
	return true
end

--- Sets off every mine a hostile vehicle stands on.
function F.MineTick()
	local mines = F.Mines
	for i = #mines, 1, -1 do if not IsValid(mines[i].Ent) or not IsValid(mines[i].Base) then
		if IsValid(mines[i].Ent) then mines[i].Ent:Remove() end
		table.remove(mines, i)
	end end
	if #mines == 0 then return end
	for _, unit in ipairs(TW.Units.List or {}) do
		local pos = unit.Alive and unit.Pos
		local i = pos and F.Tripped(mines, pos.x, pos.y, pos.z, unit.Base, F.MINE_R, TW.BasesHostile)
		if i then Blow(i) if #mines == 0 then return end end
	end
	for _, ply in ipairs(player.GetAll()) do
		local side = ply:InVehicle() and TW.PlayerBase(ply)
		if IsValid(side) then
			local pos = ply:GetVehicle():GetPos()
			local i = F.Tripped(mines, pos.x, pos.y, pos.z, side, F.MINE_R, TW.BasesHostile)
			if i then Blow(i) if #mines == 0 then return end end
		end
	end
end

local function Alive(site)
	local list = F.Pieces[site]
	if not list then list = {} F.Pieces[site] = list end
	for i = #list, 1, -1 do if not IsValid(list[i]) then table.remove(list, i) end end
	return list
end

-- A TW explosion (TW.Blast) wrecks the barriers within BREAK_R: each is thrown clear and removed WRECK_LIFE s later,
-- its blockers going with it; the site builds a new piece in its slot.
F.BREAK_R, F.WRECK_LIFE, F.THROW = 160, 8, 450

--- The pieces of List within radius of Pos.
function F.Hit(list, pos, radius)
	local out, radiusSqr = {}, radius * radius
	for _, ent in ipairs(list) do if IsValid(ent) and ent:GetPos():DistToSqr(pos) < radiusSqr then out[#out + 1] = ent end end
	return out
end

--- Wrecks every placed barrier within radius of Pos.
function F.Wreck(pos, radius)
	for _, list in pairs(F.Pieces) do
		for _, ent in ipairs(F.Hit(list, pos, radius)) do
			if not ent.TW_Wrecked then
				ent.TW_Wrecked = true
				ent:SetNW2Bool("TW_Fort", false)
				local ph = ent:GetPhysicsObject()
				if IsValid(ph) then
					ph:EnableMotion(true)
					local offset = ent:GetPos() - pos
					offset.z = math.abs(offset.z) + 60
					offset:Normalize()
					ph:ApplyForceCenter(offset * ph:GetMass() * F.THROW)
				end
				SafeRemoveEntityDelayed(ent, F.WRECK_LIFE)
			end
		end
	end
end

local function EnemyYaw(owner, pos)
	local best, bestDistSqr = nil, math.huge
	for _, base in ipairs(TW.ActiveBases()) do
		if TW.BasesHostile(owner, base) then
			local distSqr = base:GetPos():DistToSqr(pos)
			if distSqr < bestDistSqr then best, bestDistSqr = base:GetPos(), distSqr end
		end
	end
	return best and math.deg(math.atan2(best.y - pos.y, best.x - pos.x))
end

local function Build(site, owner, pos, radius, cap, now, mineCap, yaw)
	local list = Alive(site)
	local planned = F.Plans[site]
	if planned then cap = math.min(cap, #planned.Pieces) end -- the wall is as long as its open ground, not longer
	local cover, laid = F.Want(#list, cap, owner:GetPoints(), now, F.Next[site] or 0), mineCap and #list >= cap and MinesAt(site, owner)
	local mine = laid and #F.Mines < F.MINE_MAX and F.Want(laid, mineCap, owner:GetPoints(), now, F.Next[site] or 0, F.MINE_COST)
	if not (cover or mine) then return end
	local crew = TW.Infantry and F.Crew(TW.Infantry.Squads or {}, owner, pos, radius + 300, TW.BasesHostile)
	if not crew then return end
	local kindDef = TW.Infantry.Kinds and TW.Infantry.Kinds[crew.Kind]
	if kindDef and kindDef.Swarm then return end -- a horde digs nothing: it holds ground with bodies
	F.Next[site] = now + F.EVERY
	yaw = yaw or EnemyYaw(owner, pos)
	if not yaw then return end
	if mine then
		local x, y = F.Slot(laid + 1, pos.x, pos.y, radius + F.MINE_OUT, yaw)
		local ground = TW.Units.GroundAt(x, y, pos.z)
		if ground and not TW.Units.Wet(x, y, ground, true) then Lay(site, owner, x, y, ground) end
		return
	end
	local model = F.WallModel(kindDef, util.IsValidModel) -- one model per wall: its pieces meet end to end
	local length, turn, depth = F.ModelSpan(model)
	local units = TW.Units
	local function DryGround(gx, gy, gz)
		local ground = units.GroundAt(gx, gy, gz)
		return ground and not units.Wet(gx, gy, ground, true) and ground or nil
	end
	local plan = F.Plans[site]
	if not plan or (plan.Model ~= model and #list == 0) then
		plan = { Model = model, Pieces = F.PlanWall(pos.x, pos.y, pos.z, radius, yaw, length, DryGround,
			function(a, b) return util.TraceLine({ start = a, endpos = b, mask = MASK_SOLID_BRUSHONLY }).Hit end) }
		F.Plans[site] = plan
	end
	local taken = {}
	for _, ent in ipairs(list) do if ent.TW_Slot then taken[ent.TW_Slot] = true end end
	local slot
	for k = 1, math.min(cap, #plan.Pieces) do if not taken[k] then slot = k break end end
	if not slot then return end
	local piece = plan.Pieces[slot]
	local x, y, pyaw = piece.X, piece.Y, piece.Yaw
	local ground = TW.Units.GroundAt(x, y, piece.Z + 30) or piece.Z
	-- Set down on the slope, not level: a level piece on a slope had its uphill corners in the ground (drawn black).
	local angles = Angle(0, pyaw + turn, 0)
	local seat, rise, tilt = F.Footing(x, y, pyaw, length, depth, ground, DryGround)
	if seat then
		local radians = math.rad(pyaw)
		local along = Vector(math.cos(radians) * length, math.sin(radians) * length, rise):GetNormalized()
		local across = Vector(-math.sin(radians) * depth, math.cos(radians) * depth, tilt)
		local up = along:Cross(across):GetNormalized()
		if up.z < 0 then up = -up end
		local forward = turn == 0 and along or along:Cross(up) -- the model's long axis is its X (turn 0) or its Y
		angles, ground = forward:AngleEx(up), seat
	end
	if F.Occupied(x, y, ground) then return end -- a barrier rising into a vehicle threw it; try again next pass
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return end
	ent:SetModel(plan.Model)
	ent:SetPos(Vector(x, y, ground - F.SINK))
	ent:SetAngles(angles)
	ent.TW_Slot = slot
	ent:Spawn()
	Rise(ent, x, y, ground)
	ent:SetNW2Bool("TW_Fort", true) -- the war map draws it (cl_warmap.lua)
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	ent.TW_Fort = site
	owner:SetPoints(owner:GetPoints() - F.COST)
	list[#list + 1] = ent
	local radians = math.rad(pyaw) -- along the wall
	local tx, ty = math.cos(radians) * length * 0.3, math.sin(radians) * length * 0.3
	TW.Strike.Block(x + tx, y + ty, ground + 20, F.BLOCK_R, ent)
	TW.Strike.Block(x - tx, y - ty, ground + 20, F.BLOCK_R, ent)
end

-- Cell sites: one object per cell of the current layout (Sectors.Gen), so cover and mines stay keyed to their cell.
F.CellSites, F.SitesGen = F.CellSites or {}, F.SitesGen or 0
--- Drops the cover of cells laid before the current layout.
function F.SyncCells()
	local gen = TW.Sectors and TW.Sectors.Gen or 0
	if F.SitesGen == gen then return end
	for _, old in pairs(F.CellSites) do F.SiteRemoved(old) end
	F.CellSites, F.SitesGen = {}, gen
end
--- The site object of cell I.
function F.CellSite(i)
	F.SyncCells()
	local site = F.CellSites[i]
	if not site then site = { Cell = i } F.CellSites[i] = site end
	return site
end

--- One pass over every side's frontier cells to fortify and every active base.
function F.Think(now)
	local sectors = TW.Sectors
	if sectors and sectors.N > 0 then
		for _, base in ipairs(TW.ActiveBases()) do
			local profile = TW.Doctrine and TW.Doctrine.Of(base) -- how much this side digs in (sh_doctrine.lua)
			local cells, perCell = profile and profile.FortCells or F.CELLS_MAX, profile and profile.FortPerCell or F.PER_CELL
			for _, i in ipairs(cells > 0 and sectors.FortCells(base, cells) or {}) do
				Build(F.CellSite(i), base, sectors.Spot[i], F.CELL_R, perCell, now, F.MINES, sectors.OutwardYaw(i, base))
			end
		end
	end
	for _, base in ipairs(TW.ActiveBases()) do Build(base, base, base:GetPos(), F.BASE_R, F.PER_BASE, now) end
	local expand = TW.Expand -- forward posts are fortified like bases (sv_expand.lua)
	for _, post in ipairs(expand and expand.Posts or {}) do
		if IsValid(post.Owner) then Build(post, post.Owner, post.Pos, expand.POST_R, expand.PER_POST, now) end
	end
	local busy, squads = {}, TW.Infantry and TW.Infantry.Squads or {}
	for i = #F.Mines, 1, -1 do
		local sapper = F.Sapper(squads, F.Mines[i], TW.BasesHostile)
		if sapper and not busy[sapper] then busy[sapper] = true Blow(i, true) end
	end
end

timer.Create("TW_Fort", 5, 0, function() if TW.CV.Enabled:GetBool() then F.Think(CurTime()) end end)
timer.Create("TW_Mines", 0.25, 0, function() if TW.CV.Enabled:GetBool() then F.MineTick(CurTime()) end end)
if concommand and concommand.Add then
	concommand.Add("tw_mine", function(ply)
		local ok, why = F.PlayerMine(ply)
		if TW.NotifyPlayer then TW.NotifyPlayer(ply, ok and "Mine buried. Hostile vehicles that drive over it set it off." or why, ok and Color(130, 230, 140) or Color(255, 110, 90)) end
	end, nil, "Bury an anti-tank mine in the ground you aim at (costs your side supply).")
end
--- The war is over: every cell's cover, every mine and every forward post (with its cache and nests) goes, so nothing
--- is left standing on the map. Bases'
--- own cover goes with each base (EntityRemoved).
function F.Clear()
	for _, site in pairs(F.CellSites) do F.SiteRemoved(site) end
	F.CellSites = {}
	for i = #F.Mines, 1, -1 do
		if IsValid(F.Mines[i].Ent) then F.Mines[i].Ent:Remove() end
		F.Mines[i] = nil
	end
	local expand = TW.Expand
	for i = #(expand and expand.Posts or {}), 1, -1 do expand.Fall(i, nil) end
end

--- A removed base, or cells laid again, take their cover with them, not left standing into the next war.
function F.SiteRemoved(site)
	local list = F.Pieces[site]
	if not list then return end
	F.Pieces[site], F.Next[site] = nil, nil
	for _, ent in ipairs(list) do if IsValid(ent) then ent:Remove() end end
end

if hook and hook.Add then
	hook.Add("EntityRemoved", "TW_Fort", function(ent) if F.Pieces[ent] then F.SiteRemoved(ent) end end)
	hook.Add("TW_SectorsBuilt", "TW_Fort", function() F.SyncCells() end)
	hook.Add("EntityTakeDamage", "TW_Mines", function(ent)
		if not ent.TW_Mine then return end
		for i, m in ipairs(F.Mines) do if m.Ent == ent then timer.Simple(0, function() if F.Mines[i] and F.Mines[i].Ent == ent then Blow(i) end end) return end end
	end)
end
