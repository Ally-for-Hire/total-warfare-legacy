-- TW guided missile body (sv_infantry_missile.lua): TW steers it (SetLocalVelocity each guidance step) and fuses it with its
-- own sweep. An HL2 rpg_missile created from Lua showed the ERROR model and carried engine behaviour TW never used.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "TW Missile"
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_OPAQUE

local MODEL = "models/weapons/w_missile_closed.mdl"
util.PrecacheModel(MODEL)

function ENT:Initialize()
	self:SetModel(MODEL)
	if SERVER then
		self:SetMoveType(MOVETYPE_FLY)
		self:SetSolid(SOLID_NONE)
		self:DrawShadow(false)
		util.SpriteTrail(self, 0, Color(220, 220, 220, 160), false, 12, 2, 0.6, 1 / 12, "trails/smoke")
	end
end

if CLIENT then
	local Glow = Material("sprites/light_glow02_add")
	function ENT:Draw()
		self:DrawModel()
		render.SetMaterial(Glow)
		render.DrawSprite(self:GetPos() - self:GetForward() * 14, 32, 32, Color(255, 180, 90))
	end
end

-- The mod was PB NPC Bases: dupes and saves that name the old class still create this one.
if scripted_ents and scripted_ents.Alias then scripted_ents.Alias("pb_missile", "tw_missile") end
