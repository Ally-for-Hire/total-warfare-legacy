include("shared.lua")

TW = TW or {}
-- Every base the client knows about (the HUD scoreboard reads this instead of scanning all entities).
TW.ClientBases = TW.ClientBases or {}

-- The depot (sv_resupply.lua) and the command stand: client-only props round the HQ, picked by the side's build style
-- (TW_Build, set by sv_colony_run.lua); nothing is networked but the style and TW_HQ. Depot props sit on the ground
-- under them (one brush trace each, when the set is made). While the settlement's hq is up or being raised (TW_HQ) the
-- console is replaced by the style's stand, whose top is the console's (65 over the base origin); the console's
-- collision box is unchanged.
-- An entry: model, x, y, lift (its base over the ground or origin), yaw, scale.
local SETS = {
	field = {
		Stand = { { "models/props_junk/wood_pallet001a.mdl", 0, 0, 5, 0 }, { "models/props_junk/wood_crate002a.mdl", 0, 0, 29, 0 },
			{ "models/props_junk/plasticcrate01a.mdl", 0, 4, 57, 15 } },
		Depot = { { "models/props_junk/wood_crate002a.mdl", 90, 40, 20, 90 }, { "models/props_junk/wood_crate001a.mdl", 95, -40, 20, 25 },
			{ "models/props_c17/oildrum001.mdl", 70, 0, 0, 0 }, { "models/props_junk/wood_pallet001a.mdl", 120, 0, 5, 80 } },
	},
	combine = {
		Depot = { { "models/items/ammocrate_smg1.mdl", 90, 40, 0, 90 }, { "models/items/ammocrate_rockets.mdl", 90, -40, 0, 90 },
			{ "models/items/item_item_crate.mdl", 70, 0, 0, 20 } },
	},
	wild = {
		Stand = { { "models/props_canal/rock_riverbed02a.mdl", 0, 0, 32, 30, 1.23 } },
		Depot = { { "models/props_debris/broken_pile001a.mdl", 85, 30, 8, 40 } },
	},
}
local SET_OF = { combine = "combine", zombies = "wild", antlions = "wild" }
local DOWN = Vector(0, 0, 160)

local function Seat(base, def, ground)
	local mdl = ClientsideModel(def[1], RENDERGROUP_OPAQUE)
	if not IsValid(mdl) then return nil end
	mdl:SetParent(base)
	local pos = base:LocalToWorld(Vector(def[2], def[3], 40))
	if ground then
		local tr = util.TraceLine({ start = pos, endpos = pos - DOWN, mask = MASK_SOLID_BRUSHONLY })
		pos.z = (tr.Hit and tr.HitPos.z or base:GetPos().z) + def[4]
	else
		pos.z = base:GetPos().z + def[4]
	end
	mdl:SetPos(pos)
	mdl:SetAngles(base:LocalToWorldAngles(Angle(0, def[5], 0)))
	if def[6] then mdl:SetModelScale(def[6]) end
	return mdl
end

function ENT:DropProps()
	for _, mdl in pairs(self.TW_Crates or {}) do if IsValid(mdl) then mdl:Remove() end end
	self.TW_Crates = nil
end

-- The props for the base's current style and HQ state; remade only when either changes.
function ENT:MakeCrates()
	local set = SETS[SET_OF[self:GetNW2String("TW_Build", "")] or "field"]
	local stand = self:GetNW2Bool("TW_HQ", false) and set.Stand or nil
	local key = tostring(set) .. (stand and "+" or "")
	if self.TW_Crates and self.TW_PropKey == key then return end
	self:DropProps()
	local list = {}
	for _, def in ipairs(set.Depot) do list[#list + 1] = Seat(self, def, true) end
	for _, def in ipairs(stand or {}) do list[#list + 1] = Seat(self, def, false) end
	self.TW_Crates, self.TW_PropKey, self.TW_Stand = list, key, stand ~= nil
end

function ENT:Initialize()
	TW.ClientBases[self] = true
	self:MakeCrates()
end

function ENT:OnRemove()
	if TW.ClientBases then TW.ClientBases[self] = nil end
	self:DropProps()
end

function ENT:Draw()
	local now = CurTime()
	if now >= (self.TW_PropAt or 0) then self.TW_PropAt = now + 1 self:MakeCrates() end
	if not self.TW_Stand then self:DrawModel() end
end
