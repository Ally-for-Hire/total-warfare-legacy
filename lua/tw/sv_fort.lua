-- Fortifications: a side's held frontier (sv_sectors.lua) and its bases grow concrete cover. Each side fortifies up to
-- CELLS_MAX of its frontier cells, the most valuable and exposed first (Sectors.FortCells: no enemy standing in them).
-- Every EVERY s each site whose owner can spare COST (keeping RESERVE for vehicles) gets one piece, up to PER_CELL
-- (PER_BASE), on an arc of CELL_R (BASE_R) around its ground facing out (a cell: toward the ground around it the side
-- does not hold; a base: the nearest hostile base), filling outward from the middle with GAP between pieces so vehicles
-- drive through. Pieces belong to the site, not the side: a captured cell's cover serves its new owner; cells laid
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
	local x, y, pyaw = F.Slot(mine and laid + 1 or #list + 1, pos.x, pos.y, mine and radius + F.MINE_OUT or radius, yaw)
	local ground = TW.Units.GroundAt(x, y, pos.z)
	if not ground or TW.Units.Wet(x, y, ground, true) then return end
	if mine then Lay(site, owner, x, y, ground) return end
	if F.Occupied(x, y, ground) then return end -- a barrier rising into a vehicle threw it; try again next pass
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return end
	ent:SetModel(F.CoverModel(kindDef, #list + 1, util.IsValidModel))
	ent:SetPos(Vector(x, y, ground - F.SINK))
	ent:SetAngles(Angle(0, pyaw, 0))
	ent:Spawn()
	Rise(ent, x, y, ground)
	ent:SetNW2Bool("TW_Fort", true) -- the war map draws it (cl_warmap.lua)
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	ent.TW_Fort = site
	owner:SetPoints(owner:GetPoints() - F.COST)
	list[#list + 1] = ent
	local radians = math.rad(pyaw + 90) -- along the wall
	local tx, ty = math.cos(radians) * F.LEN * 0.3, math.sin(radians) * F.LEN * 0.3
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
--- is left standing on the map (owner: "when a war is over fortifications are left everywhere its a mess"). Bases'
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
