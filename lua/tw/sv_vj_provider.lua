-- The VJ Base provider: NPCs of VJ Base (the classes VJ.AddNPC lists). A unit is spawned like any spawn-menu NPC and
-- put on a side through VJ's own relationship classes: VJ NPCs sharing a VJ_NPC_Class are allies and every other entity is
-- an enemy, so a base's units share one class (allied bases share one between them) and the sides fight each other. VJ's own
-- AI finds the enemies and fights; TW only sends a unit that has none to the objective.
TW = TW or {}

local function Installed() return istable(VJ) and isfunction(VJ.AddNPC) end

local function Rows() return Installed() and list.Get("VJBASE_SPAWNABLE_NPC") or {} end

--- The relationship class of a base's side: one per alliance number, else one per base.
local function ClassOf(base)
	local alliance = base.GetAlliance and base:GetAlliance() or 0
	return alliance ~= 0 and ("CLASS_TW_ALLIANCE_" .. alliance) or ("CLASS_TW_BASE_" .. base:EntIndex())
end

TW.Providers.Register("vj", {
	Available = Installed,
	Has = function(entry) return Rows()[entry] ~= nil end,
	Catalog = function()
		local out = {}
		for class, row in pairs(Rows()) do
			if type(row.Class) == "string" then out[#out + 1] = { Id = class, Label = row.Name or class, Category = row.Category, Roles = { "line" } } end
		end
		table.sort(out, function(a, b) return a.Id < b.Id end)
		return out
	end,
	--- VJ registers its NPCs in the spawn menu's list too (VJ.AddNPC), so the spawn-menu provider makes them.
	Spawn = function(entry, pos)
		local spawnmenu = TW.Providers.Get("spawnmenu")
		local ent = Rows()[entry] and spawnmenu and spawnmenu.Spawn(entry, pos)
		if IsValid(ent) then ent.TW_Provider = "vj" end
		return ent
	end,
	--- A stationary NPC (a turret) cannot be sent anywhere.
	Caps = function(ent)
		return { Moves = ent.MovementType ~= VJ_MOVETYPE_STATIONARY and isfunction(ent.SCHEDULE_GOTO_POSITION), Hostile = true }
	end,
	--- Replaces the NPC's relationship classes (VJ re-reads them when the table changes) with its base's side's one.
	Side = function(ent, base)
		if IsValid(ent) and IsValid(base) then ent.VJ_NPC_Class = { ClassOf(base) } end
	end,
	--- VJ's way to go to a point: set the last position, then its goto schedule (runs and may shoot on the way). An NPC that
	--- already has an enemy is left to fight it with VJ's own AI, and a stationary one is not sent.
	MoveTo = function(ent, pos)
		if not (IsValid(ent) and isfunction(ent.SCHEDULE_GOTO_POSITION)) or ent.MovementType == VJ_MOVETYPE_STATIONARY or IsValid(ent:GetEnemy()) then return false end
		ent:SetLastPosition(pos)
		ent:SCHEDULE_GOTO_POSITION("TASK_RUN_PATH", function(schedule) schedule.CanShootWhenMoving = true end)
		return true
	end,
})
