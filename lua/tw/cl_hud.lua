-- Client HUD for watching and joining a war: scoreboard (supply, income, regions, kills per army), region ownership,
-- unit markers (pointed-at card), kill feed. What the factions think (banter, who treats you as an enemy) is opt-in:
-- tw_hud_intel. A faction hunting you gives no warning at all.
--
-- Cost rules: everything that is text or a colour is built at the rate the data arrives (1-2 Hz) or at a 0.5 s refresh,
-- never per frame; per frame only numbers go to surface.* (no Color/Vector/string creation). The only per-frame
-- allocations left are the engine's own return values: ToScreen() tables (capped at MAX_DRAWN markers + regions),
-- EyePos(). Everything is distance-culled and count-capped.

TW = TW or {}

-- Default is minimal: markers on the regions around you. Everything else is opt-in (TW Command > Tuning).
local CCV = TW.ClientCV -- the player's own settings (sh_config.lua ClientVar)
local HudVar, HudUnits, HudScores, HudFeed = CCV.Hud, CCV.HudUnits, CCV.HudScores, CCV.HudFeed
-- Faction intel (opt-in): the generals' radio banter (each line says what that general just decided) and which factions
-- treat you as an enemy and for how long. Off, a client sees nothing of a faction's internal decisions.
local HudIntel = CCV.HudIntel
TW.ClientBases = TW.ClientBases or {}

local surface, math, string, CurTime = surface, math, string, CurTime
local floor, min, max, sqrt, sin = math.floor, math.min, math.max, math.sqrt, math.sin

local WHITE, NEUTRAL = Color(255, 255, 255), Color(170, 170, 170)
local ALERT = { 255, 70, 50 }
local MAX_DRAWN, MAX_FEED = 48, 6
local UNIT_RANGE_SQR = 14000 * 14000

-- Fonts (rebuilt when the resolution changes) ------------------------------------------------------------------

-- tw_hud_scale (accessibility): every TW HUD font and the region markers are this many times their usual size.
local HudScale = CCV.HudScale
local function Scale() return math.Clamp(HudScale:GetFloat(), 0.75, 2) end
-- Text sizes are remembered (the HUD measures the same labels every frame): TextW[font][string] = width and
-- TextH[font] = height, emptied when the fonts are rebuilt and when TEXT_MAX widths are held (countdowns churn).
local TextW, TextH, TextN, TEXT_MAX = {}, {}, 0, 512
local function MakeFonts()
	local height, scale = ScrH(), Scale()
	TextW, TextH, TextN = {}, {}, 0
	-- Roboto and Roboto Condensed ship with GMod, the same faces as the menu (cl_style.lua).
	surface.CreateFont("TW_Small", { font = "Roboto", size = floor(max(12, floor(height / 78)) * scale), weight = 400, extended = true })
	surface.CreateFont("TW_Score", { font = "Roboto Condensed", size = floor(max(14, floor(height / 58)) * scale), weight = 400, extended = true })
	surface.CreateFont("TW_Caps", { font = "Roboto Condensed", size = floor(max(10, floor(height / 100)) * scale), weight = 600, extended = true })
	surface.CreateFont("TW_Big", { font = "Roboto Condensed", size = floor(max(22, floor(height / 36)) * scale), weight = 300, extended = true })
end
MakeFonts()
hook.Add("OnScreenSizeChanged", "TW_HudFonts", function() MakeFonts() end)
if cvars and cvars.AddChangeCallback then cvars.AddChangeCallback("tw_hud_scale", function() MakeFonts() end, "TW_HudFonts") end

--- Text with a 1 px shadow, colour as numbers (no Color object per call).
local function Text(text, x, y, red, green, blue, alpha)
	surface.SetTextColor(0, 0, 0, alpha * 0.8)
	surface.SetTextPos(x + 1, y + 1)
	surface.DrawText(text)
	surface.SetTextColor(red, green, blue, alpha)
	surface.SetTextPos(x, y)
	surface.DrawText(text)
end
-- A pane of projected glass (cl_holo.lua's look on the screen): dark see-through fill, faint scanlines, a thin line of
-- projector light along the top and corner brackets; solid black in high contrast. Seed gives it its own gentle hum.
local GLASS = { 8, 14, 18 }
local function Glass(x, y, w, h, alpha, seed)
	local holo = TW.Holo
	local light = holo and holo.LIGHT or { 170, 228, 255 }
	local a = alpha * (holo and holo.Flicker(seed or 1, CurTime(), holo.Calm()) or 1)
	if holo and holo.Contrast() then
		surface.SetDrawColor(0, 0, 0, 230 * alpha / 255)
		surface.DrawRect(x, y, w, h)
	else
		surface.SetDrawColor(GLASS[1], GLASS[2], GLASS[3], a * 0.6)
		surface.DrawRect(x, y, w, h)
		surface.SetDrawColor(light[1], light[2], light[3], a * 0.025)
		for line = y + 2, y + h - 2, 3 do surface.DrawRect(x, line, w, 1) end
	end
	surface.SetDrawColor(light[1], light[2], light[3], a * 0.55)
	surface.DrawRect(x, y, w, 1)
	local arm = floor(min(w, h) * 0.2)
	surface.SetDrawColor(light[1], light[2], light[3], a * 0.8)
	surface.DrawRect(x, y, arm, 2) surface.DrawRect(x, y, 2, arm)
	surface.DrawRect(x + w - arm, y + h - 2, arm, 2) surface.DrawRect(x + w - 2, y + h - arm, 2, arm)
	return light
end
--- Width of Str in Font; leaves Font selected (callers draw in it next).
local function Measure(font, text)
	surface.SetFont(font)
	local byFont = TextW[font]
	local width = byFont and byFont[text]
	if width then return width end
	if not byFont or TextN >= TEXT_MAX then
		if TextN >= TEXT_MAX then TextW, TextN = {}, 0 end
		byFont = {}
		TextW[font] = byFont
	end
	width = surface.GetTextSize(text)
	byFont[text], TextN = width, TextN + 1
	return width
end
--- Line height of Font.
local function Height(font)
	local lineHeight = TextH[font]
	if not lineHeight then lineHeight = draw.GetFontHeight(font) TextH[font] = lineHeight end
	return lineHeight
end

-- Received data (arrays reused between messages) ---------------------------------------------------------------

local ROLE_SHORT = { MBT = "MBT", LT = "LT", IFV = "IFV", SPG = "SPG", AA = "AA", Transport = "TRN", Logistics = "LOG" }
local RoleName = {}
for index, roleType in ipairs(TW.TypeOrder or {}) do RoleName[index] = ROLE_SHORT[roleType] or roleType end

local Bs = { N = 0, Ent = {}, Kills = {}, Lost = {}, Inc = {}, Plan = {}, Name = {}, Force = {}, Col = {}, Cells = {}, NameW = {}, NameColW = 0 }
-- E: the entity a marker follows while it is in this client's PVS (else X, Y, Z from the server, twice a second).
local Us = { N = 0, X = {}, Y = {}, Z = {}, E = {}, B = {}, HP = {}, Eng = {}, Label = {}, LabelW = {}, Draw = {}, NDraw = 0,
	Role = {}, Tac = {}, Count = {}, Word = {}, Vet = {}, Spot = {} }
local Feed = {}   -- { Exp, KText, KCol, VText, VCol, Count, W...}
local NameByEnt = {}
-- The war map (cl_warmap.lua) reads the same received arrays; nothing is copied.
TW.HudData = { Us = Us, Bs = Bs }

local function BaseName(entIdx)
	return NameByEnt[entIdx] or "?"
end

-- Colour-blind palette (tw_hud_colorblind 1): faction colours on the HUD come from the Okabe-Ito set, which stays apart
-- under red-green and blue-yellow colour blindness (the default palette puts red next to green). Each base keeps one
-- slot, by entity index among the TW bases (ranked once a second), so a side keeps its colour all game.
local ColorBlind = CCV.HudColorBlind
local CB_PALETTE = { Color(230, 159, 0), Color(86, 180, 233), Color(0, 158, 115), Color(240, 228, 66), Color(0, 114, 178),
	Color(213, 94, 0), Color(204, 121, 167), Color(200, 200, 200) }
local CbRank, CbAt = {}, -1
local function FactionColor(ent)
	if not (IsValid(ent) and ent.GetColorObj) then return NEUTRAL end
	if not ColorBlind:GetBool() then return ent:GetColorObj() end
	local now = CurTime()
	if now - CbAt > 1 or now < CbAt then
		CbAt = now
		table.Empty(CbRank)
		local pbBases = ents and ents.FindByClass and ents.FindByClass("tw_base") or {}
		table.sort(pbBases, function(first, second) return first:EntIndex() < second:EntIndex() end)
		for index, base in ipairs(pbBases) do CbRank[base] = index end
	end
	local rank = CbRank[ent] or 1
	return CB_PALETTE[(rank - 1) % #CB_PALETTE + 1]
end
TW.HudFactionColor = FactionColor

local function BaseColorByEnt(entIdx)
	return FactionColor(Entity(entIdx))
end

-- Units message -------------------------------------------------------------------------------------------------------

local Words, Order, D2 = {}, {}, {}
local function ByDist(first, second) return D2[first] < D2[second] end
-- The nearest MAX_DRAWN units are the only ones ever drawn (text only on the one pointed at). Chosen on each message
-- and again once the eye moved more than 300 u: the server sends the units only when they change (sv_net.lua hud_units).
local RESORT2, SortX, SortY, SortZ = 300 * 300, 0, 0, 0
local function SortNear(eye)
	SortX, SortY, SortZ = eye.x, eye.y, eye.z
	local count = Us.N
	for i = 1, count do
		D2[i] = (Us.X[i] - SortX) ^ 2 + (Us.Y[i] - SortY) ^ 2 + (Us.Z[i] - SortZ) ^ 2
		Order[i] = i
	end
	for i = count + 1, #Order do Order[i] = nil end
	table.sort(Order, ByDist)
	local drawCount = min(count, MAX_DRAWN)
	for i = 1, drawCount do Us.Draw[i] = Order[i] end
	Us.NDraw = drawCount
end

net.Receive(TW.Net.Units, function()
	local baseCount = net.ReadUInt(4)
	Bs.N = baseCount
	table.Empty(NameByEnt)
	for i = 1, baseCount do
		local idx = net.ReadUInt(MAX_EDICT_BITS)
		Bs.Ent[i], Bs.Kills[i], Bs.Lost[i], Bs.Inc[i] = idx, net.ReadUInt(12), net.ReadUInt(12), net.ReadUInt(12)
		Bs.Plan[i] = net.ReadString()
		local ent = Entity(idx)
		Bs.Name[i] = IsValid(ent) and ent.GetFactionName and ent:GetFactionName() or "?"
		NameByEnt[idx] = Bs.Name[i]
	end

	for i = 1, net.ReadUInt(6) do Words[i] = net.ReadString() end -- WORD_BITS in sv_net.lua

	local unitCount = net.ReadUInt(7)
	local tac = net.ReadBool()
	for i = 1, unitCount do
		Us.B[i] = net.ReadUInt(3) + 1
		Us.X[i], Us.Y[i], Us.Z[i] = net.ReadInt(16), net.ReadInt(16), net.ReadInt(16)
		local idx = net.ReadUInt(MAX_EDICT_BITS)
		Us.E[i] = idx > 0 and Entity(idx) or nil
		Us.HP[i] = net.ReadUInt(4) / 15
		local role = net.ReadUInt(3)
		Us.Eng[i] = net.ReadBool()
		local word = Words[net.ReadUInt(6)] or ""
		local count = net.ReadUInt(4)
		local vet = net.ReadUInt(2)
		local spotted = net.ReadBool()
		local tactic = tac and TW.Tactics[net.ReadUInt(5)]
		if tactic then tactic = TW.L("tactic." .. tactic:gsub(" ", "_"), tactic) end
		local name = role == 0 and TW.L("hud.infantry", "Infantry x%d", count) or (RoleName[role] or "?")
		if vet > 0 then name = (vet == 1 and TW.L("hud.veteran", "Veteran %s", name) or TW.L("hud.elite", "Elite %s", name)) end
		if tactic then name = name .. " [" .. tactic .. "]" end
		local label = word ~= "" and (name .. " - " .. word) or name
		Us.Label[i] = label
		Us.Role[i], Us.Tac[i], Us.Count[i], Us.Word[i], Us.Vet[i], Us.Spot[i] = role, tactic or false, count, word, vet, spotted
		Us.LabelW[i] = Measure("TW_Small", label)
	end
	Us.N = unitCount
	SortNear(EyePos())

	-- Hunt list: retired (owner: no warning when a faction hunts you). The server sends an empty list; it is still read
	-- so a client and server from different builds parse the message the same way.
	for _ = 1, net.ReadUInt(4) do
		net.ReadUInt(3) net.ReadUInt(6) net.ReadUInt(14) net.ReadInt(16) net.ReadInt(16) net.ReadInt(16)
	end
end)

-- Kill feed -------------------------------------------------------------------------------------------------------------

local function Side(kind, baseIdx, role, name, soldier, vehicle)
	-- Kind: 0 none/soldier(victim) etc., resolved by the caller's tables.
	local col = baseIdx ~= 0 and BaseColorByEnt(baseIdx) or WHITE
	if name ~= "" then return name, WHITE end
	if kind == soldier then return TW.L("hud.feed_soldier", "%s soldier", BaseName(baseIdx)), col end
	if kind == vehicle then return TW.L("hud.feed_vehicle", "%s %s", BaseName(baseIdx), RoleName[role] or TW.L("hud.feed_any_vehicle", "vehicle")), col end
	return TW.L("hud.feed_unknown", "something"), WHITE
end

net.Receive(TW.Net.Feed, function()
	local entryCount = net.ReadUInt(5)
	local now = CurTime()
	for _ = 1, entryCount do
		local vk, vb, vr = net.ReadUInt(2), net.ReadUInt(MAX_EDICT_BITS), net.ReadUInt(3)
		local kk, kb, kr = net.ReadUInt(2), net.ReadUInt(MAX_EDICT_BITS), net.ReadUInt(3)
		local count, victimName, killerName = net.ReadUInt(5), net.ReadString(), net.ReadString()
		local vText, vCol, kText, kCol
		-- victim kinds: 0 soldier, 1 vehicle, 2 player. killer kinds: 1 soldier, 2 vehicle, 3 player.
		if vk == 2 then vText, vCol = victimName, WHITE else vText, vCol = Side(vk == 0 and 1 or 2, vb, vr, "", 1, 2) end
		if kk == 3 then kText, kCol = killerName, WHITE elseif kk == 0 then kText, kCol = "", WHITE else kText, kCol = Side(kk, kb, kr, "", 1, 2) end
		local entry = { Exp = now + 8, KText = kText, KCol = kCol, VText = vText, VCol = vCol, Mid = kText ~= "" and "  >  " or "" }
		entry.VText = count > 1 and (vText .. " x" .. count) or vText
		entry.KW, entry.MW, entry.VW = Measure("TW_Small", entry.KText), Measure("TW_Small", entry.Mid), Measure("TW_Small", entry.VText)
		table.insert(Feed, 1, entry)
		for i = #Feed, MAX_FEED + 1, -1 do Feed[i] = nil end
	end
end)

-- Radio feed: the generals' banter (sv_banter.lua), bottom centre, a few lines that fade; kept out of the chat box.
-- Each line is also printed to the console for history.
local Radio = {} -- { Exp, Base, Who, Text }
local RADIO_LIFE, RADIO_FADE, MAX_RADIO = 7, 1, 3

net.Receive(TW.Net.Say, function()
	local idx, who, text = net.ReadUInt(MAX_EDICT_BITS), net.ReadString(), net.ReadString()
	table.insert(Radio, 1, { Exp = CurTime() + RADIO_LIFE, Base = idx, Who = who .. ": ", Text = text })
	for i = #Radio, MAX_RADIO + 1, -1 do Radio[i] = nil end
	TW.MsgC(Color(200, 200, 200), "[TW radio] " .. who .. ": " .. text .. "\n")
end)

net.Receive(TW.Net.Note, function()
	local message, col, broadcast = net.ReadString(), net.ReadColor(false), net.ReadBool()
	-- Nothing TW says reaches the chat unless asked for (tw_chat_news, a debug aid): the console keeps it, and no
	-- "[TW]" tone ever reaches a player.
	if not (CCV.ChatNews and CCV.ChatNews:GetBool() and CCV.Hud:GetBool()) then
		TW.MsgC(col, "[TW] ", WHITE, message, "\n")
		return
	end
	chat.AddText(col, message)
end)

-- Refresh (0.5 s): everything that reads entities or builds strings -------------------------------------------------

local NextRefresh = 0

local COLS = { TW.L("hud.col_supply", "SUPPLY"), TW.L("hud.col_income", "/MIN"), TW.L("hud.col_vehicles", "VEH"),
	TW.L("hud.col_map", "MAP"), TW.L("hud.col_kills", "K / L") }

local function Refresh(now)
	NextRefresh = now + 0.5

	-- Bases: name, colour and a pre-built stats line.
	local pw = 0
	for i = 1, Bs.N do
		local ent = Entity(Bs.Ent[i])
		if IsValid(ent) and ent.GetFactionName then
			local force = ent.GetNW2String and ent:GetNW2String("TW_Force", "") or "" -- its force, read from its vehicles (sh_doctrine.lua)
			Bs.Name[i], Bs.Force[i], Bs.Col[i] = ent:GetFactionName(), force, FactionColor(ent)
			NameByEnt[Bs.Ent[i]] = ent:GetFactionName()
			local mapPct = ent.GetNW2Int and ent:GetNW2Int("TW_MapPct", 0) or 0 -- its share of the map's worth (sv_sectors.lua)
			local cells = Bs.Cells[i] or {}
			Bs.Cells[i] = cells
			cells[1], cells[2] = tostring(floor(tonumber(ent:GetPoints()) or 0)), "+" .. floor(Bs.Inc[i] or 0)
			cells[3] = ent:GetUnitCount() .. "/" .. (ent.GetCapNow and ent:GetCapNow() or ent:GetMaxUnits())
			cells[4], cells[5] = mapPct .. "%", Bs.Kills[i] .. " / " .. Bs.Lost[i]
		else
			Bs.Col[i], Bs.Cells[i], Bs.Force[i] = NEUTRAL, nil, ""
		end
		Bs.NameW[i] = Measure("TW_Score", Bs.Name[i] or "")
		pw = max(pw, Bs.NameW[i] + (Bs.Force[i] ~= "" and Measure("TW_Small", Bs.Force[i]) + 10 or 0))
	end
	Bs.NameColW = pw
end

hook.Remove("PostDrawTranslucentRenderables", "TW_RegionRings") -- the ground rings are gone: a reload drops the old hook

-- Screen drawing ---------------------------------------------------------------------------------------------------------

local ScreenPos = Vector()

-- The status board, top left: one row per side (colour, name, force, then supply, income, vehicles, map share and
-- kills / losses in columns). Returns its bottom edge.
local ColW, ColRight = {}, {}
local BOARD_LINE = Color(170, 228, 255, 22)
local function DrawScores()
	local s = Scale()
	local x, y, pad = 14, 14, floor(10 * s)
	local rowH, headH, gap = floor(26 * s), floor(20 * s), floor(14 * s)
	-- Each column is as wide as its widest cell, so "38%" never runs into "11 / 5".
	local colW, colsW = ColW, 0
	for c = 1, #COLS do
		local w = Measure("TW_Caps", COLS[c])
		for i = 1, Bs.N do w = max(w, Measure("TW_Score", Bs.Cells[i] and Bs.Cells[i][c] or "")) end
		colW[c] = w + gap
		colsW = colsW + colW[c]
	end
	local width = pad * 2 + floor(8 * s) + Bs.NameColW + pad + colsW
	local colRight = ColRight
	local edge = x + width - pad
	for c = #COLS, 1, -1 do colRight[c] = edge edge = edge - colW[c] end
	local height = headH + Bs.N * rowH + pad
	local light = Glass(x, y, width, height, 255, 11)
	surface.SetFont("TW_Caps")
	for c = 1, #COLS do
		local label = COLS[c]
		Text(label, colRight[c] - Measure("TW_Caps", label), y + floor(6 * s), light[1] * 0.75, light[2] * 0.75, light[3] * 0.8, 255)
	end
	surface.SetDrawColor(BOARD_LINE.r, BOARD_LINE.g, BOARD_LINE.b, BOARD_LINE.a)
	surface.DrawRect(x + pad, y + headH, width - pad * 2, 1)
	local scoreH, smallH = Height("TW_Score"), Height("TW_Small")
	for i = 1, Bs.N do
		local color = Bs.Col[i] or NEUTRAL
		local rowY = y + headH + (i - 1) * rowH
		surface.SetDrawColor(color.r, color.g, color.b, 255)
		surface.DrawRect(x + pad, rowY + floor(5 * s), floor(3 * s), rowH - floor(10 * s))
		local nameX = x + pad + floor(10 * s)
		surface.SetFont("TW_Score")
		Text(Bs.Name[i] or "?", nameX, rowY + (rowH - scoreH) / 2, 225, 240, 250, 255)
		if Bs.Force[i] and Bs.Force[i] ~= "" then
			surface.SetFont("TW_Small")
			Text(Bs.Force[i], nameX + (Bs.NameW[i] or 0) + floor(8 * s), rowY + (rowH - smallH) / 2 + 1, 130, 138, 146, 255)
		end
		local cells = Bs.Cells[i]
		if cells then
			surface.SetFont("TW_Score")
			for c = 1, #COLS do
				local cell = cells[c] or ""
				local dim = c == 2
				Text(cell, colRight[c] - Measure("TW_Score", cell), rowY + (rowH - scoreH) / 2, dim and 130 or 215, dim and 170 or 235, dim and 190 or 248, 255)
			end
		end
		if i < Bs.N then
			surface.SetDrawColor(BOARD_LINE.r, BOARD_LINE.g, BOARD_LINE.b, BOARD_LINE.a)
			surface.DrawRect(x + pad, rowY + rowH, width - pad * 2, 1)
		end
	end
	return y + height
end

-- Where a marker is now: its entity while the client has it (live), else the server's last position.
local function MarkerAt(i)
	local ent = Us.E[i]
	if ent and IsValid(ent) and not ent:IsDormant() then
		local pos = ent:GetPos()
		return pos.x, pos.y, pos.z
	end
	return Us.X[i], Us.Y[i], Us.Z[i]
end

-- The marker nearest the crosshair (within AIM_PX) gets an info card: side, type and tactic, orders, health, distance.
local AIM_PX = 40
local CARD_BG, CARD_LINE = Color(10, 8, 4, 235), Color(255, 208, 64)
local function DrawCard(i, x, y, d2)
	local color = Bs.Col[Us.B[i]] or NEUTRAL
	local hp = floor(Us.HP[i] * 100 + 0.5)
	local titleLine = string.upper(Bs.Name[Us.B[i]] or "?")
	local subLine = Us.Label[i]
	local stateLine = TW.L("hud.card_state", "Health %d%%  -  %s", hp, Us.Eng[i] and TW.L("hud.card_engaging", "engaging") or TW.L("hud.card_calm", "no contact"))
	local distLine = TW.L("hud.card_dist", "%d m away", floor(math.sqrt(d2) * 0.0254))
	local cardW = max(Measure("TW_Small", titleLine), Us.LabelW[i], Measure("TW_Small", stateLine), Measure("TW_Small", distLine)) + 20
	local lineH = Height("TW_Small")
	local cardH = lineH * 4 + 18
	local cx, cy = x + 18, y - cardH * 0.5
	surface.SetDrawColor(CARD_BG.r, CARD_BG.g, CARD_BG.b, CARD_BG.a)
	surface.DrawRect(cx, cy, cardW, cardH)
	surface.SetDrawColor(color.r, color.g, color.b, 255)
	surface.DrawRect(cx, cy, 3, cardH)
	surface.SetDrawColor(CARD_LINE.r, CARD_LINE.g, CARD_LINE.b, 120)
	surface.DrawOutlinedRect(cx, cy, cardW, cardH)
	Text(titleLine, cx + 10, cy + 6, color.r, color.g, color.b, 255)
	Text(subLine, cx + 10, cy + 6 + lineH, 235, 240, 245, 255)
	Text(stateLine, cx + 10, cy + 8 + lineH * 2, hp > 50 and 170 or 255, hp > 50 and 220 or 210, hp > 50 and 235 or 80, 255)
	Text(distLine, cx + 10, cy + 8 + lineH * 3, 150, 165, 180, 255)
end

local function DrawUnits()
	local eye = EyePos()
	local ex, ey, ez = eye.x, eye.y, eye.z
	if (ex - SortX) ^ 2 + (ey - SortY) ^ 2 + (ez - SortZ) ^ 2 > RESORT2 then SortNear(eye) end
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
			local screen = ScreenPos:ToScreen()
			if screen.visible then
				local color = Bs.Col[Us.B[i]] or NEUTRAL
				local x, y = screen.x, screen.y
				surface.SetDrawColor(0, 0, 0, 220)
				surface.DrawRect(x - 8, y - 8, 16, 16)
				surface.SetDrawColor(color.r, color.g, color.b, 255)
				surface.DrawRect(x - 6, y - 6, 12, 12)
				local vet = Us.Vet[i] or 0
				if vet > 0 then -- veteran crew: a gold bar per tier above the marker
					surface.SetDrawColor(255, 200, 60, 255)
					for v = 1, vet do surface.DrawRect(x - 6, y - 10 - v * 4, 12, 2) end
				end
				if Us.Spot[i] then -- spotted by a player: an orange frame around the marker
					surface.SetDrawColor(255, 150, 60, 255)
					surface.DrawOutlinedRect(x - 11, y - 11, 22, 22, 2)
				end
				surface.SetDrawColor(0, 0, 0, 160)
				surface.DrawRect(x - 10, y + 10, 20, 3)
				local hp = Us.HP[i]
				if hp > 0.5 then surface.SetDrawColor(color.r, color.g, color.b, 255) else surface.SetDrawColor(255, 220, 60, 255) end
				surface.DrawRect(x - 10, y + 10, 20 * hp, 3)
				-- No text near units on its own: pointing at a marker shows its card (DrawCard).
				if Us.Eng[i] then
					surface.SetFont("TW_Score")
					Text("!", x + 11, y - 10, 255, 220, 60, 255)
				end
				local ax, ay = x - mx, y - my
				local aimDistSqr = ax * ax + ay * ay
				if aimDistSqr < pickD then pick, pickD, pickX, pickY, pickD2 = i, aimDistSqr, x, y, d2 end
			end
		end
	end
	if pick then DrawCard(pick, pickX, pickY, pickD2) end
end

-- Top right, where a kill feed is looked for; the toolgun's panel owns the top left (the game's own feed, also top
-- right, never lists TW soldiers). Glass panes, a strip in the killer's side colour.
local function DrawFeed(now)
	for i = #Feed, 1, -1 do if now > Feed[i].Exp then table.remove(Feed, i) end end
	local right, y, lh = ScrW() - 16, floor(ScrH() * 0.12), Height("TW_Small") + 10
	surface.SetFont("TW_Small")
	for i = 1, #Feed do
		local entry = Feed[i]
		local alpha = min(255, (entry.Exp - now) * 255)
		local total = entry.KW + entry.MW + entry.VW
		local x = right - total - 22
		Glass(x, y - 5, total + 22, lh, alpha, 20 + i)
		local strip = entry.KText ~= "" and entry.KCol or entry.VCol
		surface.SetDrawColor(strip.r, strip.g, strip.b, alpha)
		surface.DrawRect(x + 3, y - 1, 3, lh - 8)
		x = x + 13
		surface.SetFont("TW_Small")
		Text(entry.KText, x, y, entry.KCol.r, entry.KCol.g, entry.KCol.b, alpha)
		Text(entry.Mid, x + entry.KW, y, 200, 200, 200, alpha)
		Text(entry.VText, x + entry.KW + entry.MW, y, entry.VCol.r, entry.VCol.g, entry.VCol.b, alpha)
		y = y + lh + 4
	end
end

local function DrawRadio(now)
	for i = #Radio, 1, -1 do if now > Radio[i].Exp then table.remove(Radio, i) end end
	local count = #Radio
	if count == 0 then return end
	local w, h = ScrW(), ScrH()
	local lh = Height("TW_Small") + 6
	local y = floor(h * 0.80)
	for i = 1, count do
		local entry = Radio[i]
		local alpha = min(255, (entry.Exp - now) / RADIO_FADE * 255)
		local ww, tw = Measure("TW_Small", entry.Who), Measure("TW_Small", entry.Text)
		local x = floor((w - ww - tw) / 2)
		Glass(x - 8, y - 3, ww + tw + 16, lh, alpha * 0.8, 40 + i)
		local base = Entity(entry.Base)
		local col = IsValid(base) and FactionColor(base) or WHITE
		surface.SetFont("TW_Small")
		Text(entry.Who, x, y, col.r, col.g, col.b, alpha)
		Text(entry.Text, x + ww, y, 235, 235, 235, alpha)
		y = y - lh
	end
end

-- The round clock (sv_campaign.lua RoundTick): the side holding most of the map and how long until it wins the day.
local RoundLabel, RoundLabelAt = "", 0
local function DrawRound(now)
	local roundEnd = GetGlobal2Float("TW_RoundAt", 0)
	if roundEnd <= 0 then return end
	local side = GetGlobal2Entity("TW_RoundSide", NULL)
	if not IsValid(side) then return end
	if now >= RoundLabelAt then
		RoundLabelAt = now + 0.25
		local left = max(0, roundEnd - now)
		RoundLabel = TW.L("hud.round", "%s wins the day in %d:%02d", side.GetFactionName and side:GetFactionName() or "?", floor(left / 60), floor(left % 60))
	end
	local color = FactionColor(side)
	local tw = Measure("TW_Score", RoundLabel)
	local x, y = floor((ScrW() - tw) / 2), 12
	surface.SetDrawColor(0, 0, 0, 170)
	surface.DrawRect(x - 10, y - 4, tw + 20, Height("TW_Score") + 8)
	Text(RoundLabel, x, y, color.r, color.g, color.b, 255)
end

-- Opt-in (tw_chat_titles 1): chat lines from players with a career carry their title, as the default line would read
-- otherwise. This replaces the line, so it is off unless the player asks: other chat addons then see every message.
local GOLD, DEAD_RED, TEAM_GREEN = Color(255, 200, 60), Color(255, 30, 40), Color(30, 160, 40)
hook.Add("OnPlayerChat", "TW_Title", function(ply, text, isTeam, dead)
	if not (CCV.ChatTitles:GetBool() and HudVar:GetBool() and IsValid(ply) and ply.GetNW2String) then return end
	local title = ply:GetNW2String("TW_Title", "")
	if title == "" then return end
	local parts = {}
	if dead then parts[#parts + 1] = DEAD_RED parts[#parts + 1] = "*DEAD* " end
	if isTeam then parts[#parts + 1] = TEAM_GREEN parts[#parts + 1] = "(TEAM) " end
	parts[#parts + 1] = GOLD
	parts[#parts + 1] = "[" .. title .. "] "
	parts[#parts + 1] = team.GetColor(ply:Team())
	parts[#parts + 1] = ply:Nick()
	parts[#parts + 1] = color_white
	parts[#parts + 1] = ": " .. text
	chat.AddText(unpack(parts))
	return true
end)

-- The base alarm (sv_strike.lua S.Defend, NW2 TW_Alarm = until): a blinking red banner under the round clock.
local function DrawAlarm(now)
	local lp = LocalPlayer()
	if not IsValid(lp) or now >= lp:GetNW2Float("TW_Alarm", 0) or now * 2 % 1 > 0.65 then return end
	local label = TW.L("hud.alarm", "BASE UNDER ATTACK")
	local tw = Measure("TW_Score", label)
	local x, y = floor((ScrW() - tw) / 2), 48
	surface.SetDrawColor(0, 0, 0, 190)
	surface.DrawRect(x - 10, y - 4, tw + 20, Height("TW_Score") + 8)
	Text(label, x, y, 255, 80, 60, 255)
end

hook.Add("HUDPaint", "TW_Hud", function()
	if not HudVar:GetBool() then return end
	local now = CurTime()
	if now >= NextRefresh then Refresh(now) end

	-- Nothing is forced flat onto the screen: the board shows while the scoreboard key is held (and steps aside for the
	-- toolgun's own panel); the feed, radio, clock, alarm and notices need tw_hud_screen_text 1 (background-job pop-ups
	-- also show with tw_task_popups 1).
	local lp = LocalPlayer()
	local weapon = IsValid(lp) and lp:GetActiveWeapon()
	local scores = HudScores:GetBool() and Bs.N > 0 and IsValid(lp) and lp:KeyDown(IN_SCORE) and not (IsValid(weapon) and weapon:GetClass() == "gmod_tool")
	if scores then DrawScores() end
	local screen = CCV.HudScreen and CCV.HudScreen:GetBool()
	if screen then DrawRound(now) DrawAlarm(now) end
	local holo = TW.Holo
	if holo and holo.NoticeTick then holo.NoticeTick(now) end
	if holo and holo.Notices then holo.Notices(now, not screen) end
	if HudUnits:GetBool() then DrawUnits() end
	if screen and HudFeed:GetBool() then DrawFeed(now) end
	if screen and HudIntel:GetBool() then DrawRadio(now) end
end)
