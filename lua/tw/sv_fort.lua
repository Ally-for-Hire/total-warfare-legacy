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
-- Resistance scrap); swarm kinds (zombies, antlions) build nothing. A piece goes up only at a slot a crew member stands
-- by, on its floor (F.Builder; with nobody by any, the crew is sent to dig there): a slot no man can reach is never
-- bought for. With the haul it is bought at its side's depot where a man stands and he carries it to the slot, sets it
-- down and works it until it is fixed (sv_haul.lua). A fallen carrier leaves the piece where it is; F.Recruit sends
-- another man. Pieces of a wall still in transit are no standing wall (Hold, Strays).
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
F.COST, F.RESERVE, F.EVERY, F.PER_CELL, F.PER_BASE, F.CELLS_MAX, F.CELL_R = 2, 40, 8, 4, 8, 6, 450
F.GAP, F.LEN, F.BLOCK_R, F.BASE_R = 180, 100, 45, 700
F.Pieces = F.Pieces or setmetatable({}, { __mode = "k" }) -- site -> { ent, ... }
F.Next = F.Next or setmetatable({}, { __mode = "k" })
F.RISE, F.SINK = 6, 60
F.BUILD_REACH, F.BUILD_FLOOR, F.KNOCK_EVERY = 200, 96, 0.6 -- a builder stands this near the piece, on its floor; hammer blows
F.KNOCKS = { "physics/concrete/concrete_impact_hard1.wav", "physics/concrete/concrete_impact_hard2.wav", "physics/metal/metal_box_impact_hard2.wav" }
-- The wall plan: WALL_SPAN degrees either side of the facing, sampled every WALL_STEP; at each the ground at WALL_RADII
-- of the radius, the crest taken when WALL_CREST higher; a step over WALL_STEP_Z or world between two samples breaks
-- the wall; pieces overlap to WALL_FIT of their length (no light between them). The middle, where the side's own troops
-- go out toward the enemy, is left open as a gate WALL_GATE wide: a wall with no way through traps its own army.
F.WALL_GATE, F.WALL_BAR = 380, 2 -- vehicles go out too: 180 u jammed 158 u howitzers in their own gate
-- A run of open ground too short for WALL_MIN pieces gets none: a lone piece is a stray prop, not a wall.
F.WALL_MIN = 2
-- A piece follows the ground only where it is one plane: when the middle of its ends and the middle of its faces differ
-- by more than FOOT_BEND (a kerb or a ledge under one face) or it would lean past FOOT_LEAN degrees, it stands level.
F.FOOT_BEND, F.FOOT_LEAN, F.BURY = 6, 30, 4
-- A wall left at fewer than WALL_MIN pieces (its crew gone, the cell no longer fortified) for STRAY_AFTER s since its
-- last piece went up sinks away: no stray piece is left standing alone. A piece a man brought by hand (F.MarkPiece) is
-- never sunk by the clock: it stands until a man or a blast takes it down.
F.STRAY_AFTER = 60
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
			if #pieces - first + 1 < F.WALL_MIN then
				for i = #pieces, first, -1 do pieces[i] = nil end
			elseif reversed then
				for i = first, #pieces do pieces[i].Yaw = (pieces[i].Yaw + 360) % 360 - 180 end
			end
		end
	end
	table.sort(pieces, function(a, b) return math.abs(a.Deg) < math.abs(b.Deg) end)
	-- Build order: WALL_MIN joined pieces on the gate's nearer side, then WALL_MIN on the other, then the sides in turn,
	-- so the first pieces up are a joined wall and not two lone gateposts.
	local sides = { {}, {} }
	local first = pieces[1] and (pieces[1].Deg < 0 and 1 or 2)
	for _, piece in ipairs(pieces) do local side = sides[piece.Deg < 0 and 1 or 2] side[#side + 1] = piece end
	if not first then return pieces end
	local a, b = sides[first], sides[3 - first]
	local order, ia, ib = {}, 1, 1
	local function Take(list, i, n)
		for _ = 1, n do if list[i] then order[#order + 1] = list[i] i = i + 1 end end
		return i
	end
	ia = Take(a, ia, F.WALL_MIN)
	ib = Take(b, ib, F.WALL_MIN)
	while a[ia] or b[ib] do
		ia = Take(a, ia, 1)
		ib = Take(b, ib, 1)
	end
	return order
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

--- Whether a model is installed, asked of the engine once per model (cached): every fort pass picks each site's wall
--- model, and util.IsValidModel is engine file work each time it is asked, while its answer holds for the session.
F.Valid = F.Valid or {}
function F.Installed(model)
	local valid = F.Valid[model]
	if valid == nil then
		valid = util.IsValidModel(model) == true
		F.Valid[model] = valid
	end
	return valid
end

--- A model's length along the wall, the yaw to add so it runs along the wall, its depth and how far below its origin it
--- reaches (cached). A prop faces its +X (a barricade's shield, a barrier's face), so its wall runs along its Y even when
--- a floor plate makes it deeper than wide; only a bar clearly longer along X (WALL_BAR times its Y) is laid along X.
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
		span = sizeX >= sizeY * F.WALL_BAR and { sizeX, 0, sizeY, -mins.z } or { sizeY, -90, sizeX, -mins.z }
		F.Spans[model] = span
	end
	return span[1], span[2], span[3] or 20, span[4] or 0
end

--- Where a piece Length long and Depth thick, centred at X, Y along Yaw, sits on sloping ground (a level piece on a slope
--- buries its corners and is drawn black): the ground
--- under its two ends and its two faces (Ground(x, y, z) as in F.PlanWall, near Z). Returns the height of its centre
--- on that ground and the rise from end to end and from face to face; nil when any of them has no dry ground, the
--- ground under it is no plane (FOOT_BEND) or it would lean past FOOT_LEAN (it then stands level).
function F.Footing(x, y, yaw, length, depth, z, ground)
	local radians = math.rad(yaw)
	local alongX, alongY = math.cos(radians) * length / 2, math.sin(radians) * length / 2
	local acrossX, acrossY = -math.sin(radians) * depth / 2, math.cos(radians) * depth / 2
	local endA, endB = ground(x - alongX, y - alongY, z + 30), ground(x + alongX, y + alongY, z + 30)
	local faceA, faceB = ground(x - acrossX, y - acrossY, z + 30), ground(x + acrossX, y + acrossY, z + 30)
	if not (endA and endB and faceA and faceB) then return nil end
	if math.abs((endA + endB) - (faceA + faceB)) / 2 > F.FOOT_BEND then return nil end
	local lean = math.tan(math.rad(F.FOOT_LEAN))
	if math.abs(endB - endA) > length * lean or math.abs(faceB - faceA) > depth * lean then return nil end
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

local function AnyAble(members, able)
	for _, man in ipairs(members) do if able(man) then return true end end
	return false
end

--- The first squad in Squads ({Pos, Base, Members}) friendly to Owner within R of Pos, or nil. With Able (man -> bool),
--- only a squad with a man Able accepts: one that cannot do the work is no crew, so the site still calls for hands.
function F.Crew(squads, owner, pos, radius, hostile, able)
	local radiusSqr = radius * radius
	for _, squad in ipairs(squads) do
		if squad.Pos and not squad.Bailed and squad.Members and #squad.Members > 0 and not hostile(owner, squad.Base) and squad.Pos:DistToSqr(pos) < radiusSqr
			and (not able or AnyAble(squad.Members, able)) then return squad end -- Bailed: prisoners, crews going home
	end
end

--- The first of Free ({ { K, X, Y, Z }, ... } in build order) with a crew member (Spots: their positions) within
--- Reach (flat) and BUILD_FLOOR (up or down) of it, and that member's index; nil when nobody stands near any.
function F.Builder(free, spots, reach)
	local reachSqr = reach * reach
	for _, slot in ipairs(free) do
		for i, at in ipairs(spots) do
			local dx, dy = at.x - slot.X, at.y - slot.Y
			if dx * dx + dy * dy <= reachSqr and math.abs(at.z - slot.Z) <= F.BUILD_FLOOR then return slot.K, i end
		end
	end
end

--- The nearest able man within Reach of Pos in the squads of Owner's side (or an ally's; not prisoners, not a swarm: Kinds
--- is TW.Infantry.Kinds) who is not in Busy ({ [man] = anything }, TW.Haul.ByMan).
function F.Hand(squads, owner, pos, reach, hostile, busy, kinds)
	local best, bestSqr = nil, reach * reach
	for _, squad in ipairs(squads) do
		local kind = kinds and kinds[squad.Kind]
		if squad.Members and not squad.Bailed and not (kind and kind.Swarm) and not hostile(owner, squad.Base) then
			for _, man in ipairs(squad.Members) do
				local distSqr = TW.Haul.Able(man) and not busy[man] and man:GetPos():DistToSqr(pos)
				if distSqr and distSqr < bestSqr then best, bestSqr = man, distSqr end
			end
		end
	end
	return best
end

--- A piece nobody is bringing (its carrier fell, or its worker did) is given the nearest man of its side, who walks to it.
function F.Recruit()
	local haul, inf = TW.Haul, TW.Infantry
	if not (haul and inf) then return end
	for _, job in ipairs(haul.Idle()) do
		local hand = IsValid(job.Ent) and F.Hand(inf.Squads or {}, job.Owner, job.Ent:GetPos(), F.DIG_REACH, TW.BasesHostile, haul.ByMan, inf.Kinds)
		if hand then haul.Take(job, hand) end
	end
end

--- Where a bought piece lies: up to DEPOT_OUT from Owner's nearest supply point to X, Y (its base or one of its forward
--- posts, which stock supply of their own: sv_expand.lua), on the ground a man standing there can reach. Returns x, y, z.
--- The ground trace starts DEPOT_PROBE u under where it normally would, so a roof over the point is not taken for the
--- ground; ground more than DEPOT_STEP u off the point's own height is not its floor, and the point's height is used.
F.DEPOT_OUT, F.DEPOT_PROBE, F.DEPOT_STEP = 160, -150, 96
function F.Depot(owner, x, y)
	local at = owner:GetPos()
	local best = (x - at.x) ^ 2 + (y - at.y) ^ 2
	for _, post in ipairs(TW.Expand and TW.Expand.Posts or {}) do
		local p = post.Owner == owner and post.Pos
		local d = p and (x - p.x) ^ 2 + (y - p.y) ^ 2
		if d and d < best then at, best = p, d end
	end
	local dx, dy = x - at.x, y - at.y
	local len = math.max(math.sqrt(dx * dx + dy * dy), 1)
	local out = math.min(len, F.DEPOT_OUT)
	local px, py = at.x + dx / len * out, at.y + dy / len * out
	local ground = TW.Units.GroundAt(px, py, at.z + F.DEPOT_PROBE)
	if not (ground and math.abs(ground - at.z) <= F.DEPOT_STEP) then ground = at.z end
	return px, py, ground
end

--- The man to carry a piece bought at Spawn (a depot point): the nearest of Hands within haul.Near of it. With none
--- there the nearest able one is ordered to the point (when the side has room for another piece) and the answer is nil:
--- nothing is bought until a man stands where the piece would appear.
function F.DepotHand(haul, owner, hands, spawn)
	local there, thereSqr, nearest, nearestSqr
	for _, man in ipairs(hands) do
		local at = man:GetPos()
		local distSqr = at:DistToSqr(spawn)
		if haul.Near(at, spawn) then
			if not there or distSqr < thereSqr then there, thereSqr = man, distSqr end
		elseif not nearest or distSqr < nearestSqr then
			nearest, nearestSqr = man, distSqr
		end
	end
	if there then return there end
	if nearest and haul.Room(owner, nearest) then haul.Summon(nearest, spawn) end
end

-- Raises ent from F.SINK under ground to ground over F.RISE s, a hammer blow every KNOCK_EVERY s while it comes up.
local function Rise(ent, x, y, ground)
	local start, id = CurTime(), "TW_FortRise" .. ent:EntIndex()
	ent.TW_RiseEnd = start + F.RISE -- still coming up until then (the ledger probe skips it)
	local effect = EffectData()
	effect:SetOrigin(Vector(x, y, ground))
	effect:SetScale(1)
	util.Effect("ThumperDust", effect, true, true)
	timer.Create(id, 0.1, F.RISE * 10 + 1, function()
		if not IsValid(ent) then timer.Remove(id) return end
		local now = CurTime()
		local frac = math.min((now - start) / F.RISE, 1)
		ent:SetPos(Vector(x, y, ground - F.SINK * (1 - frac)))
		if frac < 1 and now >= (ent.TW_NextKnock or 0) then
			ent.TW_NextKnock = now + F.KNOCK_EVERY
			ent:EmitSound(F.KNOCKS[math.random(#F.KNOCKS)], 75, math.random(90, 110), 0.8)
		end
	end)
end

F.Rise = Rise -- emplacement parts come up the same way (sv_emplace.lua)

--- Slot index of a site's arc around Cx, Cy at the given radius facing Yaw (degrees): X, Y and the piece's yaw. The
--- barrier model is long along its local Y, so its yaw is the radial direction: the wall runs along the arc.
function F.Slot(index, cx, cy, radius, yaw)
	local step = math.floor(index / 2) * (index % 2 == 0 and 1 or -1)
	local angle = math.rad(yaw) + step * (F.LEN + F.GAP) / radius
	return cx + math.cos(angle) * radius, cy + math.sin(angle) * radius, math.deg(angle)
end

--- Whether anything solid but the world and other fort pieces (a vehicle part, a prop, a player or a soldier) stands in
--- the footprint of a barrier rising at X, Y (ground Ground): Length along Yaw, Depth across it, FOOT_HEIGHT up, each
--- side FOOT_MARGIN wider. Each candidate's world box is tested against the turned footprint on both its axes.
F.FOOT_MARGIN, F.FOOT_HEIGHT = 8, 90
function F.Occupied(x, y, ground, yaw, length, depth)
	local rad = math.rad(yaw or 0)
	local ux, uy = math.cos(rad), math.sin(rad)
	local halfL, halfD = (length or F.LEN) / 2 + F.FOOT_MARGIN, (depth or F.LEN) / 2 + F.FOOT_MARGIN
	local ex, ey = math.abs(ux) * halfL + math.abs(uy) * halfD, math.abs(uy) * halfL + math.abs(ux) * halfD
	local low, top = ground + 4, ground + F.FOOT_HEIGHT
	for _, ent in ipairs(ents.FindInBox(Vector(x - ex, y - ey, low), Vector(x + ex, y + ey, top))) do
		if IsValid(ent) and not ent.TW_Fort and not (ent.IsWorld and ent:IsWorld())
			and (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or IsValid(ent:GetPhysicsObject())) then
			local lo, hi = ent:WorldSpaceAABB()
			local cx, cy, hx, hy = (lo.x + hi.x) / 2 - x, (lo.y + hi.y) / 2 - y, (hi.x - lo.x) / 2, (hi.y - lo.y) / 2
			if math.abs(cx * ux + cy * uy) <= halfL + math.abs(ux) * hx + math.abs(uy) * hy
				and math.abs(cy * ux - cx * uy) <= halfD + math.abs(uy) * hx + math.abs(ux) * hy and hi.z > low and lo.z < top then return true end
		end
	end
	return false
end

--- Whether Side still saves RESERVE for a vehicle: only while it fields fewer than its cap (at the cap, nothing it saves
--- buys one).
function F.Saving(side)
	if not (side.GetUnitCount and (side.GetCapNow or side.GetMaxUnits)) then return true end
	return side:GetUnitCount() < (side.GetCapNow and side:GetCapNow() or side:GetMaxUnits())
end

--- How many pieces Site can have: its wall is as long as its open ground (its plan), never more than Cap.
function F.Cap(site, cap)
	local plan = F.Plans[site]
	return plan and math.min(cap, #plan.Pieces) or cap
end

--- Whether a site with count of Cap pieces builds one now (Cost: F.COST unless given). A hot site (the enemy seen, men
--- lost: sv_fort_why.lua) keeps no RESERVE: under threat a side digs in before it saves for vehicles.
function F.Want(count, cap, points, now, nextAt, cost, hot)
	return count < cap and points >= (cost or F.COST) + (hot and 0 or F.RESERVE) and now >= nextAt
end

F.MINE_MODEL = "models/props_combine/combine_mine01.mdl"
TW.WarmProps = TW.WarmProps or {}
TW.WarmProps.fort_mine = F.MINE_MODEL -- loaded at map start: the first mine laid must not read it from disk mid-war
F.MINES, F.MINE_MAX, F.MINE_OUT, F.MINE_R, F.MINE_DZ, F.MINE_FILLER, F.MINE_COST = 3, 40, 450, 110, 150, 8, 6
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
F.COVER_AVOID_W, F.COVER_AVOID_MAX = 60, 32 -- a wall: a route goes through one only when there is no other way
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
	if TW.Works then TW.Works.Add("mine", ent, site, owner) end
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

-- A TW explosion (TW.Blast) wrecks the barriers within BREAK_R: each stops covering at once, tips WRECK_TIP degrees
-- away from the blast and sinks into the ground in dust over WRECK_LIFE s, then goes; it stays frozen throughout, so no
-- loose piece ever lies about. The site builds a new piece in its slot.
F.BREAK_R, F.WRECK_LIFE, F.WRECK_TIP = 160, 3, 14

-- Tips a wrecked piece away from the blast at From and lowers it out of sight over WRECK_LIFE s, frozen, then removes it.
local function Sink(ent, from)
	local start, id = CurTime(), "TW_FortSink" .. ent:EntIndex()
	local pos, ang = ent:GetPos(), ent:GetAngles()
	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
	local depth = (maxs.z - mins.z) + 8
	local tip = ang.y - math.deg(math.atan2(pos.y - from.y, pos.x - from.x)) -- the blast's bearing in the piece's own frame
	local radians = math.rad(tip)
	local pitchTo, rollTo = ang.p - math.cos(radians) * F.WRECK_TIP, ang.r - math.sin(radians) * F.WRECK_TIP
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	local effect = EffectData()
	effect:SetOrigin(pos)
	effect:SetScale(1)
	util.Effect("ThumperDust", effect, true, true)
	timer.Create(id, 0.1, F.WRECK_LIFE * 10 + 1, function()
		if not IsValid(ent) then timer.Remove(id) return end
		local frac = math.min((CurTime() - start) / F.WRECK_LIFE, 1)
		local tipped = math.min(frac * 4, 1)
		ent:SetAngles(Angle(ang.p + (pitchTo - ang.p) * tipped, ang.y, ang.r + (rollTo - ang.r) * tipped))
		ent:SetPos(Vector(pos.x, pos.y, pos.z - depth * frac * frac))
		if frac >= 1 then
			timer.Remove(id)
			ent:Remove()
		end
	end)
end

--- Takes a piece down: it stops covering at once and sinks away from From (a blast, or its own place). Once only.
function F.Retire(ent, from)
	if ent.TW_Wrecked then return end
	ent.TW_Wrecked = true
	if TW.Works then TW.Works.Lose(ent, "retired") end -- off the war map at once (sv_works.lua)
	for _, screen in ipairs(TW.Strike and TW.Strike.Screens or {}) do if screen.Ent == ent then screen.Until = 0 end end
	Sink(ent, from)
end

--- Pieces of walls left too short (fewer than WALL_MIN standing, the newest older than STRAY_AFTER s at Now) in
--- Pieces ({ site = { ent, ... } }).
function F.Strays(pieces, now)
	local out = {}
	for _, list in pairs(pieces) do
		local standing, newest = {}, -math.huge
		for _, ent in ipairs(list) do
			if IsValid(ent) and not ent.TW_Wrecked and not ent.TW_Haul then
				standing[#standing + 1] = ent
				newest = math.max(newest, ent.TW_Built or 0)
			end
		end
		if #standing > 0 and #standing < F.WALL_MIN and now - newest > F.STRAY_AFTER then
			for _, ent in ipairs(standing) do if not ent.TW_FortPiece then out[#out + 1] = ent end end -- one a man brought only a man takes down
		end
	end
	return out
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
F.EnemyYaw = EnemyYaw

-- Each site's number for the client (NW2 TW_FortSite: cl_fort.lua groups a fort's pieces by it) and its reason line.
F.SiteIds, F.SiteN = F.SiteIds or setmetatable({}, { __mode = "k" }), F.SiteN or 0
local function SiteId(site)
	local id = F.SiteIds[site]
	if not id then F.SiteN = F.SiteN % 65535 + 1 id = F.SiteN F.SiteIds[site] = id end
	return id
end

-- The reason a site stands (sv_fort_why.lua) on it and on every piece of it; told to its side when the fort is begun.
local function Mark(site, list, why)
	if not why or site.Why == why then return end
	site.Why = why
	for _, ent in ipairs(list) do if IsValid(ent) then ent:SetNW2String("TW_FortWhy", why) end end
end

-- Manning (sv_infantry.lua Inf.Guerrilla "hold"): each walled site's post, HOLD_BACK inside its gate, its side, whether
-- its wall stands (WALL_MIN pieces) and whether it is hot (the enemy seen or men lost there: sv_fort_why.lua).
F.HOLD_BACK = 150
F.HoldOf = F.HoldOf or setmetatable({}, { __mode = "k" })
local function Hold(site, owner, pos, radius, list, hot)
	local plan = F.Plans[site]
	if not (plan and plan.Yaw) then return end
	local rec = F.HoldOf[site]
	if not rec then
		local radians, back = math.rad(plan.Yaw), radius - F.HOLD_BACK
		local x, y = pos.x + math.cos(radians) * back, pos.y + math.sin(radians) * back
		rec = { Site = site, Pos = Vector(x, y, TW.Units.GroundAt(x, y, pos.z + 30) or pos.z) }
		F.HoldOf[site] = rec
	end
	local standing = 0
	for _, ent in ipairs(list) do if not ent.TW_Wrecked and not ent.TW_Haul then standing = standing + 1 end end
	rec.Owner, rec.Hot, rec.Done = owner, hot or false, standing >= F.WALL_MIN
end

-- Dig jobs: a site that wants a piece and has nobody at its next slot (or no crew near at all) asks for hands; the
-- nearest squad of its side within DIG_REACH walks there (sv_infantry.lua Inf.HoldFort "dig") and the piece rises as
-- it arrives. A job with a builder at its slot is Manned (renewed, offered to no other squad, kept by its digger); one
-- not renewed within DIG_LIFE s lapses.
F.DIG_LIFE, F.DIG_REACH = 20, 2000
F.Digs = F.Digs or setmetatable({}, { __mode = "k" })
local function Dig(site, owner, pos, now)
	local job = F.Digs[site]
	if not job then job = { Site = site, Done = true } F.Digs[site] = job end
	job.Owner, job.Pos, job.Until, job.Manned = owner, pos, now + F.DIG_LIFE, nil
end

--- The open dig jobs ({ Site, Owner, Pos, Done }) at Now: lapsed ones are dropped, manned ones kept but not listed.
function F.DigList(now)
	local out = {}
	for site, job in pairs(F.Digs) do
		if job.Until < now or not IsValid(job.Owner) then F.Digs[site] = nil elseif not job.Manned then out[#out + 1] = job end
	end
	return out
end

--- Every walled frontier cell's and forward post's post ({ Site, Pos, Owner, Done, Hot }), for the hold order (TW.FortWhy.PickHold).
function F.Holds()
	local out = {}
	for site, rec in pairs(F.HoldOf) do
		if not (F.Pieces[site] and IsValid(rec.Owner)) then F.HoldOf[site] = nil
		elseif not site.TW_IsBase then out[#out + 1] = rec end -- an HQ's own wall is its garrison's
	end
	return out
end

--- How many finished forts of sides hostile to Base stand in cell I (raids go round them: Sectors.PickRaid).
function F.Guarded(i, base)
	local count = 0
	for site, rec in pairs(F.HoldOf) do
		if site.Cell == i and rec.Done and IsValid(rec.Owner) and TW.BasesHostile(rec.Owner, base) then count = count + 1 end
	end
	return count
end

--- Marks Ent as a piece of Site's fort from the moment it is bought, in transit or fixed: TW_FortPiece (the site) and the
--- NW2 bool of the same name. TW_Fort and its NW2 flag stay for fixed cover only (Occupied, the war map, soldiers' routing,
--- ruins and the cover of Hold read them): a loose piece is no wall yet.
function F.MarkPiece(ent, site)
	ent.TW_FortPiece = site
	ent:SetNW2Bool("TW_FortPiece", true)
end

-- The piece is fixed (sv_haul.lua): it is the site's cover now, a work on the war map and two sight blockers.
local function Fixed(site, owner, x, y, ground, pyaw, length)
	return function(ent)
		if not IsValid(ent) then return end
		ent.TW_Fort, ent.TW_Built = site, CurTime()
		if TW.Works then TW.Works.Add("cover", ent, site, owner) end -- the works flag it for the war map (sv_works.lua)
		local radians = math.rad(pyaw) -- along the wall
		local tx, ty = math.cos(radians) * length * 0.3, math.sin(radians) * length * 0.3
		TW.Strike.Block(x + tx, y + ty, ground + 20, F.BLOCK_R, ent)
		TW.Strike.Block(x - tx, y - ty, ground + 20, F.BLOCK_R, ent)
	end
end

local function Build(site, owner, pos, radius, cap, now, mineCap, yaw, why, hot)
	local list = Alive(site)
	Mark(site, list, why)
	Hold(site, owner, pos, radius, list, hot)
	cap = F.Cap(site, cap) -- the wall is as long as its open ground, not longer
	local cover, laid = F.Want(#list, cap, (TW.Quota and TW.Quota.ForCover and TW.Quota.ForCover(owner) or owner:GetPoints()), now, F.Next[site] or 0, nil, hot or not F.Saving(owner)), mineCap and #list >= cap and MinesAt(site, owner)
	local mine = laid and #F.Mines < F.MINE_MAX and F.Want(laid, mineCap, (TW.Quota and TW.Quota.Free and TW.Quota.Free(owner) or owner:GetPoints()), now, F.Next[site] or 0, F.MINE_COST)
	if not (cover or mine) then return end
	local haul = TW.Haul and TW.Haul.On() and TW.Haul -- tw_haul 0: pieces rise out of the ground as before
	local crew = TW.Infantry and F.Crew(TW.Infantry.Squads or {}, owner, pos, radius + 300, TW.BasesHostile, haul and haul.Able)
	if not crew then Dig(site, owner, Vector(pos.x, pos.y, pos.z), now) return end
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
	local model = F.WallModel(kindDef, F.Installed) -- one model per wall: its pieces meet end to end
	local length, turn, depth, foot = F.ModelSpan(model)
	local units = TW.Units
	local function DryGround(gx, gy, gz)
		local ground = units.GroundAt(gx, gy, gz)
		return ground and not units.Wet(gx, gy, ground, true) and ground or nil
	end
	local plan = F.Plans[site]
	if not plan or (plan.Model ~= model and #list == 0) then
		plan = { Model = model, Yaw = yaw, Pieces = F.PlanWall(pos.x, pos.y, pos.z, radius, yaw, length, DryGround,
			function(a, b) return util.TraceLine({ start = a, endpos = b, mask = MASK_SOLID_BRUSHONLY }).Hit end) }
		F.Plans[site] = plan
	end
	local taken = {}
	for _, ent in ipairs(list) do if ent.TW_Slot then taken[ent.TW_Slot] = true end end
	-- The free slots in build order; one something stands on (a prop, a soldier, a vehicle) is passed over this time,
	-- so a single blocked place never stops the whole wall. Of those, the first a crew member stands beside goes up.
	local free, spots = {}, {}
	for k = 1, math.min(cap, #plan.Pieces) do
		local p = plan.Pieces[k]
		local ground = TW.Units.GroundAt(p.X, p.Y, p.Z + 30) or p.Z -- the ground the piece would be built on
		-- a slot whose ground is not on the floor the plan saw (the trace fell through to a level below) is not free
		if not taken[k] and math.abs(ground - p.Z) <= F.BUILD_FLOOR and not F.Occupied(p.X, p.Y, ground, p.Yaw, length, depth) then
			free[#free + 1] = { K = k, X = p.X, Y = p.Y, Z = p.Z }
		end
	end
	local hands = {}
	for _, npc in ipairs(crew.Members) do
		if IsValid(npc) and not (haul and (not haul.Able(npc) or haul.ByMan[npc])) then hands[#hands + 1], spots[#spots + 1] = npc, npc:GetPos() end
	end
	-- Only a slot on a floor a crew member stands on is built. Without the haul he must stand by it (BUILD_REACH); with
	-- it the carrier walks there, so any distance will do (a level under the street has no man on it).
	local slot, who = F.Builder(free, spots, haul and math.huge or F.BUILD_REACH)
	if not slot then
		if free[1] then Dig(site, owner, Vector(free[1].X, free[1].Y, free[1].Z), now) end
		return
	end
	local hand, spawn
	if haul then -- the piece is bought where a man stands at the depot, then carried to that slot
		local dx, dy, dz = F.Depot(owner, plan.Pieces[slot].X, plan.Pieces[slot].Y)
		spawn = Vector(dx, dy, dz + foot + 2) -- its lowest point just over the depot's ground, as a nest part's (Em.Bring)
		hand = F.DepotHand(haul, owner, hands, Vector(dx, dy, dz + 2))
		if not hand then return end -- nobody there yet (one is on his way), or the side has its cap of pieces on the way
	else
		hand = hands[who]
	end
	local job = F.Digs[site]
	if job then job.Manned, job.Until = true, now + F.DIG_LIFE end
	local piece = plan.Pieces[slot]
	local x, y, pyaw = piece.X, piece.Y, piece.Yaw
	local ground = TW.Units.GroundAt(x, y, piece.Z + 30) or piece.Z
	-- Set into the ground on its four corners (TW.Structure.Seat): tilted with the slope where the ground under it is one
	-- plane (F.Footing), else level, lowered so no corner floats and BURY deeper, so a foot plate is dug in, never shown.
	local myaw = pyaw + turn
	local hx, hy = (turn == 0 and length or depth) / 2, (turn == 0 and depth or length) / 2
	local cosM, sinM = math.cos(math.rad(myaw)), math.sin(math.rad(myaw))
	local zs = {}
	for k, c in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
		local cx, cy = c[1] * hx, c[2] * hy
		local cornerZ = DryGround(x + cx * cosM - cy * sinM, y + cx * sinM + cy * cosM, ground + 30)
		-- a corner over a hole (its trace found a level below, or nothing) counts as level, so the piece is not sunk to it
		zs[k] = (cornerZ and math.abs(cornerZ - ground) <= F.BUILD_FLOOR and cornerZ or ground) - ground
	end
	local lean = F.Footing(x, y, pyaw, length, depth, ground, DryGround) and F.FOOT_LEAN or 0
	local dz, pitch, roll = TW.Structure.Seat(zs[1], zs[2], zs[3], zs[4], hx, hy, lean)
	local angles = Angle(pitch, myaw, roll)
	ground = ground + dz - F.BURY
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return end
	ent:SetModel(plan.Model)
	ent:SetNW2String("TW_FortWhy", site.Why or "")
	ent:SetNW2Int("TW_FortSite", SiteId(site))
	ent:SetNW2Entity("TW_FortBy", owner) -- the side named on the label (cl_fort.lua)
	ent.TW_Slot, ent.TW_Built, ent.TW_FortOwner = slot, now, owner -- the builder: its cover goes with it (F.BaseRemoved)
	local fixed = Fixed(site, owner, x, y, ground, pyaw, length)
	if haul then
		ent:SetPos(spawn) -- bought at the depot where the hand stands, loose until he carries it out
		ent:SetAngles(Angle(0, myaw, 0))
		ent:Spawn()
		F.MarkPiece(ent, site)
		if not haul.Start(ent, owner, site, hand, Vector(x, y, ground), angles, fixed) then
			ent:Remove()
			return
		end
	else
		ent:SetPos(Vector(x, y, ground - F.SINK))
		ent:SetAngles(angles)
		ent:Spawn()
		Rise(ent, x, y, ground)
		local ph = ent:GetPhysicsObject()
		if IsValid(ph) then ph:EnableMotion(false) end
		fixed(ent)
	end
	if #list == 0 and site.Cell and TW.Tell then -- a new fort on the frontier: the side hears where and why
		local region = TW.Regions and TW.Regions.OfCell and TW.Regions.OfCell(site.Cell)
		TW.Tell("fort_begun", { Side = owner, Place = region and region.GetName and region:GetName() or nil, Why = site.Why, Pos = Vector(x, y, ground) })
	end
	owner:SetPoints(owner:GetPoints() - F.COST)
	list[#list + 1] = ent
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
	local w = TW.FortWhy -- why each cell is worth digging (sv_fort_why.lua): the pick, the facing and the label
	local function Dug(i) local list = F.CellSites[i] and F.Pieces[F.CellSites[i]] return list ~= nil and #list > 0 end
	if sectors and sectors.N > 0 then
		for _, base in ipairs(TW.ActiveBases()) do
			local profile = TW.Doctrine and TW.Doctrine.Of(base) -- how much this side digs in (sh_doctrine.lua)
			local cells, perCell = profile and profile.FortCells or F.CELLS_MAX, profile and profile.FortPerCell or F.PER_CELL
			local ctx, seenAt = w and w.Context(base, now, Dug), {}
			local judge = ctx and function(i, score)
				local facts, sx, sy = w.Facts(sectors, i, score, ctx)
				if sx then seenAt[i] = { sx, sy } end
				return w.Judge(facts)
			end
			local picked, why = {}, {}
			if cells > 0 then picked, why = sectors.FortCells(base, cells, judge) end
			for _, i in ipairs(picked) do
				local spot, yaw, seen = sectors.Spot[i], sectors.OutwardYaw(i, base), seenAt[i]
				if seen then yaw = w.Facing(yaw, spot.x, spot.y, seen[1], seen[2]) end
				local first = why[i] and why[i][1]
				Build(F.CellSite(i), base, spot, F.CELL_R, perCell, now, F.MINES, yaw, why[i] and w.Line(why[i]),
					first and (first.Key == "seen" or first.Key == "loss"))
			end
		end
	end
	for _, base in ipairs(TW.ActiveBases()) do Build(base, base, base:GetPos(), F.BASE_R, F.PER_BASE, now, nil, nil, w and w.Text("hq")) end
	local expand = TW.Expand -- forward posts are fortified like bases (sv_expand.lua)
	for _, post in ipairs(expand and expand.Posts or {}) do
		if IsValid(post.Owner) then Build(post, post.Owner, post.Pos, expand.POST_R, expand.PER_POST, now, nil, nil, w and w.Text("post")) end
	end
	-- a building of the map a squad holds gets a short wall of its own (sv_garrison.lua)
	local garrison = TW.Garrison
	for _, s in ipairs(garrison and garrison.Sites and garrison.Sites() or {}) do Build(s.Site, s.Owner, s.Pos, s.Radius, garrison.FORT_CAP, now, nil, nil, "Holds the building") end
	F.Recruit()
	for _, ent in ipairs(F.Strays(F.Pieces, now)) do F.Retire(ent, ent:GetPos() + Vector(1, 0, 0)) end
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

--- A base that is removed takes everything it dug with it: its cover on every cell (pieces are tagged with their
--- builder), its mines and its forward posts (with their caches and nests). Its own cover goes by F.SiteRemoved.
function F.BaseRemoved(base)
	for site, list in pairs(F.Pieces) do
		for i = #list, 1, -1 do
			local ent = list[i]
			if IsValid(ent) and ent.TW_FortOwner == base then
				table.remove(list, i)
				if TW.Haul then TW.Haul.Retire(ent, "base gone") end
				ent:Remove()
			end
		end
		if #list == 0 then F.Pieces[site], F.Next[site] = nil, nil end
	end
	for i = #F.Mines, 1, -1 do
		if F.Mines[i].Base == base then
			if IsValid(F.Mines[i].Ent) then F.Mines[i].Ent:Remove() end
			table.remove(F.Mines, i)
		end
	end
	local expand = TW.Expand
	local posts = expand and expand.Posts or {}
	for i = #posts, 1, -1 do
		if posts[i].Owner == base then expand.Fall(i, nil) end
	end
end

--- A removed base, or cells laid again, take their cover with them, not left standing into the next war.
function F.SiteRemoved(site)
	local list = F.Pieces[site]
	if not list then return end
	F.Pieces[site], F.Next[site] = nil, nil
	for _, ent in ipairs(list) do
		if IsValid(ent) then
			if TW.Haul then TW.Haul.Retire(ent, "site gone") end
			ent:Remove()
		end
	end
end

-- Cover is a work a blast takes down (sv_works.lua): it tips and sinks away from the blast. Pieces standing when this file
-- loads again (a live reload) join the works; a mine is a work no blast wrecks (it is set off instead).
if TW.Works then
	TW.Works.Kind("cover", { Radius = F.BREAK_R, Wreck = function(work, from) F.Retire(work.Ent, from) end })
	for site, list in pairs(F.Pieces) do
		for _, ent in ipairs(list) do if IsValid(ent) and not ent.TW_Wrecked then TW.Works.Add("cover", ent, site, nil) end end
	end
	for _, mine in ipairs(F.Mines) do TW.Works.Add("mine", mine.Ent, mine.Site, mine.Base) end
end

if hook and hook.Add then
	hook.Add("EntityRemoved", "TW_Fort", function(ent)
		if F.Pieces[ent] then F.SiteRemoved(ent) end
		if ent.TW_IsBase then F.BaseRemoved(ent) end
	end)
	hook.Add("TW_SectorsBuilt", "TW_Fort", function() F.SyncCells() end)
	hook.Add("EntityTakeDamage", "TW_Mines", function(ent)
		if not ent.TW_Mine then return end
		for i, m in ipairs(F.Mines) do if m.Ent == ent then timer.Simple(0, function() if F.Mines[i] and F.Mines[i].Ent == ent then Blow(i) end end) return end end
	end)
end
