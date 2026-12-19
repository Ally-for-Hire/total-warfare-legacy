include("shared.lua")

TW = TW or {}
-- Every base the client knows about (the HUD scoreboard reads this instead of scanning all entities).
TW.ClientBases = TW.ClientBases or {}

local cam_Start3D2D, cam_End3D2D, draw_SimpleTextOutlined = cam.Start3D2D, cam.End3D2D, draw.SimpleTextOutlined
local BLACK, WHITE = Color(0, 0, 0, 220), Color(255, 255, 255)
local Tmp, Ang = Vector(), Angle()
local LABEL_DIST = 3000 -- u: the label fades out before this (H.Handover), so the limit is never seen
local DEPOT_COL = Color(0, 208, 255)
local Depot = GetConVar("tw_resupply")

-- The depot (sv_resupply.lua) and the command stand: client-only props round the HQ, picked by the side's build style
-- (TW_Build, set by sv_colony_run.lua); nothing is networked but the style and TW_HQ. Depot props sit on the ground
-- under them (one brush trace each, when the set is made). While the settlement's hq is up or being raised (TW_HQ) the
-- console is replaced by the style's stand, whose top is the console's (65 over the base origin), so the holo projector
-- (cl_holo_hud.lua, anchored on OBBMaxs) still rests on it; the console's collision box is unchanged.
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
	-- The projected HUD (cl_holo_hud.lua) shows all of this on the base's own plate.
	if TW.Holo and TW.Holo.On and TW.Holo.On() then return end
	local markers = TW.ClientCV and TW.ClientCV.WorldMarkers
	if not (markers and markers:GetBool()) then return end -- tw_world_markers: no name tag over the base

	local eye = EyePos()
	local pos = self:GetPos()
	local h = TW.Holo
	local shown = h and h.Handover and h.Handover(eye:Distance(pos), LABEL_DIST) or 1
	if shown <= 0 then return end

	-- The text changes a few times a minute: rebuild it twice a second, not every frame.
	if now >= (self.TW_LabelAt or 0) then
		self.TW_LabelAt = now + 0.5
		self.TW_Label = string.format("%d/%d vehicles  |  %d supply  |  %d regions", self:GetUnitCount(), self:GetMaxUnits(), self:GetPoints(), self:GetRegionsHeld())
		self.TW_Name = self:GetFactionName()
		local col = self:GetColorObj()
		self.TW_NameCol = Color(col.r, col.g, col.b) -- our own copy: its alpha is the fade
		self.TW_Depot = TW.L("base.depot", "SUPPLY DEPOT - park here to repair, rearm and refuel")
	end

	Tmp:Set(pos)
	Tmp.z = Tmp.z + 90
	Ang:SetUnpacked(0, math.deg(math.atan2(eye.y - Tmp.y, eye.x - Tmp.x)) + 90, 90)

	local a = 255 * shown
	self.TW_NameCol.a, WHITE.a, DEPOT_COL.a, BLACK.a = a, a, a, 220 * shown
	cam_Start3D2D(Tmp, Ang, 0.25)
		draw_SimpleTextOutlined(self.TW_Name, "DermaLarge", 0, 0, self.TW_NameCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 2, BLACK)
		draw_SimpleTextOutlined(self.TW_Label, "DermaDefaultBold", 0, 4, WHITE, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, BLACK)
		if not Depot or Depot:GetBool() then draw_SimpleTextOutlined(self.TW_Depot, "DermaDefaultBold", 0, 22, DEPOT_COL, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, BLACK) end
	cam_End3D2D()
end
