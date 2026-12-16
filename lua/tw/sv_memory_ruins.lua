-- Ruins (dev/docs/REDESIGN.md section 3, phase 3): a work a blast wrecks (sv_works.lua: TW_WorkLost with "wrecked")
-- leaves a pile of stock rubble where it stood. A ruin is a mark: frozen, debris collision (it blocks no vehicle and no
-- soldier), no damage, no physgun or tool, at most M.RUINS_MAX per map (the oldest goes first), saved with the map as
-- the optional Ruins list (sh_memory.lua M.Clean) and laid again after a load or a cleanup. One pile per RUIN_GAP: a wall
-- blown apart leaves one heap, not one per piece. Records and models: sh_memory.lua.
local M = TW.Memory
M.RUIN_GAP = 120
M.RUIN_UP, M.RUIN_DOWN = 60, 400
M.Ruins = M.Ruins or {} -- { Ent, Rec }, oldest first; Ent is nil between a load and the restore that lays it
M.RUIN_CLEAR = 140 -- no pile within this of a standing fort piece's centre (sv_fort.lua): rubble never lies inside a wall

-- Whether a fort piece other than Except stands within RUIN_CLEAR of Pos.
local function InWall(pos, except)
	for _, ent in ipairs(ents.FindInSphere(pos, M.RUIN_CLEAR)) do
		if ent ~= except and IsValid(ent) and ent.TW_Fort then return true end
	end
	return false
end

local function SpawnRuin(rec)
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return nil end
	ent:SetModel(rec.M)
	ent:SetPos(Vector(rec.X, rec.Y, rec.Z))
	ent:SetAngles(Angle(0, rec.W, 0))
	ent:Spawn()
	local phys = ent:GetPhysicsObject()
	if not IsValid(phys) then ent:Remove() return nil end
	phys:EnableMotion(false)
	ent:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	ent.TW_Ruin, ent.PhysgunDisabled, ent.DoNotDuplicate = true, true, true
	ent.CanTool = function() return false end
	return ent
end

-- Removes a ruin this file took away, so the removal is not counted as a player's.
local function Retire(ent)
	if not IsValid(ent) then return end
	ent.TW_RuinQuiet = true
	ent:Remove()
end

--- Drops ruins whose entity has gone and removes the oldest beyond RUINS_MAX.
function M.TrimRuins()
	for i = #M.Ruins, 1, -1 do if not IsValid(M.Ruins[i].Ent) then table.remove(M.Ruins, i) end end
	while #M.Ruins > M.RUINS_MAX do Retire(table.remove(M.Ruins, 1).Ent) end
end

-- The world ground under Pos, else Pos.
local function Ground(pos)
	local tr = util.TraceLine({ start = pos + Vector(0, 0, M.RUIN_UP), endpos = pos - Vector(0, 0, M.RUIN_DOWN), mask = MASK_SOLID_BRUSHONLY })
	return tr.Hit and not tr.StartSolid and tr.HitPos or pos
end

--- Leaves rubble where Work (sv_works.lua) stood. Returns the ruin's entity, or nil: memory off, a kind that leaves
--- none (a mine), a fort piece still standing there, a ruin already within RUIN_GAP, or a record the save would not accept.
function M.Ruin(work)
	if not M.PROPS or not M.Enabled() or type(work) ~= "table" or not M.RuinKinds[work.Kind] or not IsValid(work.Ent) then return nil end
	local pos = Ground(work.Ent:GetPos())
	if InWall(pos, work.Ent) then return nil end
	for _, ruin in ipairs(M.Ruins) do
		if (ruin.Rec.X - pos.x) ^ 2 + (ruin.Rec.Y - pos.y) ^ 2 < M.RUIN_GAP * M.RUIN_GAP then return nil end
	end
	local yaw = work.Ent.GetAngles and work.Ent:GetAngles().y or 0
	local rec = M.Clean({ Ruins = { { M = M.RuinModel(pos.x, pos.y), X = pos.x, Y = pos.y, Z = pos.z, W = yaw, K = work.Kind } } }).Ruins[1]
	local ent = rec and SpawnRuin(rec)
	if not ent then return nil end
	M.Ruins[#M.Ruins + 1] = { Ent = ent, Rec = rec }
	M.TrimRuins()
	M.Dirty()
	return ent
end

--- The records to save: every ruin standing, or loaded and not yet laid.
function M.RuinRecords()
	local out = {}
	for _, ruin in ipairs(M.Ruins) do if ruin.Ent == nil or IsValid(ruin.Ent) then out[#out + 1] = ruin.Rec end end
	return out
end

--- Takes Records (a cleaned save's Ruins) as the ruins to lay next; those standing are removed.
function M.SetRuins(records)
	for _, ruin in ipairs(M.Ruins) do Retire(ruin.Ent) end
	M.Ruins = {}
	for _, rec in ipairs(records or {}) do M.Ruins[#M.Ruins + 1] = { Rec = rec } end
end

--- Lays every remembered ruin again (a load, or a cleanup wiped them); one still standing is replaced, and one where a
--- fort piece now stands is forgotten.
function M.RestoreRuins()
	local list = M.Ruins
	M.Ruins = {}
	for _, ruin in ipairs(list) do
		Retire(ruin.Ent)
		local ent = not InWall(Vector(ruin.Rec.X, ruin.Rec.Y, ruin.Rec.Z)) and SpawnRuin(ruin.Rec)
		if ent then M.Ruins[#M.Ruins + 1] = { Ent = ent, Rec = ruin.Rec } end
	end
	M.TrimRuins()
end

hook.Add("TW_WorkLost", "TW_Memory", M.Safe(function(work, why) if why == "wrecked" then M.Ruin(work) end end))
hook.Add("EntityTakeDamage", "TW_MemoryRuin", function(ent) if ent.TW_Ruin then return true end end)
-- A ruin removed by anything but this file (a player, an admin) is simply gone, unless the whole map is being wiped.
hook.Add("EntityRemoved", "TW_MemoryRuin", M.Safe(function(ent)
	if not ent.TW_Ruin or ent.TW_RuinQuiet or M.Suspended then return end
	for i = #M.Ruins, 1, -1 do if M.Ruins[i].Ent == ent then table.remove(M.Ruins, i) end end
	M.Dirty()
end))
