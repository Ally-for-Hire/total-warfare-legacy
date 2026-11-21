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
local HudFeed = CreateClientConVar("pb_hud_feed", "0", true, true, "Show the PB kill feed, top left (PB soldier deaths never appear in GMod's own kill feed).")
local HudBanter = CreateClientConVar("pb_hud_banter", "1", true, true, "Show the generals' banter on the HUD radio feed (each line says what that general just decided).")
local HudRings = CreateClientConVar("pb_hud_rings", "0", true, false, "Draw capture-zone rings on the ground.")
-- Whether the game window has focus (live reports flag lag measured while the owner was tabbed out: an unfocused
-- singleplayer client throttles its frames and the server ticks inside them).
local FocusVar = CreateClientConVar("pb_live_focus", "1", false, true, "Internal: 1 while the game window has focus.")
timer.Create("PB_LiveFocus", 1, 0, function()
	local f = system.HasFocus() and "1" or "0"
	if FocusVar:GetString() ~= f then RunConsoleCommand("pb_live_focus", f) end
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
	local h, k = ScrH(), Scale()
	surface.CreateFont("PB_Small", { font = "Tahoma", size = floor(max(12, floor(h / 80)) * k), weight = 600, extended = true })
	surface.CreateFont("PB_Score", { font = "Tahoma", size = floor(max(14, floor(h / 62)) * k), weight = 800, extended = true })
	surface.CreateFont("PB_Big", { font = "Tahoma", size = floor(max(22, floor(h / 36)) * k), weight = 900, extended = true })
end
MakeFonts()
hook.Add("OnScreenSizeChanged", "PB_HudFonts", function() MakeFonts() end)
if cvars and cvars.AddChangeCallback then cvars.AddChangeCallback("pb_hud_scale", function() MakeFonts() end, "PB_HudFonts") end

--- Text with a 1 px shadow, colour as numbers (no Color object per call).
local function Text(str, x, y, r, g, b, a)
	surface.SetTextColor(0, 0, 0, a * 0.8)
	surface.SetTextPos(x + 1, y + 1)
	surface.DrawText(str)
	surface.SetTextColor(r, g, b, a)
	surface.SetTextPos(x, y)
	surface.DrawText(str)
end
local ZonesWord = PB.L("hud.zones", "Zones") -- drawn every frame: looked up once

local function Measure(font, str)
	surface.SetFont(font)
	return (surface.GetTextSize(str))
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

local function BaseName(entIdx)
	return NameByEnt[entIdx] or "?"
end

-- Colour-blind palette (pb_hud_colorblind 1): faction colours on the HUD come from the Okabe-Ito set, which stays apart
-- under red-green and blue-yellow colour blindness (the default palette puts red next to green). Each base keeps one
-- slot, by entity index among the PB bases (ranked once a second), so a side keeps its colour all game.
local ColorBlind = CreateClientConVar("pb_hud_colorblind", "0", true, false, "Colour-blind safe faction colours on the PB HUD (Okabe-Ito palette).")
local CB_PALETTE = { Color(230, 159, 0), Color(86, 180, 233), Color(0, 158, 115), Color(240, 228, 66), Color(0, 114, 178),
	Color(213, 94, 0), Color(204, 121, 167), Color(200, 200, 200) }
local CbRank, CbAt = {}, -1
local function FactionColor(e)
	if not (IsValid(e) and e.GetColorObj) then return NEUTRAL end
	if not ColorBlind:GetBool() then return e:GetColorObj() end
	local now = CurTime()
	if now - CbAt > 1 or now < CbAt then
		CbAt = now
		table.Empty(CbRank)
		local l = ents and ents.FindByClass and ents.FindByClass("pb_base") or {}
		table.sort(l, function(a, b) return a:EntIndex() < b:EntIndex() end)
		for i, b in ipairs(l) do CbRank[b] = i end
	end
	local r = CbRank[e] or 1
	return CB_PALETTE[(r - 1) % #CB_PALETTE + 1]
end
PB.HudFactionColor = FactionColor

local function BaseColorByEnt(entIdx)
	return FactionColor(Entity(entIdx))
end

-- Units message -------------------------------------------------------------------------------------------------------

local Words, Order, D2 = {}, {}, {}
local function ByDist(a, b) return D2[a] < D2[b] end

net.Receive(PB.Net.Units, function()
	local nb = net.ReadUInt(4)
	Bs.N = nb
	table.Empty(NameByEnt)
	for i = 1, nb do
		local idx = net.ReadUInt(MAX_EDICT_BITS)
		Bs.Ent[i], Bs.Kills[i], Bs.Lost[i], Bs.Inc[i] = idx, net.ReadUInt(12), net.ReadUInt(12), net.ReadUInt(12)
		Bs.Plan[i] = net.ReadString()
		local e = Entity(idx)
		Bs.Name[i] = IsValid(e) and e.GetFactionName and e:GetFactionName() or "?"
		NameByEnt[idx] = Bs.Name[i]
	end

	for i = 1, net.ReadUInt(4) do Words[i] = net.ReadString() end

	local n = net.ReadUInt(7)
	local tac = net.ReadBool()
	local eye = EyePos()
	for i = 1, n do
		Us.B[i] = net.ReadUInt(3) + 1
		Us.X[i], Us.Y[i], Us.Z[i] = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
		Us.HP[i] = net.ReadUInt(4) / 15
		local role = net.ReadUInt(3)
		Us.Eng[i] = net.ReadBool()
		local w = Words[net.ReadUInt(4)] or ""
		local count = net.ReadUInt(4)
		local t = tac and PB.Tactics[net.ReadUInt(5)]
		if t then t = PB.L("tactic." .. t:gsub(" ", "_"), t) end
		local name = role == 0 and PB.L("hud.infantry", "Infantry x%d", count) or (RoleName[role] or "?")
		if t then name = name .. " [" .. t .. "]" end
		local label = w ~= "" and (name .. " - " .. w) or name
		Us.Label[i] = label
		Us.LabelW[i] = Measure("PB_Small", label)
		D2[i] = (Us.X[i] - eye.x) ^ 2 + (Us.Y[i] - eye.y) ^ 2 + (Us.Z[i] - eye.z) ^ 2
		Order[i] = i
	end
	for i = n + 1, #Order do Order[i] = nil end
	Us.N = n

	-- The nearest MAX_DRAWN units are the only ones ever drawn (nearest first, so the first MAX_LABELS get text).
	table.sort(Order, ByDist)
	local nd = min(n, MAX_DRAWN)
	for i = 1, nd do Us.Draw[i] = Order[i] end
	Us.NDraw = nd

	-- Hunt list
	local k = net.ReadUInt(4)
	Hunt.N = 0
	local names, total, nearest = {}, 0, math.huge
	for _ = 1, k do
		local bi = net.ReadUInt(3) + 1
		local count = net.ReadUInt(6)
		local dist = net.ReadUInt(14) * 2
		local x, y, z = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
		names[#names + 1] = string.upper(Bs.Name[bi] or "an army")
		total = total + count
		if dist < nearest then nearest, Hunt.X, Hunt.Y, Hunt.Z = dist, x, y, z end
	end
	if k > 0 then
		Hunt.N, Hunt.At, Hunt.Dist = k, CurTime(), nearest
		Hunt.Text = PB.L("hud.hunted", "YOU ARE BEING HUNTED BY %s", table.concat(names, " + "))
		Hunt.TextW = Measure("PB_Big", Hunt.Text)
		Hunt.Detail = total == 1 and PB.L("hud.hunted_one", "1 unit after you, nearest %d m", floor(nearest * 0.0254))
			or PB.L("hud.hunted_many", "%d units after you, nearest %d m", total, floor(nearest * 0.0254))
		Hunt.DetailW = Measure("PB_Score", Hunt.Detail)
	end
end)

-- Kill feed -------------------------------------------------------------------------------------------------------------

local function Side(kind, baseIdx, role, name, soldier, vehicle)
	-- Kind: 0 none/soldier(victim) etc., resolved by the caller's tables.
	local col = baseIdx ~= 0 and BaseColorByEnt(baseIdx) or WHITE
	if name ~= "" then return name, WHITE end
	if kind == soldier then return BaseName(baseIdx) .. " soldier", col end
	if kind == vehicle then return BaseName(baseIdx) .. " " .. (RoleName[role] or "vehicle"), col end
	return "something", WHITE
end

net.Receive(PB.Net.Feed, function()
	local n = net.ReadUInt(5)
	local now = CurTime()
	for _ = 1, n do
		local vk, vb, vr = net.ReadUInt(2), net.ReadUInt(MAX_EDICT_BITS), net.ReadUInt(3)
		local kk, kb, kr = net.ReadUInt(2), net.ReadUInt(MAX_EDICT_BITS), net.ReadUInt(3)
		local count, vn, kn = net.ReadUInt(5), net.ReadString(), net.ReadString()
		local vText, vCol, kText, kCol
		-- victim kinds: 0 soldier, 1 vehicle, 2 player. killer kinds: 1 soldier, 2 vehicle, 3 player.
		if vk == 2 then vText, vCol = vn, WHITE else vText, vCol = Side(vk == 0 and 1 or 2, vb, vr, "", 1, 2) end
		if kk == 3 then kText, kCol = kn, WHITE elseif kk == 0 then kText, kCol = "", WHITE else kText, kCol = Side(kk, kb, kr, "", 1, 2) end
		local e = { Exp = now + 8, KText = kText, KCol = kCol, VText = vText, VCol = vCol, Mid = kText ~= "" and "  >  " or "" }
		e.VText = count > 1 and (vText .. " x" .. count) or vText
		e.KW, e.MW, e.VW = Measure("PB_Small", e.KText), Measure("PB_Small", e.Mid), Measure("PB_Small", e.VText)
		table.insert(Feed, 1, e)
		for i = #Feed, MAX_FEED + 1, -1 do Feed[i] = nil end
	end
end)

-- Radio feed: the generals' banter (sv_banter.lua), bottom centre, a few lines that fade; kept out of the chat box.
-- Each line is also printed to the console for history.
local Radio = {} -- { Exp, Base, Who, Text }
local RADIO_LIFE, RADIO_FADE, MAX_RADIO = 7, 1, 3

net.Receive(PB.Net.Say, function()
	local idx, who, text = net.ReadUInt(MAX_EDICT_BITS), net.ReadString(), net.ReadString()
	table.insert(Radio, 1, { Exp = CurTime() + RADIO_LIFE, Base = idx, Who = who .. ": ", Text = text })
	for i = #Radio, MAX_RADIO + 1, -1 do Radio[i] = nil end
	MsgC(Color(200, 200, 200), "[PB radio] " .. who .. ": " .. text .. "\n")
end)

net.Receive(PB.Net.Note, function()
	local str, col = net.ReadString(), net.ReadColor(false)
	chat.AddText(col, "[PB] ", WHITE, str)
end)

-- Refresh (0.5 s): everything that reads entities or builds strings -------------------------------------------------

local NextRefresh = 0

local function ByName(a, b) return a:GetZoneName() < b:GetZoneName() end

local function Refresh(now)
	NextRefresh = now + 0.5

	-- Bases: name, colour and a pre-built stats line.
	local pw = 0
	for i = 1, Bs.N do
		local e = Entity(Bs.Ent[i])
		if IsValid(e) and e.GetFactionName then
			Bs.Name[i], Bs.Col[i] = e:GetFactionName(), FactionColor(e)
			NameByEnt[Bs.Ent[i]] = Bs.Name[i]
			local plan = Bs.Plan[i] ~= "" and ("   " .. Bs.Plan[i]) or ""
			Bs.Row[i] = PB.L("hud.score_row", "Supply %d (+%d/min)   Vehicles %d/%d   Zones %d   Kills %d  Lost %d%s",
				e:GetPoints(), Bs.Inc[i], e:GetUnitCount(), e.GetCapNow and e:GetCapNow() or e:GetMaxUnits(), e:GetZonesHeld(), Bs.Kills[i], Bs.Lost[i], plan)
		else
			Bs.Col[i], Bs.Row[i] = NEUTRAL, ""
		end
		Bs.NameW[i] = Measure("PB_Score", Bs.Name[i])
		pw = max(pw, Bs.NameW[i] + 18 + Measure("PB_Small", Bs.Row[i]) + 12)
	end
	Bs.PanelW = pw

	-- Zones: sorted, with owner colour and a pre-built label.
	local items = ZoneList
	for i = #items, 1, -1 do items[i] = nil end
	for z in pairs(PB.ClientZones) do if IsValid(z) then items[#items + 1] = z end end
	table.sort(items, ByName)
	local eye = EyePos()
	for i, z in ipairs(items) do
		local p = z:GetPos()
		local owner, cap = z:GetOwnerBase(), z:GetCapBase()
		Zs.X[i], Zs.Y[i], Zs.Z[i] = p.x, p.y, p.z
		Zs.Name[i], Zs.Rad[i], Zs.Prog[i], Zs.Cont[i] = z:GetZoneName(), z:GetRadius(), z:GetProgress(), z:GetContested()
		Zs.Col[i] = FactionColor(owner)
		Zs.CapCol[i] = FactionColor(cap)
		Zs.Init[i] = string.sub(Zs.Name[i], 1, 1)
		local label = string.format("%s  %dm", Zs.Name[i], floor(eye:Distance(p) * 0.0254))
		Zs.Label[i], Zs.LabelW[i] = label, Measure("PB_Small", label)
	end
	Zs.N = #items
end

-- World rings -----------------------------------------------------------------------------------------------------------

local RingPos, RingAng = Vector(), Angle()

hook.Add("PostDrawTranslucentRenderables", "PB_ZoneRings", function(_, skybox, skybox3D)
	if skybox or skybox3D or Zs.N == 0 or not HudVar:GetBool() or not HudRings:GetBool() then return end
	local eye = EyePos()
	local ex, ey, ez = eye.x, eye.y, eye.z
	for i = 1, Zs.N do
		local dx, dy, dz = Zs.X[i] - ex, Zs.Y[i] - ey, Zs.Z[i] - ez
		local d2 = dx * dx + dy * dy + dz * dz
		if d2 < 9000 * 9000 then
			local r, c = Zs.Rad[i], Zs.Col[i]
			RingPos:SetUnpacked(Zs.X[i], Zs.Y[i], Zs.Z[i] + 6)
			cam.Start3D2D(RingPos, RingAng, 1)
				surface.DrawCircle(0, 0, r, c.r, c.g, c.b, 200)
				if d2 < 2500 * 2500 then surface.DrawCircle(0, 0, r - 4, c.r, c.g, c.b, 120) end
				local p = Zs.Prog[i]
				if p > 0 and p < 1 then
					local k = Zs.CapCol[i]
					surface.DrawCircle(0, 0, r * p, k.r, k.g, k.b, 180)
				end
			cam.End3D2D()
		end
	end
end)

-- Screen drawing ---------------------------------------------------------------------------------------------------------

local ScreenPos = Vector()

local function DrawScores()
	local x, y = 16, 16
	local rows = Bs.N + 1
	surface.SetDrawColor(0, 0, 0, 120)
	surface.DrawRect(x - 6, y - 6, max(Bs.PanelW, 200) + 12, rows * 24 + 8)
	for i = 1, Bs.N do
		local c = Bs.Col[i] or NEUTRAL
		local rowY = y + (i - 1) * 24
		surface.SetDrawColor(c.r, c.g, c.b, 255)
		surface.DrawRect(x, rowY + 2, 8, 18)
		surface.SetFont("PB_Score")
		Text(Bs.Name[i] or "?", x + 14, rowY + 1, c.r, c.g, c.b, 255)
		surface.SetFont("PB_Small")
		Text(Bs.Row[i] or "", x + 14 + (Bs.NameW[i] or 0) + 12, rowY + 4, 235, 235, 235, 255)
	end
	-- One square per zone, in the colour of whoever holds it; flashing outline while it is being fought over.
	local rowY = y + Bs.N * 24
	surface.SetFont("PB_Small")
	Text(ZonesWord, x, rowY + 4, 200, 200, 200, 255)
	local sx = x + 52
	local blink = floor(CurTime() * 3) % 2 == 0
	for i = 1, Zs.N do
		local c = Zs.Col[i]
		local bx = sx + (i - 1) * 20
		if Zs.Cont[i] and blink then surface.SetDrawColor(255, 220, 60, 255) else surface.SetDrawColor(0, 0, 0, 200) end
		surface.DrawRect(bx - 1, rowY + 3, 18, 18)
		surface.SetDrawColor(c.r, c.g, c.b, 255)
		surface.DrawRect(bx, rowY + 4, 16, 16)
		local p = Zs.Prog[i]
		if p > 0 and p < 1 then
			local k = Zs.CapCol[i]
			surface.SetDrawColor(k.r, k.g, k.b, 255)
			surface.DrawRect(bx, rowY + 18, 16 * p, 2)
		end
	end
end

local function DrawZones()
	local eye = EyePos()
	local ex, ey, ez = eye.x, eye.y, eye.z
	local blink = floor(CurTime() * 3) % 2 == 0
	surface.SetFont("PB_Small")
	for i = 1, Zs.N do
		ScreenPos:SetUnpacked(Zs.X[i], Zs.Y[i], Zs.Z[i] + 140)
		local s = ScreenPos:ToScreen()
		if s.visible then
			local dx, dy, dz = Zs.X[i] - ex, Zs.Y[i] - ey, Zs.Z[i] + 140 - ez
			local dist = sqrt(dx * dx + dy * dy + dz * dz)
			local c = (Zs.Cont[i] and blink) and nil or Zs.Col[i]
			local size = max(18, min(34, 34 - dist / 600)) * Scale()
			surface.SetDrawColor(0, 0, 0, 200)
			surface.DrawRect(s.x - size / 2, s.y - size / 2, size, size)
			if c then surface.SetDrawColor(c.r, c.g, c.b, 255) else surface.SetDrawColor(255, 220, 60, 255) end
			surface.DrawRect(s.x - size / 2 + 2, s.y - size / 2 + 2, size - 4, size - 4)
			local iw, ih = Measure("PB_Score", Zs.Init[i]), draw.GetFontHeight("PB_Score")
			Text(Zs.Init[i], s.x - iw / 2, s.y - ih / 2, 0, 0, 0, 255)
			local p = Zs.Prog[i]
			if p > 0 and p < 1 then
				local k = Zs.CapCol[i]
				surface.SetDrawColor(0, 0, 0, 160)
				surface.DrawRect(s.x - 20, s.y + size / 2 + 3, 40, 4)
				surface.SetDrawColor(k.r, k.g, k.b, 255)
				surface.DrawRect(s.x - 20, s.y + size / 2 + 3, 40 * p, 4)
			end
			if dist < 6000 then
				surface.SetFont("PB_Small")
				Text(Zs.Label[i], s.x - Zs.LabelW[i] / 2, s.y + size / 2 + 9, 255, 255, 255, 255)
			end
		end
	end
end

local function DrawUnits()
	local eye = EyePos()
	local ex, ey, ez = eye.x, eye.y, eye.z
	for k = 1, Us.NDraw do
		local i = Us.Draw[k]
		local dx, dy, dz = Us.X[i] - ex, Us.Y[i] - ey, Us.Z[i] - ez
		local d2 = dx * dx + dy * dy + dz * dz
		if d2 < UNIT_RANGE_SQR then
			ScreenPos:SetUnpacked(Us.X[i], Us.Y[i], Us.Z[i] + 150)
			local s = ScreenPos:ToScreen()
			if s.visible then
				local c = Bs.Col[Us.B[i]] or NEUTRAL
				local x, y = s.x, s.y
				surface.SetDrawColor(0, 0, 0, 220)
				surface.DrawRect(x - 8, y - 8, 16, 16)
				surface.SetDrawColor(c.r, c.g, c.b, 255)
				surface.DrawRect(x - 6, y - 6, 12, 12)
				surface.SetDrawColor(0, 0, 0, 160)
				surface.DrawRect(x - 10, y + 10, 20, 3)
				local hp = Us.HP[i]
				if hp > 0.5 then surface.SetDrawColor(c.r, c.g, c.b, 255) else surface.SetDrawColor(255, 220, 60, 255) end
				surface.DrawRect(x - 10, y + 10, 20 * hp, 3)
				if k <= MAX_LABELS and d2 < LABEL_RANGE_SQR then
					surface.SetFont("PB_Small")
					Text(Us.Label[i], x - Us.LabelW[i] / 2, y - 26, 255, 255, 255, 255)
				end
				if Us.Eng[i] then
					surface.SetFont("PB_Score")
					Text("!", x + 11, y - 10, 255, 220, 60, 255)
				end
			end
		end
	end
end

-- Top left, below the scoreboard when it is shown (the game's own kill feed, top right, never lists PB soldiers).
local function DrawFeed(now, y)
	surface.SetFont("PB_Small")
	for i = #Feed, 1, -1 do if now > Feed[i].Exp then table.remove(Feed, i) end end
	for i = 1, #Feed do
		local e = Feed[i]
		local a = min(255, (e.Exp - now) * 255)
		local total = e.KW + e.MW + e.VW
		local x = 16
		surface.SetDrawColor(0, 0, 0, a * 0.45)
		surface.DrawRect(x - 6, y - 2, total + 12, 20)
		surface.SetFont("PB_Small")
		Text(e.KText, x, y, e.KCol.r, e.KCol.g, e.KCol.b, a)
		Text(e.Mid, x + e.KW, y, 220, 220, 220, a)
		Text(e.VText, x + e.KW + e.MW, y, e.VCol.r, e.VCol.g, e.VCol.b, a)
		y = y + 22
	end
end

-- Aggro countdown: the factions hostile to this player because they attacked them, and for how long (sv_factions.lua
-- PB.SendAggro, sent on change). Top right, in the faction's colour; labels rebuilt twice a second, not per frame.
local Aggro, AggroLabelAt = {}, 0
net.Receive(PB.Net.Aggro, function()
	for i = #Aggro, 1, -1 do Aggro[i] = nil end
	for i = 1, net.ReadUInt(3) do Aggro[i] = { Base = net.ReadUInt(MAX_EDICT_BITS), Until = net.ReadFloat(), Label = "", Col = NEUTRAL } end
	AggroLabelAt = 0
end)

local function DrawAggro(now)
	if #Aggro == 0 then return end
	if now >= AggroLabelAt then
		AggroLabelAt = now + 0.5
		for i = #Aggro, 1, -1 do
			local a = Aggro[i]
			local left = a.Until - now
			if left <= 0 then table.remove(Aggro, i) else
				local b = Entity(a.Base)
				local name = IsValid(b) and b.GetFactionName and b:GetFactionName() or "A faction"
				a.Col = FactionColor(b)
				a.Label = PB.L("hud.hostile", "%s hostile  %d:%02d", name, floor(left / 60), floor(left % 60))
			end
		end
	end
	local w = ScrW()
	for i, a in ipairs(Aggro) do
		local tw = Measure("PB_Score", a.Label)
		Text(a.Label, w - tw - 24, 24 + (i - 1) * 24, a.Col.r, a.Col.g, a.Col.b, 255)
	end
end

local function DrawRadio(now)
	for i = #Radio, 1, -1 do if now > Radio[i].Exp then table.remove(Radio, i) end end
	local n = #Radio
	if n == 0 then return end
	local w, h = ScrW(), ScrH()
	local lh = draw.GetFontHeight("PB_Small") + 6
	local y = floor(h * 0.80)
	for i = 1, n do
		local e = Radio[i]
		local a = min(255, (e.Exp - now) / RADIO_FADE * 255)
		local ww, tw = Measure("PB_Small", e.Who), Measure("PB_Small", e.Text)
		local x = floor((w - ww - tw) / 2)
		surface.SetDrawColor(0, 0, 0, a * 0.45)
		surface.DrawRect(x - 8, y - 3, ww + tw + 16, lh)
		local b = Entity(e.Base)
		local col = IsValid(b) and FactionColor(b) or WHITE
		surface.SetFont("PB_Small")
		Text(e.Who, x, y, col.r, col.g, col.b, a)
		Text(e.Text, x + ww, y, 235, 235, 235, a)
		y = y - lh
	end
end

local function DrawHunt(now)
	if Hunt.N == 0 or now - Hunt.At > 2.5 then return end
	local w, h = ScrW(), ScrH()
	local pulse = 0.55 + 0.45 * sin(now * 7)
	local a = floor(255 * pulse)
	-- red frame around the screen
	surface.SetDrawColor(ALERT[1], ALERT[2], ALERT[3], a * 0.5)
	surface.DrawRect(0, 0, w, 6) surface.DrawRect(0, h - 6, w, 6) surface.DrawRect(0, 0, 6, h) surface.DrawRect(w - 6, 0, 6, h)
	-- measured at draw time: widths taken when the message arrived go stale when fonts are rebuilt for a new resolution
	local tw, th = Measure("PB_Big", Hunt.Text), draw.GetFontHeight("PB_Big")
	Text(Hunt.Text, (w - tw) / 2, h * 0.12, ALERT[1], ALERT[2], ALERT[3], 255)
	local dw = Measure("PB_Score", Hunt.Detail)
	Text(Hunt.Detail, (w - dw) / 2, h * 0.12 + th + 4, 255, 255, 255, 255)

	-- Where from: compare the bearing to the nearest hunter with where we are looking.
	local eye = EyePos()
	local bearing = math.deg(math.atan2(Hunt.Y - eye.y, Hunt.X - eye.x))
	local rel = (bearing - EyeAngles().y + 180) % 360 - 180   -- -180..180, positive = to the left
	local arrow
	if rel > 150 or rel < -150 then arrow = "BEHIND YOU"
	elseif rel > 30 then arrow = "<<< LEFT"
	elseif rel < -30 then arrow = "RIGHT >>>"
	else arrow = "AHEAD" end
	surface.SetFont("PB_Score")
	local aw = Measure("PB_Score", arrow)
	local ax = rel > 30 and rel <= 150 and 24 or (rel < -30 and rel >= -150 and w - aw - 24 or (w - aw) / 2)
	local ay = (rel > 150 or rel < -150) and h - 80 or ((rel > 30 or rel < -30) and h / 2 or h * 0.12 + 66)
	Text(arrow, ax, ay, 255, 220, 60, 255)
end

hook.Add("HUDPaint", "PB_Hud", function()
	if not HudVar:GetBool() then return end
	local now = CurTime()
	if now >= NextRefresh then Refresh(now) end

	local scores = HudScores:GetBool() and Bs.N > 0
	if scores then DrawScores() end
	DrawZones()
	if HudUnits:GetBool() then DrawUnits() end
	if HudFeed:GetBool() then DrawFeed(now, scores and 16 + (Bs.N + 1) * 24 + 14 or 16) end
	if HudBanter:GetBool() then DrawRadio(now) end
	DrawHunt(now)
	DrawAggro(now)
end)


-- Client-side corpses of PB soldiers (servers without server ragdolls): same rule as the server's, 8 s and at most 6,
-- so a long war does not pile up ragdolls that cost every client frames.
local Corpses = {}
hook.Add("CreateClientsideRagdoll", "PB_Corpses", function(owner, rag)
	if not (IsValid(owner) and IsValid(rag) and owner:GetNWBool("PB_Inf", false)) then return end
	for i = #Corpses, 1, -1 do if not IsValid(Corpses[i]) then table.remove(Corpses, i) end end
	Corpses[#Corpses + 1] = rag
	while #Corpses > 6 do
		local old = table.remove(Corpses, 1)
		if IsValid(old) then old:Remove() end
	end
	timer.Simple(8, function() if IsValid(rag) then rag:Remove() end end)
end)

-- Client lag profile (dev/tools/live.py, dev/docs/LIVE.md): in singleplayer the server ticks inside the client's frame, so slow
-- frames show up as server lag. `pb_live_cl_prof` times every client render/think hook by name for 5 s, plus real frame
-- times, and writes data/pb_live/cl_prof.json.
local CL_EVENTS = { "Think", "Tick", "HUDPaint", "HUDPaintBackground", "PostDrawHUD", "DrawOverlay", "PreRender", "PostRender",
	"RenderScene", "RenderScreenspaceEffects", "PreDrawOpaqueRenderables", "PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables",
	"PostDrawTranslucentRenderables", "CalcView", "CreateMove", "PreDrawHalos", "PostDrawEffects", "NeedsDepthPass", "PreDrawViewModel" }
concommand.Add("pb_live_cl_prof", function()
	local saved, cost, seen = {}, {}, {}
	for _, ev in ipairs(CL_EVENTS) do
		if not seen[ev] then
			seen[ev] = true
			for name, fn in pairs(table.Copy(hook.GetTable()[ev] or {})) do
				if isfunction(fn) and isstring(name) then -- object-keyed hooks are left alone (sv_live.lua prof probe)
					local key = ev .. " / " .. tostring(name)
					saved[#saved + 1] = { ev, name, fn }
					hook.Add(ev, name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local t = SysTime()
						local a, b, c, d, e, f = fn(...)
						cost[key] = (cost[key] or 0) + (SysTime() - t)
						return a, b, c, d, e, f
					end)
				end
			end
		end
	end
	local frames, worst, last, t0 = 0, 0, SysTime(), SysTime()
	hook.Add("Think", "PB_LiveClFrames", function()
		local now = SysTime()
		frames, worst, last = frames + 1, math.max(worst, now - last), now
	end)
	timer.Simple(5, function() xpcall(function()
		hook.Remove("Think", "PB_LiveClFrames")
		for _, s in ipairs(saved) do hook.Add(s[1], s[2], s[3]) end
		local wall = SysTime() - t0
		local hooks = {}
		for k, v in pairs(cost) do hooks[#hooks + 1] = { Hook = k, MsPerSec = v * 1000 / wall } end
		table.sort(hooks, function(a, b) return a.MsPerSec > b.MsPerSec end)
		while #hooks > 25 do table.remove(hooks) end
		local sum = 0
		for _, h in ipairs(hooks) do sum = sum + h.MsPerSec end
		local classes = {}
		for _, e in ipairs(ents.GetAll()) do local c = e:GetClass() classes[c] = (classes[c] or 0) + 1 end
		local top = {}
		for k, v in pairs(classes) do top[#top + 1] = { k, v } end
		table.sort(top, function(a, b) return a[2] > b[2] end)
		while #top > 15 do table.remove(top) end
		local models = {}
		for _, e in ipairs(ents.GetAll()) do
			local c = e:GetClass()
			if c == "class C_BaseFlex" or c == "prop_physics" or c:find("prop2mesh", 1, true) or c == "base_anim" then
				local k = c .. " " .. (e:GetModel() or "?") .. (e:GetNoDraw() and " (nodraw)" or "")
				models[k] = (models[k] or 0) + 1
			end
		end
		local topM = {}
		for k, v in pairs(models) do topM[#topM + 1] = { k, v } end
		table.sort(topM, function(a, b) return a[2] > b[2] end)
		while #topM > 15 do table.remove(topM) end
		file.CreateDir("pb_live")
		file.Write("pb_live/cl_prof.json", util.TableToJSON({ Models = topM, FPS = frames / wall, WorstFrameMs = worst * 1000, HooksMsPerSec = sum,
			Hooks = hooks, Entities = #ents.GetAll(), Classes = top, ClientRagdolls = #ents.FindByClass("class C_ClientRagdoll") }, true))
		MsgN("[PB-live] client profile written: data/pb_live/cl_prof.json")
	end, function(err)
		for _, s in ipairs(saved) do hook.Add(s[1], s[2], s[3]) end
		file.CreateDir("pb_live")
		file.Write("pb_live/cl_prof.json", util.TableToJSON({ Error = tostring(err) .. " | " .. debug.traceback() }))
	end) end)
end, nil, "Live testing: time every client render/think hook for 5 s (data/pb_live/cl_prof.json).")

-- Frame-time window for the render A/B (sv_live.lua `pb_live_report renderab`): 5 s of frames -> data/pb_live/fps_<tag>.json.
concommand.Add("pb_live_cl_fps", function(_, _, args)
	local tag = tostring(args[1] or "x")
	local times, last, t0, unfocused = {}, SysTime(), SysTime(), 0
	hook.Add("Think", "PB_LiveFps", function()
		local now = SysTime()
		if not system.HasFocus() then unfocused = unfocused + 1 end
		times[#times + 1] = now - last
		last = now
	end)
	timer.Simple(5, function()
		hook.Remove("Think", "PB_LiveFps")
		table.sort(times)
		local n, sum = #times, 0
		for _, t in ipairs(times) do sum = sum + t end
		local low = 0 -- 1 % low: mean of the slowest 1 % of frames, as FPS
		local k = math.max(1, math.floor(n * 0.01))
		for i = n - k + 1, n do low = low + (times[i] or 0) end
		file.CreateDir("pb_live")
		file.Write("pb_live/fps_" .. tag .. ".json", util.TableToJSON({ Tag = tag, Frames = n, FPS = n / (SysTime() - t0),
			AvgMs = n > 0 and sum / n * 1000 or 0, WorstMs = (times[n] or 0) * 1000, Low1FPS = low > 0 and k / low or 0,
			Focused = unfocused == 0, UnfocusedFrames = unfocused, Ents = #ents.GetAll(), P2M = GetConVar("prop2mesh_render_disable") and GetConVar("prop2mesh_render_disable"):GetInt() or -1 }, true))
	end)
end, nil, "Live testing: record client frame times for a few seconds under a tag (data/pb_live/fps_<tag>.json).")

-- Class A/B (dev/tools/live.py, dev/docs/LIVE.md): what costs this client's frames. 3 s windows: a baseline, then each of the
-- most common entity classes hidden in turn (client-side, restored after), then every addon's render hooks off.
-- -> data/pb_live/cl_classab.json. Nothing is changed on the server.
local RENDER_EVENTS = { "PreDrawOpaqueRenderables", "PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables",
	"PostDrawTranslucentRenderables", "RenderScreenspaceEffects", "PostDrawEffects", "PreDrawHalos", "PreRender", "PostRender",
	"RenderScene", "HUDPaint", "HUDPaintBackground", "PostDrawHUD", "DrawOverlay", "PreDrawSkyBox", "PostDrawSkyBox" }
concommand.Add("pb_live_cl_classab", function(_, _, args)
	local counts = {}
	for _, e in ipairs(ents.GetAll()) do
		if not e:IsPlayer() and not e:IsWeapon() and e ~= LocalPlayer():GetViewModel() then
			local c = e:GetClass()
			counts[c] = (counts[c] or 0) + 1
		end
	end
	local classes = {}
	for c, n in pairs(counts) do if n >= 3 then classes[#classes + 1] = { c, n } end end
	table.sort(classes, function(a, b) return a[2] > b[2] end)
	while #classes > 14 do table.remove(classes) end
	-- Arguments pick the classes and how often each is tested: `pb_live_cl_classab 3 acf_crew beam` (repeats first).
	local reps = 1
	if args and #args > 0 then
		reps = math.Clamp(tonumber(args[1]) or 1, 1, 10)
		classes = {}
		for k = tonumber(args[1]) and 2 or 1, #args do classes[#classes + 1] = { args[k], counts[args[k]] or 0 } end
	end
	-- A baseline window before every test: the scene changes during the run (fights start and end), so each test is
	-- compared with the frames just before it, not with one baseline at the start.
	local tests = {}
	for _ = 1, reps do
		for _, c in ipairs(classes) do
			tests[#tests + 1] = { Name = "baseline" }
			tests[#tests + 1] = { Name = "hide " .. c[1], Class = c[1], Count = c[2] }
		end
	end
	tests[#tests + 1] = { Name = "baseline" }
	tests[#tests + 1] = { Name = "render hooks off", Hooks = true }
	local results, hidden, savedHooks = {}, {}, {}
	local function Apply(t, on)
		if t.Class then
			if on then
				for _, e in ipairs(ents.FindByClass(t.Class)) do if not e:GetNoDraw() then e:SetNoDraw(true) hidden[#hidden + 1] = e end end
			else
				for _, e in ipairs(hidden) do if IsValid(e) then e:SetNoDraw(false) end end
				hidden = {}
			end
		elseif t.Hooks then
			if on then
				for _, ev in ipairs(RENDER_EVENTS) do
					for name, fn in pairs(table.Copy(hook.GetTable()[ev] or {})) do
						savedHooks[#savedHooks + 1] = { ev, name, fn }
						hook.Remove(ev, name)
					end
				end
			else
				for _, s in ipairs(savedHooks) do hook.Add(s[1], s[2], s[3]) end
				savedHooks = {}
			end
		end
	end
	local i = 0
	local function Next()
		i = i + 1
		local t = tests[i]
		if not t then
			file.CreateDir("pb_live")
			file.Write("pb_live/cl_classab.json", util.TableToJSON(results, true))
			MsgN("[PB-live] class A/B written")
			return
		end
		Apply(t, true)
		local frames, unfocused, t0 = 0, 0, nil
		timer.Simple(0.5, function() -- let the change settle for half a second before measuring
			t0 = SysTime()
			hook.Add("Think", "PB_LiveClassAB", function()
				frames = frames + 1
				if not system.HasFocus() then unfocused = unfocused + 1 end
			end)
			timer.Simple(2, function()
				hook.Remove("Think", "PB_LiveClassAB")
				local wall = SysTime() - t0
				Apply(t, false)
				results[#results + 1] = { Test = t.Name, Count = t.Count, FPS = frames / wall, AvgMs = frames > 0 and wall / frames * 1000 or 0, Focused = unfocused == 0 }
				Next()
			end)
		end)
	end
	Next()
end, nil, "Live testing: client frame-time A/B of entity classes hidden in turn (data/pb_live/cl_classab.json).")

-- Frame phases (dev/docs/LIVE.md): where the client's frame time goes, measured on the same frames, so a moving camera does
-- not skew it. SysTime marks at the render hook boundaries split each frame into logic (frame start to RenderScene),
-- sky (3D skybox), world (sky end, or RenderScene, to the opaque pass), opaque entities, the gap before the translucent
-- pass, translucent entities (beams, sprites, glass), and after (effects, HUD, present, GPU wait). The engine runs the
-- opaque pass once per scene view (main view, water reflection, RT cameras): Views counts them. Read-only: every hook
-- returns nothing, and the client settings that change render cost are only reported. 6 s ->
-- data/pb_live/cl_phases.json.
local PHASE_CVARS = { "gmod_mcore_test", "mat_queue_mode", "cl_threaded_bone_setup", "r_threaded_renderables",
	"r_threaded_particles", "fps_max", "r_shadows", "mat_specular", "r_waterforceexpensive", "r_3dsky", "mat_antialias",
	"prop2mesh_render_disable", "r_lod", "cl_ragdoll_physics_enable", "g_ragdoll_maxcount", "mat_picmip" }
concommand.Add("pb_live_cl_phases", function()
	local acc = { Logic = 0, Sky = 0, World = 0, Opaque = 0, Gap = 0, Translucent = 0, After = 0 }
	local frames, views, unfocused, worst = 0, 0, 0, 0
	local frameStart, mark, sky0, op0, tr0
	local t0 = SysTime()
	local function Phase(k, from, now) if from then acc[k] = acc[k] + (now - from) end end
	hook.Add("Think", "PB_LivePhases", function()
		local now = SysTime()
		if frameStart then
			local ft = now - frameStart
			if ft > worst then worst = ft end
			Phase("After", mark, now)
			frames = frames + 1
		end
		if not system.HasFocus() then unfocused = unfocused + 1 end
		frameStart, mark = now, nil
	end)
	hook.Add("RenderScene", "PB_LivePhases", function()
		local now = SysTime()
		Phase("Logic", frameStart, now)
		mark = now
	end)
	hook.Add("PreDrawSkyBox", "PB_LivePhases", function() sky0 = SysTime() end)
	hook.Add("PostDrawSkyBox", "PB_LivePhases", function()
		local now = SysTime()
		Phase("Sky", sky0, now)
		mark = now
	end)
	hook.Add("PreDrawOpaqueRenderables", "PB_LivePhases", function(depth, skybox)
		if depth or skybox then return end
		local now = SysTime()
		Phase("World", mark, now)
		op0 = now
		views = views + 1
	end)
	hook.Add("PostDrawOpaqueRenderables", "PB_LivePhases", function(depth, skybox)
		if depth or skybox then return end
		local now = SysTime()
		Phase("Opaque", op0, now)
		mark = now
	end)
	hook.Add("PreDrawTranslucentRenderables", "PB_LivePhases", function(depth, skybox)
		if depth or skybox then return end
		local now = SysTime()
		Phase("Gap", mark, now)
		tr0 = now
	end)
	hook.Add("PostDrawTranslucentRenderables", "PB_LivePhases", function(depth, skybox)
		if depth or skybox then return end
		local now = SysTime()
		Phase("Translucent", tr0, now)
		mark = now
	end)
	timer.Simple(6, function()
		for _, ev in ipairs({ "Think", "RenderScene", "PreDrawSkyBox", "PostDrawSkyBox", "PreDrawOpaqueRenderables",
			"PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables", "PostDrawTranslucentRenderables" }) do
			hook.Remove(ev, "PB_LivePhases")
		end
		local wall = SysTime() - t0
		local out = { Frames = frames, FPS = frames / wall, AvgMs = frames > 0 and wall / frames * 1000 or 0, WorstMs = worst * 1000,
			ViewsPerFrame = frames > 0 and views / frames or 0, Focused = unfocused == 0, PhaseMs = {}, Cvars = {},
			FOV = LocalPlayer():GetFOV(), Ents = #ents.GetAll() }
		for k, v in pairs(acc) do out.PhaseMs[k] = frames > 0 and v / frames * 1000 or 0 end
		for _, n in ipairs(PHASE_CVARS) do
			local cv = GetConVar(n)
			out.Cvars[n] = cv and cv:GetString() or "n/a"
		end
		file.CreateDir("pb_live")
		file.Write("pb_live/cl_phases.json", util.TableToJSON(out, true))
		MsgN("[PB-live] frame phases written")
	end)
end, nil, "Live testing: split client frame time into logic, sky, world, opaque, translucent and after (data/pb_live/cl_phases.json).")
