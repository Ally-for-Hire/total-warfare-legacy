-- Fortifications: a side's held zones and its bases grow concrete cover. Every EVERY s each site whose owner can spare
-- COST (keeping RESERVE for vehicles) gets one piece, up to PER_ZONE (PER_BASE), on an arc of the site's radius facing
-- the nearest hostile base, filling outward from the middle with GAP between pieces so vehicles drive through. Pieces
-- belong to the site, not the side: a captured zone's cover serves its new owner. Each piece is two low sight blockers
-- (PB.Strike.Block, BLOCK_R at hull height), so hull-down search, infantry cover and vehicle sight use it while the
-- prop stands (ACF damages props like any other).
-- Engineers: cover is built by infantry: a squad of the owner's side (or an ally's) inside a site is its work crew
-- (F.Crew), and without one the site builds nothing. Each piece rises out of the ground over RISE s in dust where the
-- crew digs it in.
-- Minefields: once a zone's cover is complete its crew buries AT mines (MINES per zone, MINE_COST each) a ring MINE_OUT
-- beyond the cover, facing the enemy. A mine is a frozen debris-group prop (vehicles roll over it) that belongs to the
-- side that laid it: a hostile PB vehicle, or a player of a hostile side in a vehicle, within MINE_R of it (and level
-- with it) sets it off as a PB.Blast of MINE_FILLER kg. A capture does not change sides: the old owner's mines stay live.
-- Counterplay: a hostile squad within SAP_R of a mine defuses it (one per squad per fort pass), and any damage to a mine
-- (a shot, a blast) sets it off where it lies. Either way the field is known (F.Known).
-- Players lay mines too (pb_mine, PB menu): on the ground they aim at within PLACE_R, out of a vehicle, MINE_COST from
-- their side's supply (no reserve kept), up to PLAYER_MINES each; the mine is their side's, like an engineer's.

PB.Fort = PB.Fort or {}
local F = PB.Fort
F.MODEL = "models/props_c17/concrete_barrier001a.mdl"
F.COST, F.RESERVE, F.EVERY, F.PER_ZONE, F.PER_BASE = 15, 150, 8, 6, 8
F.GAP, F.LEN, F.BLOCK_R, F.BASE_R = 180, 100, 45, 700
F.Pieces = F.Pieces or setmetatable({}, { __mode = "k" }) -- site -> { ent, ... }
F.Next = F.Next or setmetatable({}, { __mode = "k" })
F.RISE, F.SINK = 2, 60

--- The first squad in Squads ({Pos, Base, Members}) friendly to Owner within R of Pos, or nil.
function F.Crew(squads, owner, pos, r, hostile)
	local r2 = r * r
	for _, s in ipairs(squads) do
		if s.Pos and not s.Bailed and s.Members and #s.Members > 0 and not hostile(owner, s.Base) and s.Pos:DistToSqr(pos) < r2 then return s end -- Bailed: prisoners, crews going home
	end
end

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

--- Whether a site with N of Cap pieces builds one now (Cost: F.COST unless given).
function F.Want(n, cap, points, now, nextAt, cost)
	return n < cap and points >= (cost or F.COST) + F.RESERVE and now >= nextAt
end

F.MINE_MODEL = "models/props_combine/combine_mine01.mdl"
F.MINES, F.MINE_MAX, F.MINE_OUT, F.MINE_R, F.MINE_DZ, F.MINE_FILLER, F.MINE_COST = 4, 40, 450, 110, 150, 8, 10
F.Mines = F.Mines or {} -- { Ent, Base, Site, X, Y, Z }
-- A blown mine gives its field away: for KNOWN_LIFE s routes of sides hostile to the layer avoid KNOWN_R around it.
F.KNOWN_LIFE, F.KNOWN_R, F.KNOWN_W, F.KNOWN_MAX = 600, 650, 15, 12
F.Known = F.Known or {} -- { X, Y, Base, Until }

--- Appends flat A* avoidances (sv_nav.lua NodePenalty) for the live known fields hostile to Base.
function F.MineAvoid(known, base, avoid, now, hostile)
	for _, k in ipairs(known) do
		if k.Until > now and hostile(k.Base, base) then avoid[#avoid + 1] = { Vector(k.X, k.Y, 0), F.KNOWN_R * F.KNOWN_R, F.KNOWN_W, true } end
	end
end

--- Index of the first of Mines that a vehicle of Base at X, Y, Z sets off, or nil.
function F.Tripped(mines, x, y, z, base, r, hostile)
	local r2 = r * r
	for i, m in ipairs(mines) do
		local dx, dy = m.X - x, m.Y - y
		if dx * dx + dy * dy < r2 and math.abs(m.Z - z) < F.MINE_DZ and hostile(m.Base, base) then return i end
	end
end

local function MinesAt(site, owner)
	local n = 0
	for _, m in ipairs(F.Mines) do if m.Site == site and m.Base == owner then n = n + 1 end end
	return n
end

local function Lay(site, owner, x, y, g)
	local e = ents.Create("prop_physics")
	if not IsValid(e) then return end
	e:SetModel(F.MINE_MODEL)
	e:SetPos(Vector(x, y, g - 4))
	e:Spawn()
	e:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	e:SetNW2Bool("PB_Mine", true)
	e.PB_Mine = true
	e:SetNW2Entity("PB_MineBase", owner) -- the war map tints it (cl_warmap.lua)
	owner:SetPoints(owner:GetPoints() - F.MINE_COST)
	local ply = site.IsPlayer and site:IsPlayer() and site or nil -- pb_mine: its kills are the player's (PB.DamageCredit)
	F.Mines[#F.Mines + 1] = { Ent = e, Base = owner, Site = site, Ply = ply, X = x, Y = y, Z = g }
	local ed = EffectData()
	ed:SetOrigin(Vector(x, y, g))
	util.Effect("ThumperDust", ed, true, true)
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
		local ed = EffectData()
		ed:SetOrigin(pos)
		util.Effect("ThumperDust", ed, true, true)
	else
		PB.Boom(pos, F.MINE_FILLER, IsValid(m.Ply) and m.Ply or nil)
	end
	local now, known = CurTime(), F.Known
	for i2 = #known, 1, -1 do if known[i2].Until <= now then table.remove(known, i2) end end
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
	local side = IsValid(ply) and PB.PlayerBase(ply)
	if not IsValid(side) then return false, "Join a side first (PB menu)." end
	if not ply:Alive() then return false, "You cannot dig a mine while you are down." end
	if ply:InVehicle() then return false, "Get out of the vehicle to dig a mine in." end
	if #F.Mines >= F.MINE_MAX then return false, "The map holds as many mines as it can." end
	local tr = ply:GetEyeTrace()
	local ok, why = F.CanPlace(tr.HitPos:Distance(ply:GetPos()), tr.HitWorld and tr.HitNormal.z > 0.7, side:GetPoints(), MinesAt(ply, side))
	if not ok then return false, why end
	if PB.Units.Wet(tr.HitPos.x, tr.HitPos.y, tr.HitPos.z, true) then return false, "Not in water." end
	Lay(ply, side, tr.HitPos.x, tr.HitPos.y, tr.HitPos.z)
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
	for _, u in ipairs(PB.Units.List or {}) do
		local p = u.Alive and u.Pos
		local i = p and F.Tripped(mines, p.x, p.y, p.z, u.Base, F.MINE_R, PB.BasesHostile)
		if i then Blow(i) if #mines == 0 then return end end
	end
	for _, ply in ipairs(player.GetAll()) do
		local side = ply:InVehicle() and PB.PlayerBase(ply)
		if IsValid(side) then
			local p = ply:GetVehicle():GetPos()
			local i = F.Tripped(mines, p.x, p.y, p.z, side, F.MINE_R, PB.BasesHostile)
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

local function Build(site, owner, pos, r, cap, now, mineCap)
	local list = Alive(site)
	local cover, laid = F.Want(#list, cap, owner:GetPoints(), now, F.Next[site] or 0), mineCap and #list >= cap and MinesAt(site, owner)
	local mine = laid and #F.Mines < F.MINE_MAX and F.Want(laid, mineCap, owner:GetPoints(), now, F.Next[site] or 0, F.MINE_COST)
	if not (cover or mine) then return end
	local crew = PB.Infantry and F.Crew(PB.Infantry.Squads or {}, owner, pos, r + 300, PB.BasesHostile)
	if not crew then return end
	F.Next[site] = now + F.EVERY
	local yaw = EnemyYaw(owner, pos)
	if not yaw then return end
	local x, y, pyaw = F.Slot(mine and laid + 1 or #list + 1, pos.x, pos.y, mine and r + F.MINE_OUT or r, yaw)
	local g = PB.Units.GroundAt(x, y, pos.z)
	if not g or PB.Units.Wet(x, y, g, true) then return end
	if mine then Lay(site, owner, x, y, g) return end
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
		if IsValid(o) and not z:GetContested() then Build(z, o, z:GetPos(), z:GetRadius() * 0.6, F.PER_ZONE, now, F.MINES) end
	end
	for _, b in ipairs(PB.ActiveBases()) do Build(b, b, b:GetPos(), F.BASE_R, F.PER_BASE, now) end
	local busy, squads = {}, PB.Infantry and PB.Infantry.Squads or {}
	for i = #F.Mines, 1, -1 do
		local s = F.Sapper(squads, F.Mines[i], PB.BasesHostile)
		if s and not busy[s] then busy[s] = true Blow(i, true) end
	end
end

if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("fort", 5, function() F.Think(CurTime()) end)
	PB.Sched.Every("mines", 0.25, F.MineTick)
end
if concommand and concommand.Add then
	concommand.Add("pb_mine", function(ply)
		local ok, why = F.PlayerMine(ply)
		if PB.NotifyPlayer then PB.NotifyPlayer(ply, ok and "Mine buried. Hostile vehicles that drive over it set it off." or why, ok and Color(130, 230, 140) or Color(255, 110, 90)) end
	end, nil, "Bury an anti-tank mine in the ground you aim at (costs your side supply).")
end
--- A removed base or zone (war end, zones regenerated) takes its cover with it, not left standing into the next war.
function F.SiteRemoved(site)
	local list = F.Pieces[site]
	if not list then return end
	F.Pieces[site], F.Next[site] = nil, nil
	for _, e in ipairs(list) do if IsValid(e) then e:Remove() end end
end

if hook and hook.Add then
	hook.Add("EntityRemoved", "PB_Fort", function(e) if F.Pieces[e] then F.SiteRemoved(e) end end)
	hook.Add("EntityTakeDamage", "PB_Mines", function(e)
		if not e.PB_Mine then return end
		for i, m in ipairs(F.Mines) do if m.Ent == e then timer.Simple(0, function() if F.Mines[i] and F.Mines[i].Ent == e then Blow(i) end end) return end end
	end)
end
