-- Client HUD for watching and joining a war: scoreboard (supply, income, zones, kills per army), zone ownership,
-- unit labels (class and current order), kill feed, and a "you are being hunted" warning.
--
-- Cost rules: everything that is text or a colour is built at the rate the data arrives (1-2 Hz) or at a 0.5 s refresh,
-- never per frame; per frame only numbers go to surface.* (no Color/Vector/string creation). The only per-frame
-- allocations left are the engine's own return values: ToScreen() tables (capped at MAX_DRAWN markers + zones),
-- EyePos() and, while hunted, EyeAngles(). Everything is distance-culled and count-capped.

PB = PB or {}

-- Default is minimal: zone markers and the "you are hunted" warning. Everything else is opt-in (PB menu > Settings).
local HudVar = CreateClientConVar("pb_hud", "1", true, true, "Show the PB HUD (minimal by default: zone markers and hunted warning).")
local HudUnits = CreateClientConVar("pb_hud_units", "0", true, true, "Show PB unit markers and labels.")
CreateClientConVar("pb_hud_tactics", "0", true, true, "Label every PB vehicle with the tactic it is using (engaging, overwatch, hull-down, staging...).")
local HudScores = CreateClientConVar("pb_hud_scores", "0", true, false, "Show the PB scoreboard.")
local HudFeed = CreateClientConVar("pb_hud_feed", "0", true, true, "Show the PB kill feed (GMod's own kill feed already lists NPC deaths).")
local HudRings = CreateClientConVar("pb_hud_rings", "0", true, false, "Draw capture-zone rings on the ground.")
-- Whether the game window has focus (live reports flag lag measured while the owner was tabbed out: an unfocused
-- singleplayer client throttles its frames and the server ticks inside them).
local FocusVar = CreateClientConVar("pb_live_focus", "1", false, true, "Internal: 1 while the game window has focus.")
timer.Create("PB_LiveFocus", 1, 0, function()
	local F = system.HasFocus() and "1" or "0"
	if FocusVar:GetString() ~= F then RunConsoleCommand("pb_live_focus", F) end
end)

PB.ClientZones = PB.ClientZones or {}
PB.ClientBases = PB.ClientBases or {}

local surface, math, string, CurTime = surface, math, string, CurTime
local floor, min, max, sqrt, sin = math.floor, math.min, math.max, math.sqrt, math.sin

local WHITE, NEUTRAL = Color(255, 255, 255), Color(170, 170, 170)
local ALERT = { 255, 70, 50 }
local MAX_DRAWN, MAX_LABELS, MAX_FEED = 48, 14, 6
local UNIT_RANGE_SQR, LABEL_RANGE_SQR = 14000 * 14000, 5000 * 5000

-- Fonts (rebuilt when the resolution changes) ------------------------------------------------------------------

-- pb_hud_scale (accessibility): every PB HUD font and the zone markers are this many times their usual size.
local HudScale = CreateClientConVar("pb_hud_scale", "1", true, false, "Size of the PB HUD text and markers (0.75 - 2).", 0.75, 2)
local function Scale() return math.Clamp(HudScale:GetFloat(), 0.75, 2) end
local function MakeFonts()
	local H, K = ScrH(), Scale()
	surface.CreateFont("PB_Small", { font = "Tahoma", size = floor(max(12, floor(H / 80)) * K), weight = 600, extended = true })
	surface.CreateFont("PB_Score", { font = "Tahoma", size = floor(max(14, floor(H / 62)) * K), weight = 800, extended = true })
	surface.CreateFont("PB_Big", { font = "Tahoma", size = floor(max(22, floor(H / 36)) * K), weight = 900, extended = true })
end
MakeFonts()
hook.Add("OnScreenSizeChanged", "PB_HudFonts", function() MakeFonts() end)
if cvars and cvars.AddChangeCallback then cvars.AddChangeCallback("pb_hud_scale", function() MakeFonts() end, "PB_HudFonts") end

--- Text with a 1 px shadow, colour as numbers (no Color object per call).
local function Text(Str, X, Y, R, G, B, A)
	surface.SetTextColor(0, 0, 0, A * 0.8)
	surface.SetTextPos(X + 1, Y + 1)
	surface.DrawText(Str)
	surface.SetTextColor(R, G, B, A)
	surface.SetTextPos(X, Y)
	surface.DrawText(Str)
end
local ZonesWord = PB.L("hud.zones", "Zones") -- drawn every frame: looked up once

local function Measure(Font, Str)
	surface.SetFont(Font)
	return (surface.GetTextSize(Str))
end

-- Received data (arrays reused between messages) ---------------------------------------------------------------

local ROLE_SHORT = { MBT = "MBT", LT = "LT", IFV = "IFV", SPG = "SPG", AA = "AA", Transport = "TRN" }
local RoleName = {}
for I, T in ipairs(PB.TypeOrder or {}) do RoleName[I] = ROLE_SHORT[T] or T end

local Bs = { N = 0, Ent = {}, Kills = {}, Lost = {}, Inc = {}, Plan = {}, Name = {}, Col = {}, Row = {}, NameW = {}, PanelW = 0 }
local Us = { N = 0, X = {}, Y = {}, Z = {}, B = {}, HP = {}, Eng = {}, Label = {}, LabelW = {}, Draw = {}, NDraw = 0 }
local Hunt = { N = 0, At = -10, Text = "", TextW = 0, Detail = "", DetailW = 0, X = 0, Y = 0, Z = 0, Dist = 0, Sub = "" }
local Feed = {}   -- { Exp, KText, KCol, VText, VCol, Count, W...}
local ZoneList, Zs = {}, { N = 0, X = {}, Y = {}, Z = {}, Name = {}, Col = {}, Rad = {}, Prog = {}, Cont = {}, CapCol = {}, Label = {}, LabelW = {}, Init = {} }
local NameByEnt = {}

local function BaseName(EntIdx)
	return NameByEnt[EntIdx] or "?"
end

-- Colour-blind palette (pb_hud_colorblind 1): faction colours on the HUD come from the Okabe-Ito set, which stays apart
-- under red-green and blue-yellow colour blindness (the default palette puts red next to green). Each base keeps one
-- slot, by entity index among the PB bases (ranked once a second), so a side keeps its colour all game.
local ColorBlind = CreateClientConVar("pb_hud_colorblind", "0", true, false, "Colour-blind safe faction colours on the PB HUD (Okabe-Ito palette).")
local CB_PALETTE = { Color(230, 159, 0), Color(86, 180, 233), Color(0, 158, 115), Color(240, 228, 66), Color(0, 114, 178),
	Color(213, 94, 0), Color(204, 121, 167), Color(200, 200, 200) }
local CbRank, CbAt = {}, -1
local function FactionColor(E)
	if not (IsValid(E) and E.GetColorObj) then return NEUTRAL end
	if not ColorBlind:GetBool() then return E:GetColorObj() end
	local Now = CurTime()
	if Now - CbAt > 1 or Now < CbAt then
		CbAt = Now
		table.Empty(CbRank)
		local L = ents and ents.FindByClass and ents.FindByClass("pb_base") or {}
		table.sort(L, function(A, B) return A:EntIndex() < B:EntIndex() end)
		for I, B in ipairs(L) do CbRank[B] = I end
	end
	local R = CbRank[E] or 1
	return CB_PALETTE[(R - 1) % #CB_PALETTE + 1]
end
PB.HudFactionColor = FactionColor

local function BaseColorByEnt(EntIdx)
	return FactionColor(Entity(EntIdx))
end

-- Units message -------------------------------------------------------------------------------------------------------

local Words, Order, D2 = {}, {}, {}
local function ByDist(A, B) return D2[A] < D2[B] end

net.Receive(PB.Net.Units, function()
	local NB = net.ReadUInt(4)
	Bs.N = NB
	table.Empty(NameByEnt)
	for I = 1, NB do
		local Idx = net.ReadUInt(MAX_EDICT_BITS)
		Bs.Ent[I], Bs.Kills[I], Bs.Lost[I], Bs.Inc[I] = Idx, net.ReadUInt(12), net.ReadUInt(12), net.ReadUInt(12)
		Bs.Plan[I] = net.ReadString()
		local E = Entity(Idx)
		Bs.Name[I] = IsValid(E) and E.GetFactionName and E:GetFactionName() or "?"
		NameByEnt[Idx] = Bs.Name[I]
	end

	for I = 1, net.ReadUInt(4) do Words[I] = net.ReadString() end

	local N = net.ReadUInt(7)
	local Tac = net.ReadBool()
	local Eye = EyePos()
	for I = 1, N do
		Us.B[I] = net.ReadUInt(3) + 1
		Us.X[I], Us.Y[I], Us.Z[I] = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
		Us.HP[I] = net.ReadUInt(4) / 15
		local Role = net.ReadUInt(3)
		Us.Eng[I] = net.ReadBool()
		local W = Words[net.ReadUInt(4)] or ""
		local Count = net.ReadUInt(4)
		local T = Tac and PB.Tactics[net.ReadUInt(5)]
		if T then T = PB.L("tactic." .. T:gsub(" ", "_"), T) end
		local Name = Role == 0 and PB.L("hud.infantry", "Infantry x%d", Count) or (RoleName[Role] or "?")
		if T then Name = Name .. " [" .. T .. "]" end
		local Label = W ~= "" and (Name .. " - " .. W) or Name
		Us.Label[I] = Label
		Us.LabelW[I] = Measure("PB_Small", Label)
		D2[I] = (Us.X[I] - Eye.x) ^ 2 + (Us.Y[I] - Eye.y) ^ 2 + (Us.Z[I] - Eye.z) ^ 2
		Order[I] = I
	end
	for I = N + 1, #Order do Order[I] = nil end
	Us.N = N

	-- The nearest MAX_DRAWN units are the only ones ever drawn (nearest first, so the first MAX_LABELS get text).
	table.sort(Order, ByDist)
	local ND = min(N, MAX_DRAWN)
	for I = 1, ND do Us.Draw[I] = Order[I] end
	Us.NDraw = ND

	-- Hunt list
	local K = net.ReadUInt(4)
	Hunt.N = 0
	local Names, Total, Nearest = {}, 0, math.huge
	for _ = 1, K do
		local BI = net.ReadUInt(3) + 1
		local Count = net.ReadUInt(6)
		local Dist = net.ReadUInt(14) * 2
		local X, Y, Z = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
		Names[#Names + 1] = string.upper(Bs.Name[BI] or "an army")
		Total = Total + Count
		if Dist < Nearest then Nearest, Hunt.X, Hunt.Y, Hunt.Z = Dist, X, Y, Z end
	end
	if K > 0 then
		Hunt.N, Hunt.At, Hunt.Dist = K, CurTime(), Nearest
		Hunt.Text = PB.L("hud.hunted", "YOU ARE BEING HUNTED BY %s", table.concat(Names, " + "))
		Hunt.TextW = Measure("PB_Big", Hunt.Text)
		Hunt.Detail = Total == 1 and PB.L("hud.hunted_one", "1 unit after you, nearest %d m", floor(Nearest * 0.0254))
			or PB.L("hud.hunted_many", "%d units after you, nearest %d m", Total, floor(Nearest * 0.0254))
		Hunt.DetailW = Measure("PB_Score", Hunt.Detail)
	end
end)

-- Kill feed -------------------------------------------------------------------------------------------------------------

local function Side(Kind, BaseIdx, Role, Name, Soldier, Vehicle)
	-- Kind: 0 none/soldier(victim) etc., resolved by the caller's tables.
	local Col = BaseIdx ~= 0 and BaseColorByEnt(BaseIdx) or WHITE
	if Name ~= "" then return Name, WHITE end
	if Kind == Soldier then return BaseName(BaseIdx) .. " soldier", Col end
	if Kind == Vehicle then return BaseName(BaseIdx) .. " " .. (RoleName[Role] or "vehicle"), Col end
	return "something", WHITE
end

net.Receive(PB.Net.Feed, function()
	local N = net.ReadUInt(5)
	local Now = CurTime()
	for _ = 1, N do
		local VK, VB, VR = net.ReadUInt(2), net.ReadUInt(MAX_EDICT_BITS), net.ReadUInt(3)
		local KK, KB, KR = net.ReadUInt(2), net.ReadUInt(MAX_EDICT_BITS), net.ReadUInt(3)
		local Count, VN, KN = net.ReadUInt(5), net.ReadString(), net.ReadString()
		local VText, VCol, KText, KCol
		-- victim kinds: 0 soldier, 1 vehicle, 2 player. killer kinds: 1 soldier, 2 vehicle, 3 player.
		if VK == 2 then VText, VCol = VN, WHITE else VText, VCol = Side(VK == 0 and 1 or 2, VB, VR, "", 1, 2) end
		if KK == 3 then KText, KCol = KN, WHITE elseif KK == 0 then KText, KCol = "", WHITE else KText, KCol = Side(KK, KB, KR, "", 1, 2) end
		local E = { Exp = Now + 8, KText = KText, KCol = KCol, VText = VText, VCol = VCol, Mid = KText ~= "" and "  >  " or "" }
		E.VText = Count > 1 and (VText .. " x" .. Count) or VText
		E.KW, E.MW, E.VW = Measure("PB_Small", E.KText), Measure("PB_Small", E.Mid), Measure("PB_Small", E.VText)
		table.insert(Feed, 1, E)
		for I = #Feed, MAX_FEED + 1, -1 do Feed[I] = nil end
	end
end)

net.Receive(PB.Net.Note, function()
	local Str, Col = net.ReadString(), net.ReadColor(false)
	chat.AddText(Col, "[PB] ", WHITE, Str)
end)

-- Refresh (0.5 s): everything that reads entities or builds strings -------------------------------------------------

local NextRefresh = 0

local function ByName(A, B) return A:GetZoneName() < B:GetZoneName() end

local function Refresh(Now)
	NextRefresh = Now + 0.5

	-- Bases: name, colour and a pre-built stats line.
	local PW = 0
	for I = 1, Bs.N do
		local E = Entity(Bs.Ent[I])
		if IsValid(E) and E.GetFactionName then
			Bs.Name[I], Bs.Col[I] = E:GetFactionName(), FactionColor(E)
			NameByEnt[Bs.Ent[I]] = Bs.Name[I]
			local Plan = Bs.Plan[I] ~= "" and ("   " .. Bs.Plan[I]) or ""
			Bs.Row[I] = PB.L("hud.score_row", "Supply %d (+%d/min)   Vehicles %d/%d   Zones %d   Kills %d  Lost %d%s",
				E:GetPoints(), Bs.Inc[I], E:GetUnitCount(), E.GetCapNow and E:GetCapNow() or E:GetMaxUnits(), E:GetZonesHeld(), Bs.Kills[I], Bs.Lost[I], Plan)
		else
			Bs.Col[I], Bs.Row[I] = NEUTRAL, ""
		end
		Bs.NameW[I] = Measure("PB_Score", Bs.Name[I])
		PW = max(PW, Bs.NameW[I] + 18 + Measure("PB_Small", Bs.Row[I]) + 12)
	end
	Bs.PanelW = PW

	-- Zones: sorted, with owner colour and a pre-built label.
	local List = ZoneList
	for I = #List, 1, -1 do List[I] = nil end
	for Z in pairs(PB.ClientZones) do if IsValid(Z) then List[#List + 1] = Z end end
	table.sort(List, ByName)
	local Eye = EyePos()
	for I, Z in ipairs(List) do
		local P = Z:GetPos()
		local Owner, Cap = Z:GetOwnerBase(), Z:GetCapBase()
		Zs.X[I], Zs.Y[I], Zs.Z[I] = P.x, P.y, P.z
		Zs.Name[I], Zs.Rad[I], Zs.Prog[I], Zs.Cont[I] = Z:GetZoneName(), Z:GetRadius(), Z:GetProgress(), Z:GetContested()
		Zs.Col[I] = FactionColor(Owner)
		Zs.CapCol[I] = FactionColor(Cap)
		Zs.Init[I] = string.sub(Zs.Name[I], 1, 1)
		local Label = string.format("%s  %dm", Zs.Name[I], floor(Eye:Distance(P) * 0.0254))
		Zs.Label[I], Zs.LabelW[I] = Label, Measure("PB_Small", Label)
	end
	Zs.N = #List
end

-- World rings -----------------------------------------------------------------------------------------------------------

local RingPos, RingAng = Vector(), Angle()

hook.Add("PostDrawTranslucentRenderables", "PB_ZoneRings", function(_, Skybox, Skybox3D)
	if Skybox or Skybox3D or Zs.N == 0 or not HudVar:GetBool() or not HudRings:GetBool() then return end
	local Eye = EyePos()
	local Ex, Ey, Ez = Eye.x, Eye.y, Eye.z
	for I = 1, Zs.N do
		local Dx, Dy, Dz = Zs.X[I] - Ex, Zs.Y[I] - Ey, Zs.Z[I] - Ez
		local D2 = Dx * Dx + Dy * Dy + Dz * Dz
		if D2 < 9000 * 9000 then
			local R, C = Zs.Rad[I], Zs.Col[I]
			RingPos:SetUnpacked(Zs.X[I], Zs.Y[I], Zs.Z[I] + 6)
			cam.Start3D2D(RingPos, RingAng, 1)
				surface.DrawCircle(0, 0, R, C.r, C.g, C.b, 200)
				if D2 < 2500 * 2500 then surface.DrawCircle(0, 0, R - 4, C.r, C.g, C.b, 120) end
				local P = Zs.Prog[I]
				if P > 0 and P < 1 then
					local K = Zs.CapCol[I]
					surface.DrawCircle(0, 0, R * P, K.r, K.g, K.b, 180)
				end
			cam.End3D2D()
		end
	end
end)

-- Screen drawing ---------------------------------------------------------------------------------------------------------

local ScreenPos = Vector()

local function DrawScores()
	local X, Y = 16, 16
	local Rows = Bs.N + 1
	surface.SetDrawColor(0, 0, 0, 120)
	surface.DrawRect(X - 6, Y - 6, max(Bs.PanelW, 200) + 12, Rows * 24 + 8)
	for I = 1, Bs.N do
		local C = Bs.Col[I] or NEUTRAL
		local RowY = Y + (I - 1) * 24
		surface.SetDrawColor(C.r, C.g, C.b, 255)
		surface.DrawRect(X, RowY + 2, 8, 18)
		surface.SetFont("PB_Score")
		Text(Bs.Name[I] or "?", X + 14, RowY + 1, C.r, C.g, C.b, 255)
		surface.SetFont("PB_Small")
		Text(Bs.Row[I] or "", X + 14 + (Bs.NameW[I] or 0) + 12, RowY + 4, 235, 235, 235, 255)
	end
	-- One square per zone, in the colour of whoever holds it; flashing outline while it is being fought over.
	local RowY = Y + Bs.N * 24
	surface.SetFont("PB_Small")
	Text(ZonesWord, X, RowY + 4, 200, 200, 200, 255)
	local SX = X + 52
	local Blink = floor(CurTime() * 3) % 2 == 0
	for I = 1, Zs.N do
		local C = Zs.Col[I]
		local BX = SX + (I - 1) * 20
		if Zs.Cont[I] and Blink then surface.SetDrawColor(255, 220, 60, 255) else surface.SetDrawColor(0, 0, 0, 200) end
		surface.DrawRect(BX - 1, RowY + 3, 18, 18)
		surface.SetDrawColor(C.r, C.g, C.b, 255)
		surface.DrawRect(BX, RowY + 4, 16, 16)
		local P = Zs.Prog[I]
		if P > 0 and P < 1 then
			local K = Zs.CapCol[I]
			surface.SetDrawColor(K.r, K.g, K.b, 255)
			surface.DrawRect(BX, RowY + 18, 16 * P, 2)
		end
	end
end

local function DrawZones()
	local Eye = EyePos()
	local Ex, Ey, Ez = Eye.x, Eye.y, Eye.z
	local Blink = floor(CurTime() * 3) % 2 == 0
	surface.SetFont("PB_Small")
	for I = 1, Zs.N do
		ScreenPos:SetUnpacked(Zs.X[I], Zs.Y[I], Zs.Z[I] + 140)
		local S = ScreenPos:ToScreen()
		if S.visible then
			local Dx, Dy, Dz = Zs.X[I] - Ex, Zs.Y[I] - Ey, Zs.Z[I] + 140 - Ez
			local Dist = sqrt(Dx * Dx + Dy * Dy + Dz * Dz)
			local C = (Zs.Cont[I] and Blink) and nil or Zs.Col[I]
			local Size = max(18, min(34, 34 - Dist / 600)) * Scale()
			surface.SetDrawColor(0, 0, 0, 200)
			surface.DrawRect(S.x - Size / 2, S.y - Size / 2, Size, Size)
			if C then surface.SetDrawColor(C.r, C.g, C.b, 255) else surface.SetDrawColor(255, 220, 60, 255) end
			surface.DrawRect(S.x - Size / 2 + 2, S.y - Size / 2 + 2, Size - 4, Size - 4)
			local IW, IH = Measure("PB_Score", Zs.Init[I]), draw.GetFontHeight("PB_Score")
			Text(Zs.Init[I], S.x - IW / 2, S.y - IH / 2, 0, 0, 0, 255)
			local P = Zs.Prog[I]
			if P > 0 and P < 1 then
				local K = Zs.CapCol[I]
				surface.SetDrawColor(0, 0, 0, 160)
				surface.DrawRect(S.x - 20, S.y + Size / 2 + 3, 40, 4)
				surface.SetDrawColor(K.r, K.g, K.b, 255)
				surface.DrawRect(S.x - 20, S.y + Size / 2 + 3, 40 * P, 4)
			end
			if Dist < 6000 then
				surface.SetFont("PB_Small")
				Text(Zs.Label[I], S.x - Zs.LabelW[I] / 2, S.y + Size / 2 + 9, 255, 255, 255, 255)
			end
		end
	end
end

local function DrawUnits()
	local Eye = EyePos()
	local Ex, Ey, Ez = Eye.x, Eye.y, Eye.z
	for K = 1, Us.NDraw do
		local I = Us.Draw[K]
		local Dx, Dy, Dz = Us.X[I] - Ex, Us.Y[I] - Ey, Us.Z[I] - Ez
		local D2 = Dx * Dx + Dy * Dy + Dz * Dz
		if D2 < UNIT_RANGE_SQR then
			ScreenPos:SetUnpacked(Us.X[I], Us.Y[I], Us.Z[I] + 150)
			local S = ScreenPos:ToScreen()
			if S.visible then
				local C = Bs.Col[Us.B[I]] or NEUTRAL
				local X, Y = S.x, S.y
				surface.SetDrawColor(0, 0, 0, 220)
				surface.DrawRect(X - 8, Y - 8, 16, 16)
				surface.SetDrawColor(C.r, C.g, C.b, 255)
				surface.DrawRect(X - 6, Y - 6, 12, 12)
				surface.SetDrawColor(0, 0, 0, 160)
				surface.DrawRect(X - 10, Y + 10, 20, 3)
				local HP = Us.HP[I]
				if HP > 0.5 then surface.SetDrawColor(C.r, C.g, C.b, 255) else surface.SetDrawColor(255, 220, 60, 255) end
				surface.DrawRect(X - 10, Y + 10, 20 * HP, 3)
				if K <= MAX_LABELS and D2 < LABEL_RANGE_SQR then
					surface.SetFont("PB_Small")
					Text(Us.Label[I], X - Us.LabelW[I] / 2, Y - 26, 255, 255, 255, 255)
				end
				if Us.Eng[I] then
					surface.SetFont("PB_Score")
					Text("!", X + 11, Y - 10, 255, 220, 60, 255)
				end
			end
		end
	end
end

local function DrawFeed(Now)
	local W = ScrW()
	surface.SetFont("PB_Small")
	local Y = 16
	for I = #Feed, 1, -1 do if Now > Feed[I].Exp then table.remove(Feed, I) end end
	for I = 1, #Feed do
		local E = Feed[I]
		local A = min(255, (E.Exp - Now) * 255)
		local Total = E.KW + E.MW + E.VW
		local X = W - 16 - Total
		surface.SetDrawColor(0, 0, 0, A * 0.45)
		surface.DrawRect(X - 6, Y - 2, Total + 12, 20)
		surface.SetFont("PB_Small")
		Text(E.KText, X, Y, E.KCol.r, E.KCol.g, E.KCol.b, A)
		Text(E.Mid, X + E.KW, Y, 220, 220, 220, A)
		Text(E.VText, X + E.KW + E.MW, Y, E.VCol.r, E.VCol.g, E.VCol.b, A)
		Y = Y + 22
	end
end

-- Aggro countdown: the factions hostile to this player because they attacked them, and for how long (sv_factions.lua
-- PB.SendAggro, sent on change). Top right, in the faction's colour; labels rebuilt twice a second, not per frame.
local Aggro, AggroLabelAt = {}, 0
net.Receive(PB.Net.Aggro, function()
	for I = #Aggro, 1, -1 do Aggro[I] = nil end
	for I = 1, net.ReadUInt(3) do Aggro[I] = { Base = net.ReadUInt(MAX_EDICT_BITS), Until = net.ReadFloat(), Label = "", Col = NEUTRAL } end
	AggroLabelAt = 0
end)

local function DrawAggro(Now)
	if #Aggro == 0 then return end
	if Now >= AggroLabelAt then
		AggroLabelAt = Now + 0.5
		for I = #Aggro, 1, -1 do
			local A = Aggro[I]
			local Left = A.Until - Now
			if Left <= 0 then table.remove(Aggro, I) else
				local B = Entity(A.Base)
				local Name = IsValid(B) and B.GetFactionName and B:GetFactionName() or "A faction"
				A.Col = FactionColor(B)
				A.Label = PB.L("hud.hostile", "%s hostile  %d:%02d", Name, floor(Left / 60), floor(Left % 60))
			end
		end
	end
	local W = ScrW()
	for I, A in ipairs(Aggro) do
		local TW = Measure("PB_Score", A.Label)
		Text(A.Label, W - TW - 24, 24 + (I - 1) * 24, A.Col.r, A.Col.g, A.Col.b, 255)
	end
end

local function DrawHunt(Now)
	if Hunt.N == 0 or Now - Hunt.At > 2.5 then return end
	local W, H = ScrW(), ScrH()
	local Pulse = 0.55 + 0.45 * sin(Now * 7)
	local A = floor(255 * Pulse)
	-- red frame around the screen
	surface.SetDrawColor(ALERT[1], ALERT[2], ALERT[3], A * 0.5)
	surface.DrawRect(0, 0, W, 6) surface.DrawRect(0, H - 6, W, 6) surface.DrawRect(0, 0, 6, H) surface.DrawRect(W - 6, 0, 6, H)
	-- measured at draw time: widths taken when the message arrived go stale when fonts are rebuilt for a new resolution
	local TW, TH = Measure("PB_Big", Hunt.Text), draw.GetFontHeight("PB_Big")
	Text(Hunt.Text, (W - TW) / 2, H * 0.12, ALERT[1], ALERT[2], ALERT[3], 255)
	local DW = Measure("PB_Score", Hunt.Detail)
	Text(Hunt.Detail, (W - DW) / 2, H * 0.12 + TH + 4, 255, 255, 255, 255)

	-- Where from: compare the bearing to the nearest hunter with where we are looking.
	local Eye = EyePos()
	local Bearing = math.deg(math.atan2(Hunt.Y - Eye.y, Hunt.X - Eye.x))
	local Rel = (Bearing - EyeAngles().y + 180) % 360 - 180   -- -180..180, positive = to the left
	local Arrow
	if Rel > 150 or Rel < -150 then Arrow = "BEHIND YOU"
	elseif Rel > 30 then Arrow = "<<< LEFT"
	elseif Rel < -30 then Arrow = "RIGHT >>>"
	else Arrow = "AHEAD" end
	surface.SetFont("PB_Score")
	local AW = Measure("PB_Score", Arrow)
	local AX = Rel > 30 and Rel <= 150 and 24 or (Rel < -30 and Rel >= -150 and W - AW - 24 or (W - AW) / 2)
	local AY = (Rel > 150 or Rel < -150) and H - 80 or ((Rel > 30 or Rel < -30) and H / 2 or H * 0.12 + 66)
	Text(Arrow, AX, AY, 255, 220, 60, 255)
end

hook.Add("HUDPaint", "PB_Hud", function()
	if not HudVar:GetBool() then return end
	local Now = CurTime()
	if Now >= NextRefresh then Refresh(Now) end

	if HudScores:GetBool() and Bs.N > 0 then DrawScores() end
	DrawZones()
	if HudUnits:GetBool() then DrawUnits() end
	if HudFeed:GetBool() then DrawFeed(Now) end
	DrawHunt(Now)
	DrawAggro(Now)
end)


-- Client-side corpses of PB soldiers (servers without server ragdolls): same rule as the server's, 8 s and at most 6,
-- so a long war does not pile up ragdolls that cost every client frames.
local Corpses = {}
hook.Add("CreateClientsideRagdoll", "PB_Corpses", function(Owner, Rag)
	if not (IsValid(Owner) and IsValid(Rag) and Owner:GetNWBool("PB_Inf", false)) then return end
	for I = #Corpses, 1, -1 do if not IsValid(Corpses[I]) then table.remove(Corpses, I) end end
	Corpses[#Corpses + 1] = Rag
	while #Corpses > 6 do
		local Old = table.remove(Corpses, 1)
		if IsValid(Old) then Old:Remove() end
	end
	timer.Simple(8, function() if IsValid(Rag) then Rag:Remove() end end)
end)

-- Client lag profile (tools/live.py, docs/LIVE.md): in singleplayer the server ticks inside the client's frame, so slow
-- frames show up as server lag. `pb_live_cl_prof` times every client render/think hook by name for 5 s, plus real frame
-- times, and writes data/pb_live/cl_prof.json.
local CL_EVENTS = { "Think", "Tick", "HUDPaint", "HUDPaintBackground", "PostDrawHUD", "DrawOverlay", "PreRender", "PostRender",
	"RenderScene", "RenderScreenspaceEffects", "PreDrawOpaqueRenderables", "PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables",
	"PostDrawTranslucentRenderables", "CalcView", "CreateMove", "PreDrawHalos", "PostDrawEffects", "NeedsDepthPass", "PreDrawViewModel" }
concommand.Add("pb_live_cl_prof", function()
	local Saved, Cost, Seen = {}, {}, {}
	for _, Ev in ipairs(CL_EVENTS) do
		if not Seen[Ev] then
			Seen[Ev] = true
			for Name, Fn in pairs(table.Copy(hook.GetTable()[Ev] or {})) do
				if isfunction(Fn) and isstring(Name) then -- object-keyed hooks are left alone (sv_live.lua prof probe)
					local Key = Ev .. " / " .. tostring(Name)
					Saved[#Saved + 1] = { Ev, Name, Fn }
					hook.Add(Ev, Name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local T = SysTime()
						local A, B, C, D, E, F = Fn(...)
						Cost[Key] = (Cost[Key] or 0) + (SysTime() - T)
						return A, B, C, D, E, F
					end)
				end
			end
		end
	end
	local Frames, Worst, Last, T0 = 0, 0, SysTime(), SysTime()
	hook.Add("Think", "PB_LiveClFrames", function()
		local Now = SysTime()
		Frames, Worst, Last = Frames + 1, math.max(Worst, Now - Last), Now
	end)
	timer.Simple(5, function() xpcall(function()
		hook.Remove("Think", "PB_LiveClFrames")
		for _, S in ipairs(Saved) do hook.Add(S[1], S[2], S[3]) end
		local Wall = SysTime() - T0
		local Hooks = {}
		for K, V in pairs(Cost) do Hooks[#Hooks + 1] = { Hook = K, MsPerSec = V * 1000 / Wall } end
		table.sort(Hooks, function(A, B) return A.MsPerSec > B.MsPerSec end)
		while #Hooks > 25 do table.remove(Hooks) end
		local Sum = 0
		for _, H in ipairs(Hooks) do Sum = Sum + H.MsPerSec end
		local Classes = {}
		for _, E in ipairs(ents.GetAll()) do local C = E:GetClass() Classes[C] = (Classes[C] or 0) + 1 end
		local Top = {}
		for K, V in pairs(Classes) do Top[#Top + 1] = { K, V } end
		table.sort(Top, function(A, B) return A[2] > B[2] end)
		while #Top > 15 do table.remove(Top) end
		local Models = {}
		for _, E in ipairs(ents.GetAll()) do
			local C = E:GetClass()
			if C == "class C_BaseFlex" or C == "prop_physics" or C:find("prop2mesh", 1, true) or C == "base_anim" then
				local K = C .. " " .. (E:GetModel() or "?") .. (E:GetNoDraw() and " (nodraw)" or "")
				Models[K] = (Models[K] or 0) + 1
			end
		end
		local TopM = {}
		for K, V in pairs(Models) do TopM[#TopM + 1] = { K, V } end
		table.sort(TopM, function(A, B) return A[2] > B[2] end)
		while #TopM > 15 do table.remove(TopM) end
		file.CreateDir("pb_live")
		file.Write("pb_live/cl_prof.json", util.TableToJSON({ Models = TopM, FPS = Frames / Wall, WorstFrameMs = Worst * 1000, HooksMsPerSec = Sum,
			Hooks = Hooks, Entities = #ents.GetAll(), Classes = Top, ClientRagdolls = #ents.FindByClass("class C_ClientRagdoll") }, true))
		MsgN("[PB-live] client profile written: data/pb_live/cl_prof.json")
	end, function(Err)
		for _, S in ipairs(Saved) do hook.Add(S[1], S[2], S[3]) end
		file.CreateDir("pb_live")
		file.Write("pb_live/cl_prof.json", util.TableToJSON({ Error = tostring(Err) .. " | " .. debug.traceback() }))
	end) end)
end, nil, "Live testing: time every client render/think hook for 5 s (data/pb_live/cl_prof.json).")

-- Frame-time window for the render A/B (sv_live.lua `pb_live_report renderab`): 5 s of frames -> data/pb_live/fps_<tag>.json.
concommand.Add("pb_live_cl_fps", function(_, _, Args)
	local Tag = tostring(Args[1] or "x")
	local Times, Last, T0, Unfocused = {}, SysTime(), SysTime(), 0
	hook.Add("Think", "PB_LiveFps", function()
		local Now = SysTime()
		if not system.HasFocus() then Unfocused = Unfocused + 1 end
		Times[#Times + 1] = Now - Last
		Last = Now
	end)
	timer.Simple(5, function()
		hook.Remove("Think", "PB_LiveFps")
		table.sort(Times)
		local N, Sum = #Times, 0
		for _, T in ipairs(Times) do Sum = Sum + T end
		local Low = 0 -- 1 % low: mean of the slowest 1 % of frames, as FPS
		local K = math.max(1, math.floor(N * 0.01))
		for I = N - K + 1, N do Low = Low + (Times[I] or 0) end
		file.CreateDir("pb_live")
		file.Write("pb_live/fps_" .. Tag .. ".json", util.TableToJSON({ Tag = Tag, Frames = N, FPS = N / (SysTime() - T0),
			AvgMs = N > 0 and Sum / N * 1000 or 0, WorstMs = (Times[N] or 0) * 1000, Low1FPS = Low > 0 and K / Low or 0,
			Focused = Unfocused == 0, UnfocusedFrames = Unfocused, Ents = #ents.GetAll(), P2M = GetConVar("prop2mesh_render_disable") and GetConVar("prop2mesh_render_disable"):GetInt() or -1 }, true))
	end)
end, nil, "Live testing: record client frame times for a few seconds under a tag (data/pb_live/fps_<tag>.json).")

-- Class A/B (tools/live.py, docs/LIVE.md): what costs this client's frames. 3 s windows: a baseline, then each of the
-- most common entity classes hidden in turn (client-side, restored after), then every addon's render hooks off.
-- -> data/pb_live/cl_classab.json. Nothing is changed on the server.
local RENDER_EVENTS = { "PreDrawOpaqueRenderables", "PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables",
	"PostDrawTranslucentRenderables", "RenderScreenspaceEffects", "PostDrawEffects", "PreDrawHalos", "PreRender", "PostRender",
	"RenderScene", "HUDPaint", "HUDPaintBackground", "PostDrawHUD", "DrawOverlay", "PreDrawSkyBox", "PostDrawSkyBox" }
concommand.Add("pb_live_cl_classab", function()
	local Counts = {}
	for _, E in ipairs(ents.GetAll()) do
		if not E:IsPlayer() and not E:IsWeapon() and E ~= LocalPlayer():GetViewModel() then
			local C = E:GetClass()
			Counts[C] = (Counts[C] or 0) + 1
		end
	end
	local Classes = {}
	for C, N in pairs(Counts) do if N >= 3 then Classes[#Classes + 1] = { C, N } end end
	table.sort(Classes, function(A, B) return A[2] > B[2] end)
	while #Classes > 14 do table.remove(Classes) end
	-- A baseline window before every test: the scene changes during the run (fights start and end), so each test is
	-- compared with the frames just before it, not with one baseline at the start.
	local Tests = {}
	for _, C in ipairs(Classes) do
		Tests[#Tests + 1] = { Name = "baseline" }
		Tests[#Tests + 1] = { Name = "hide " .. C[1], Class = C[1], Count = C[2] }
	end
	Tests[#Tests + 1] = { Name = "baseline" }
	Tests[#Tests + 1] = { Name = "render hooks off", Hooks = true }
	local Results, Hidden, SavedHooks = {}, {}, {}
	local function Apply(T, On)
		if T.Class then
			if On then
				for _, E in ipairs(ents.FindByClass(T.Class)) do if not E:GetNoDraw() then E:SetNoDraw(true) Hidden[#Hidden + 1] = E end end
			else
				for _, E in ipairs(Hidden) do if IsValid(E) then E:SetNoDraw(false) end end
				Hidden = {}
			end
		elseif T.Hooks then
			if On then
				for _, Ev in ipairs(RENDER_EVENTS) do
					for Name, Fn in pairs(table.Copy(hook.GetTable()[Ev] or {})) do
						SavedHooks[#SavedHooks + 1] = { Ev, Name, Fn }
						hook.Remove(Ev, Name)
					end
				end
			else
				for _, S in ipairs(SavedHooks) do hook.Add(S[1], S[2], S[3]) end
				SavedHooks = {}
			end
		end
	end
	local I = 0
	local function Next()
		I = I + 1
		local T = Tests[I]
		if not T then
			file.CreateDir("pb_live")
			file.Write("pb_live/cl_classab.json", util.TableToJSON(Results, true))
			MsgN("[PB-live] class A/B written")
			return
		end
		Apply(T, true)
		local Frames, Unfocused, T0 = 0, 0, nil
		timer.Simple(0.5, function() -- let the change settle for half a second before measuring
			T0 = SysTime()
			hook.Add("Think", "PB_LiveClassAB", function()
				Frames = Frames + 1
				if not system.HasFocus() then Unfocused = Unfocused + 1 end
			end)
			timer.Simple(2, function()
				hook.Remove("Think", "PB_LiveClassAB")
				local Wall = SysTime() - T0
				Apply(T, false)
				Results[#Results + 1] = { Test = T.Name, Count = T.Count, FPS = Frames / Wall, AvgMs = Frames > 0 and Wall / Frames * 1000 or 0, Focused = Unfocused == 0 }
				Next()
			end)
		end)
	end
	Next()
end, nil, "Live testing: client frame-time A/B of entity classes hidden in turn (data/pb_live/cl_classab.json).")
