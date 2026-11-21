-- Client HUD for watching and joining a war: scoreboard (supply, income, zones, kills per army), zone ownership,
-- unit labels (class and current order), kill feed, and a "you are being hunted" warning.
--
-- Cost rules: everything that is text or a colour is built at the rate the data arrives (1-2 Hz) or at a 0.5 s refresh,
-- never per frame; per frame only numbers go to surface.* (no Color/Vector/string creation). The only per-frame
-- allocations left are the engine's own return values: ToScreen() tables (capped at MAX_DRAWN markers + zones),
-- EyePos() and, while hunted, EyeAngles(). Everything is distance-culled and count-capped.

PB = PB or {}

-- Default is minimal: zone markers and the "you are hunted" warning. Everything else is opt-in (PB Command > Tuning).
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
-- E: the entity a marker follows while it is in this client's PVS (else X, Y, Z from the server, twice a second).
local Us = { N = 0, X = {}, Y = {}, Z = {}, E = {}, B = {}, HP = {}, Eng = {}, Label = {}, LabelW = {}, Draw = {}, NDraw = 0 }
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
		local idx = net.ReadUInt(MAX_EDICT_BITS)
		Us.E[i] = idx > 0 and Entity(idx) or nil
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

-- Where a marker is now: its entity while the client has it (live), else the server's last position.
local function MarkerAt(i)
	local e = Us.E[i]
	if e and IsValid(e) and not e:IsDormant() then
		local p = e:GetPos()
		return p.x, p.y, p.z
	end
	return Us.X[i], Us.Y[i], Us.Z[i]
end

-- The marker nearest the crosshair (within AIM_PX) gets an info card: side, type and tactic, orders, health, distance.
local AIM_PX = 40
local CARD_BG, CARD_LINE = Color(8, 12, 18, 225), Color(0, 208, 255)
local function DrawCard(i, x, y, d2)
	local c = Bs.Col[Us.B[i]] or NEUTRAL
	local hp = floor(Us.HP[i] * 100 + 0.5)
	local l1 = string.upper(Bs.Name[Us.B[i]] or "?")
	local l2 = Us.Label[i]
	local l3 = PB.L("hud.card_state", "Health %d%%  -  %s", hp, Us.Eng[i] and PB.L("hud.card_engaging", "engaging") or PB.L("hud.card_calm", "no contact"))
	local l4 = PB.L("hud.card_dist", "%d m away", floor(math.sqrt(d2) * 0.0254))
	surface.SetFont("PB_Small")
	local w = max(Measure("PB_Small", l1), Us.LabelW[i], Measure("PB_Small", l3), Measure("PB_Small", l4)) + 20
	local _, lh = surface.GetTextSize("M")
	local h = lh * 4 + 18
	local cx, cy = x + 18, y - h * 0.5
	surface.SetDrawColor(CARD_BG.r, CARD_BG.g, CARD_BG.b, CARD_BG.a)
	surface.DrawRect(cx, cy, w, h)
	surface.SetDrawColor(c.r, c.g, c.b, 255)
	surface.DrawRect(cx, cy, 3, h)
	surface.SetDrawColor(CARD_LINE.r, CARD_LINE.g, CARD_LINE.b, 120)
	surface.DrawOutlinedRect(cx, cy, w, h)
	Text(l1, cx + 10, cy + 6, c.r, c.g, c.b, 255)
	Text(l2, cx + 10, cy + 6 + lh, 235, 240, 245, 255)
	Text(l3, cx + 10, cy + 8 + lh * 2, hp > 50 and 170 or 255, hp > 50 and 220 or 210, hp > 50 and 235 or 80, 255)
	Text(l4, cx + 10, cy + 8 + lh * 3, 150, 165, 180, 255)
end

local function DrawUnits()
	local eye = EyePos()
	local ex, ey, ez = eye.x, eye.y, eye.z
	local mx, my = ScrW() * 0.5, ScrH() * 0.5
	local aimR = AIM_PX * HudScale:GetFloat()
	local pick, pickD, pickX, pickY, pickD2 = nil, aimR * aimR, 0, 0, 0
	for k = 1, Us.NDraw do
		local i = Us.Draw[k]
		local ux, uy, uz = MarkerAt(i)
		local dx, dy, dz = ux - ex, uy - ey, uz - ez
		local d2 = dx * dx + dy * dy + dz * dz
		if d2 < UNIT_RANGE_SQR then
			ScreenPos:SetUnpacked(ux, uy, uz + 150)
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
				local ax, ay = x - mx, y - my
				local a2 = ax * ax + ay * ay
				if a2 < pickD then pick, pickD, pickX, pickY, pickD2 = i, a2, x, y, d2 end
			end
		end
	end
	if pick then DrawCard(pick, pickX, pickY, pickD2) end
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
