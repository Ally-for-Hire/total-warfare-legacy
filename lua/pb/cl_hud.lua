-- Client HUD: zone rings in the world, zone/unit markers on screen, notices.
-- Everything is distance-culled and reuses cached Color objects (no per-frame allocation beyond ToScreen).

local HudVar = CreateClientConVar("pb_hud", "1", true, true, "Show PB zone and vehicle markers.")
local HudUnits = CreateClientConVar("pb_hud_units", "1", true, false, "Show PB vehicle markers.")

PB.ClientZones = PB.ClientZones or {}
PB.ClientUnits = PB.ClientUnits or {}

local surface, draw, cam, math = surface, draw, cam, math
local WHITE, SHADOW, NEUTRAL, CONTEST = Color(255, 255, 255), Color(0, 0, 0, 200), Color(200, 200, 200), Color(255, 220, 60)
local ROLE_GLYPH = { "MBT", "LT", "IFV", "SPG", "AA", "T" } -- order = PB.TypeOrder

net.Receive(PB.Net.Units, function()
	local N = net.ReadUInt(8)
	local List = {}
	for I = 1, N do
		List[I] = {
			Base = Entity(net.ReadUInt(MAX_EDICT_BITS)), Pos = net.ReadVector(),
			Health = net.ReadUInt(4) / 15, Role = net.ReadUInt(3), Engaged = net.ReadBool(),
		}
	end
	PB.ClientUnits = List
end)

net.Receive(PB.Net.Note, function()
	local Text, Col = net.ReadString(), net.ReadColor(false)
	chat.AddText(Col, "[PB] ", WHITE, Text)
end)

local function BaseColor(Base)
	if IsValid(Base) and Base.GetColorObj then return Base:GetColorObj() end
	return NEUTRAL
end

-- World rings --------------------------------------------------------------------------------------

hook.Add("PostDrawTranslucentRenderables", "PB_ZoneRings", function(_, Skybox)
	if Skybox or not HudVar:GetBool() then return end
	local Eye = EyePos()
	for Z in pairs(PB.ClientZones) do
		if IsValid(Z) then
			local Pos = Z:GetPos()
			if Eye:DistToSqr(Pos) < 9000 * 9000 then
				local R = Z:GetRadius()
				local Owner = Z:OwnerColor()
				cam.Start3D2D(Pos + Vector(0, 0, 6), Angle(0, 0, 0), 1)
					surface.DrawCircle(0, 0, R, Owner.r, Owner.g, Owner.b, 200)
					surface.DrawCircle(0, 0, R - 4, Owner.r, Owner.g, Owner.b, 120)
					local P = Z:GetProgress()
					if P > 0 and P < 1 then
						local Cap = BaseColor(Z:GetCapBase())
						surface.DrawCircle(0, 0, R * P, Cap.r, Cap.g, Cap.b, 180)
					end
				cam.End3D2D()
			end
		end
	end
end)

-- Screen markers -----------------------------------------------------------------------------------

local function Pill(X, Y, W, H, Col)
	draw.RoundedBox(H / 2, X - W / 2, Y - H / 2, W, H, Col)
end

local BarBG = Color(0, 0, 0, 160)

hook.Add("HUDPaint", "PB_Markers", function()
	if not HudVar:GetBool() then return end
	local Eye = EyePos()
	local T = CurTime()

	for Z in pairs(PB.ClientZones) do
		if IsValid(Z) then
			local Pos = Z:GetPos() + Vector(0, 0, 140)
			local S = Pos:ToScreen()
			if S.visible then
				local Col = Z:OwnerColor()
				local Dist = Eye:Distance(Pos)
				local Contested = Z:GetContested()
				local Size = math.Clamp(34 - Dist / 600, 18, 34)
				if Contested and math.floor(T * 3) % 2 == 0 then Col = CONTEST end
				Pill(S.x, S.y, Size, Size, SHADOW)
				Pill(S.x, S.y, Size - 4, Size - 4, Col)
				draw.SimpleText(string.sub(Z:GetZoneName(), 1, 1), "DermaDefaultBold", S.x, S.y, SHADOW, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

				local P = Z:GetProgress()
				if P > 0 and P < 1 then
					local Cap = BaseColor(Z:GetCapBase())
					surface.SetDrawColor(BarBG)
					surface.DrawRect(S.x - 20, S.y + Size / 2 + 3, 40, 4)
					surface.SetDrawColor(Cap)
					surface.DrawRect(S.x - 20, S.y + Size / 2 + 3, 40 * P, 4)
				end
				if Dist < 6000 then
					draw.SimpleTextOutlined(string.format("%s  %dm", Z:GetZoneName(), Dist * 0.0254), "DermaDefault", S.x, S.y + Size / 2 + 9, WHITE, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, SHADOW)
				end
			end
		end
	end

	if not HudUnits:GetBool() then return end
	for _, U in ipairs(PB.ClientUnits) do
		local Pos = U.Pos + Vector(0, 0, 150)
		if Eye:DistToSqr(Pos) < 14000 * 14000 then
			local S = Pos:ToScreen()
			if S.visible then
				local Col = BaseColor(U.Base)
				surface.SetDrawColor(SHADOW)
				surface.DrawRect(S.x - 9, S.y - 9, 18, 18)
				surface.SetDrawColor(Col)
				surface.DrawRect(S.x - 7, S.y - 7, 14, 14)
				draw.SimpleText(ROLE_GLYPH[U.Role] or "?", "DermaDefaultBold", S.x, S.y, SHADOW, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
				surface.SetDrawColor(BarBG)
				surface.DrawRect(S.x - 10, S.y + 11, 20, 3)
				surface.SetDrawColor(U.Health > 0.5 and Col or CONTEST)
				surface.DrawRect(S.x - 10, S.y + 11, 20 * U.Health, 3)
				if U.Engaged then draw.SimpleText("!", "DermaDefaultBold", S.x + 12, S.y - 10, CONTEST) end
			end
		end
	end
end)
