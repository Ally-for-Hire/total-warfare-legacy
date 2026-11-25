-- Client HUD for watching and joining a war: scoreboard (supply, income, zones, kills per army), zone ownership,
-- unit markers (pointed-at card), kill feed. What the factions think (banter, who treats you as an enemy) is opt-in:
-- pb_hud_intel. A faction hunting you gives no warning at all.
--
-- Cost rules: everything that is text or a colour is built at the rate the data arrives (1-2 Hz) or at a 0.5 s refresh,
-- never per frame; per frame only numbers go to surface.* (no Color/Vector/string creation). The only per-frame
-- allocations left are the engine's own return values: ToScreen() tables (capped at MAX_DRAWN markers + zones),
-- EyePos(). Everything is distance-culled and count-capped.

PB = PB or {}

-- Default is minimal: zone markers. Everything else is opt-in (PB Command > Tuning).
local CCV = PB.ClientCV -- the player's own settings (sh_config.lua ClientVar)
local HudVar, HudUnits, HudScores, HudFeed = CCV.Hud, CCV.HudUnits, CCV.HudScores, CCV.HudFeed
-- Faction intel (opt-in): the generals' radio banter (each line says what that general just decided) and which factions
-- treat you as an enemy and for how long. Off, a client sees nothing of a faction's internal decisions.
local HudIntel, HudRings = CCV.HudIntel, CCV.HudRings
-- Whether the game window has focus, for the lag governor (sv_governor.lua): a tabbed-out singleplayer or listen host
-- throttles its frames and the server ticks inside them, so its slow ticks are not load. The server reads the host's
-- value only, and on a dedicated server nothing is reported at all.
if not game.IsDedicated() then
	local FocusVar = CreateClientConVar("pb_live_focus", "1", false, true, "Internal: 1 while the game window has focus.")
	timer.Create("PB_LiveFocus", 1, 0, function()
		local f = system.HasFocus() and "1" or "0"
		if FocusVar:GetString() ~= f then RunConsoleCommand("pb_live_focus", f) end
	end)
end

PB.ClientZones = PB.ClientZones or {}
PB.ClientBases = PB.ClientBases or {}

local surface, math, string, CurTime = surface, math, string, CurTime
local floor, min, max, sqrt, sin = math.floor, math.min, math.max, math.sqrt, math.sin

local WHITE, NEUTRAL = Color(255, 255, 255), Color(170, 170, 170)
local ALERT = { 255, 70, 50 }
local MAX_DRAWN, MAX_FEED = 48, 6
local UNIT_RANGE_SQR = 14000 * 14000

-- Fonts (rebuilt when the resolution changes) ------------------------------------------------------------------

-- pb_hud_scale (accessibility): every PB HUD font and the zone markers are this many times their usual size.
local HudScale = CCV.HudScale
local function Scale() return math.Clamp(HudScale:GetFloat(), 0.75, 2) end
-- Text sizes are remembered (the HUD measures the same labels every frame): TextW[font][string] = width and
-- TextH[font] = height, emptied when the fonts are rebuilt and when TEXT_MAX widths are held (countdowns churn).
local TextW, TextH, TextN, TEXT_MAX = {}, {}, 0, 512
local function MakeFonts()
	local height, scale = ScrH(), Scale()
	TextW, TextH, TextN = {}, {}, 0
	surface.CreateFont("PB_Small", { font = "Tahoma", size = floor(max(12, floor(height / 80)) * scale), weight = 600, extended = true })
	surface.CreateFont("PB_Score", { font = "Tahoma", size = floor(max(14, floor(height / 62)) * scale), weight = 800, extended = true })
	surface.CreateFont("PB_Big", { font = "Tahoma", size = floor(max(22, floor(height / 36)) * scale), weight = 900, extended = true })
end
MakeFonts()
hook.Add("OnScreenSizeChanged", "PB_HudFonts", function() MakeFonts() end)
if cvars and cvars.AddChangeCallback then cvars.AddChangeCallback("pb_hud_scale", function() MakeFonts() end, "PB_HudFonts") end

--- Text with a 1 px shadow, colour as numbers (no Color object per call).
local function Text(text, x, y, red, green, blue, alpha)
	surface.SetTextColor(0, 0, 0, alpha * 0.8)
	surface.SetTextPos(x + 1, y + 1)
	surface.DrawText(text)
	surface.SetTextColor(red, green, blue, alpha)
	surface.SetTextPos(x, y)
	surface.DrawText(text)
end
local ZonesWord = PB.L("hud.zones", "Zones") -- drawn every frame: looked up once
local HotWord = PB.L("hud.hot", "HOT")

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

local ROLE_SHORT = { MBT = "MBT", LT = "LT", IFV = "IFV", SPG = "SPG", AA = "AA", Transport = "TRN" }
local RoleName = {}
for index, roleType in ipairs(PB.TypeOrder or {}) do RoleName[index] = ROLE_SHORT[roleType] or roleType end

local Bs = { N = 0, Ent = {}, Kills = {}, Lost = {}, Inc = {}, Plan = {}, Name = {}, Col = {}, Row = {}, NameW = {}, PanelW = 0 }
-- E: the entity a marker follows while it is in this client's PVS (else X, Y, Z from the server, twice a second).
local Us = { N = 0, X = {}, Y = {}, Z = {}, E = {}, B = {}, HP = {}, Eng = {}, Label = {}, LabelW = {}, Draw = {}, NDraw = 0,
	Role = {}, Tac = {}, Count = {}, Word = {}, Vet = {}, Spot = {} }
local Feed = {}   -- { Exp, KText, KCol, VText, VCol, Count, W...}
local ZoneList, Zs = {}, { N = 0, X = {}, Y = {}, Z = {}, Name = {}, Col = {}, Rad = {}, Prog = {}, Cont = {}, CapCol = {}, Label = {}, LabelW = {}, Init = {}, Hot = {} }
local NameByEnt = {}
-- The war map (cl_warmap.lua) reads the same received arrays; nothing is copied.
PB.HudData = { Us = Us, Bs = Bs }

local function BaseName(entIdx)
	return NameByEnt[entIdx] or "?"
end

-- Colour-blind palette (pb_hud_colorblind 1): faction colours on the HUD come from the Okabe-Ito set, which stays apart
-- under red-green and blue-yellow colour blindness (the default palette puts red next to green). Each base keeps one
-- slot, by entity index among the PB bases (ranked once a second), so a side keeps its colour all game.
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
		local pbBases = ents and ents.FindByClass and ents.FindByClass("pb_base") or {}
		table.sort(pbBases, function(first, second) return first:EntIndex() < second:EntIndex() end)
		for index, base in ipairs(pbBases) do CbRank[base] = index end
	end
	local rank = CbRank[ent] or 1
	return CB_PALETTE[(rank - 1) % #CB_PALETTE + 1]
end
PB.HudFactionColor = FactionColor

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

net.Receive(PB.Net.Units, function()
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
		local tactic = tac and PB.Tactics[net.ReadUInt(5)]
		if tactic then tactic = PB.L("tactic." .. tactic:gsub(" ", "_"), tactic) end
		local name = role == 0 and PB.L("hud.infantry", "Infantry x%d", count) or (RoleName[role] or "?")
		if vet > 0 then name = (vet == 1 and PB.L("hud.veteran", "Veteran %s", name) or PB.L("hud.elite", "Elite %s", name)) end
		if tactic then name = name .. " [" .. tactic .. "]" end
		local label = word ~= "" and (name .. " - " .. word) or name
		Us.Label[i] = label
		Us.Role[i], Us.Tac[i], Us.Count[i], Us.Word[i], Us.Vet[i], Us.Spot[i] = role, tactic or false, count, word, vet, spotted
		Us.LabelW[i] = Measure("PB_Small", label)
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
	if kind == soldier then return PB.L("hud.feed_soldier", "%s soldier", BaseName(baseIdx)), col end
	if kind == vehicle then return PB.L("hud.feed_vehicle", "%s %s", BaseName(baseIdx), RoleName[role] or PB.L("hud.feed_any_vehicle", "vehicle")), col end
	return PB.L("hud.feed_unknown", "something"), WHITE
end

net.Receive(PB.Net.Feed, function()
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
		entry.KW, entry.MW, entry.VW = Measure("PB_Small", entry.KText), Measure("PB_Small", entry.Mid), Measure("PB_Small", entry.VText)
		table.insert(Feed, 1, entry)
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
	local message, col, broadcast = net.ReadString(), net.ReadColor(false), net.ReadBool()
	if broadcast and not CCV.Hud:GetBool() then return end -- PB HUD off: no war news; lines for this player alone still show
	chat.AddText(col, "[PB] ", WHITE, message)
end)

-- Refresh (0.5 s): everything that reads entities or builds strings -------------------------------------------------

local NextRefresh = 0

local function ByName(first, second) return first:GetZoneName() < second:GetZoneName() end

local function Refresh(now)
	NextRefresh = now + 0.5

	-- Bases: name, colour and a pre-built stats line.
	local pw = 0
	for i = 1, Bs.N do
		local ent = Entity(Bs.Ent[i])
		if IsValid(ent) and ent.GetFactionName then
			Bs.Name[i], Bs.Col[i] = ent:GetFactionName(), FactionColor(ent)
			NameByEnt[Bs.Ent[i]] = Bs.Name[i]
			local plan = Bs.Plan[i] ~= "" and ("   " .. Bs.Plan[i]) or ""
			Bs.Row[i] = PB.L("hud.score_row", "Supply %d (+%d/min)   Vehicles %d/%d   Zones %d   Kills %d  Lost %d%s",
				ent:GetPoints(), Bs.Inc[i], ent:GetUnitCount(), ent.GetCapNow and ent:GetCapNow() or ent:GetMaxUnits(), ent:GetZonesHeld(), Bs.Kills[i], Bs.Lost[i], plan)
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
	for zone in pairs(PB.ClientZones) do if IsValid(zone) then items[#items + 1] = zone end end
	table.sort(items, ByName)
	local eye = EyePos()
	for i, zone in ipairs(items) do
		local pos = zone:GetPos()
		local owner, cap = zone:GetOwnerBase(), zone:GetCapBase()
		Zs.X[i], Zs.Y[i], Zs.Z[i] = pos.x, pos.y, pos.z
		Zs.Name[i], Zs.Rad[i], Zs.Prog[i], Zs.Cont[i] = zone:GetZoneName(), zone:GetRadius(), zone:GetProgress(), zone:GetContested()
		Zs.Col[i] = FactionColor(owner)
		Zs.CapCol[i] = FactionColor(cap)
		Zs.Init[i] = string.sub(Zs.Name[i], 1, 1)
		Zs.Hot[i] = zone.GetHot and zone:GetHot() or false
		local label = string.format(Zs.Hot[i] and "%s  " .. HotWord .. "  %dm" or "%s  %dm", Zs.Name[i], floor(eye:Distance(pos) * 0.0254))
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
			local radius, color = Zs.Rad[i], Zs.Col[i]
			RingPos:SetUnpacked(Zs.X[i], Zs.Y[i], Zs.Z[i] + 6)
			cam.Start3D2D(RingPos, RingAng, 1)
				surface.DrawCircle(0, 0, radius, color.r, color.g, color.b, 200)
				if d2 < 2500 * 2500 then surface.DrawCircle(0, 0, radius - 4, color.r, color.g, color.b, 120) end
				local progress = Zs.Prog[i]
				if progress > 0 and progress < 1 then
					local capColor = Zs.CapCol[i]
					surface.DrawCircle(0, 0, radius * progress, capColor.r, capColor.g, capColor.b, 180)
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
		local color = Bs.Col[i] or NEUTRAL
		local rowY = y + (i - 1) * 24
		surface.SetDrawColor(color.r, color.g, color.b, 255)
		surface.DrawRect(x, rowY + 2, 8, 18)
		surface.SetFont("PB_Score")
		Text(Bs.Name[i] or "?", x + 14, rowY + 1, color.r, color.g, color.b, 255)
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
		local color = Zs.Col[i]
		local bx = sx + (i - 1) * 20
		if Zs.Cont[i] and blink then surface.SetDrawColor(255, 220, 60, 255) else surface.SetDrawColor(0, 0, 0, 200) end
		surface.DrawRect(bx - 1, rowY + 3, 18, 18)
		surface.SetDrawColor(color.r, color.g, color.b, 255)
		surface.DrawRect(bx, rowY + 4, 16, 16)
		local progress = Zs.Prog[i]
		if progress > 0 and progress < 1 then
			local capColor = Zs.CapCol[i]
			surface.SetDrawColor(capColor.r, capColor.g, capColor.b, 255)
			surface.DrawRect(bx, rowY + 18, 16 * progress, 2)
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
		local screen = ScreenPos:ToScreen()
		if screen.visible then
			local dx, dy, dz = Zs.X[i] - ex, Zs.Y[i] - ey, Zs.Z[i] + 140 - ez
			local dist = sqrt(dx * dx + dy * dy + dz * dz)
			local color = (Zs.Cont[i] and blink) and nil or Zs.Col[i]
			local size = max(18, min(34, 34 - dist / 600)) * Scale()
			if Zs.Hot[i] then -- the war'screen hot zone: an orange frame
				surface.SetDrawColor(255, 150, 60, 255)
				surface.DrawRect(screen.x - size / 2 - 3, screen.y - size / 2 - 3, size + 6, size + 6)
			end
			surface.SetDrawColor(0, 0, 0, 200)
			surface.DrawRect(screen.x - size / 2, screen.y - size / 2, size, size)
			if color then surface.SetDrawColor(color.r, color.g, color.b, 255) else surface.SetDrawColor(255, 220, 60, 255) end
			surface.DrawRect(screen.x - size / 2 + 2, screen.y - size / 2 + 2, size - 4, size - 4)
			local iw, ih = Measure("PB_Score", Zs.Init[i]), Height("PB_Score")
			Text(Zs.Init[i], screen.x - iw / 2, screen.y - ih / 2, 0, 0, 0, 255)
			local progress = Zs.Prog[i]
			if progress > 0 and progress < 1 then
				local capColor = Zs.CapCol[i]
				surface.SetDrawColor(0, 0, 0, 160)
				surface.DrawRect(screen.x - 20, screen.y + size / 2 + 3, 40, 4)
				surface.SetDrawColor(capColor.r, capColor.g, capColor.b, 255)
				surface.DrawRect(screen.x - 20, screen.y + size / 2 + 3, 40 * progress, 4)
			end
			if dist < 6000 then
				surface.SetFont("PB_Small")
				Text(Zs.Label[i], screen.x - Zs.LabelW[i] / 2, screen.y + size / 2 + 9, 255, 255, 255, 255)
			end
		end
	end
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
local CARD_BG, CARD_LINE = Color(8, 12, 18, 225), Color(0, 208, 255)
local function DrawCard(i, x, y, d2)
	local color = Bs.Col[Us.B[i]] or NEUTRAL
	local hp = floor(Us.HP[i] * 100 + 0.5)
	local titleLine = string.upper(Bs.Name[Us.B[i]] or "?")
	local subLine = Us.Label[i]
	local stateLine = PB.L("hud.card_state", "Health %d%%  -  %s", hp, Us.Eng[i] and PB.L("hud.card_engaging", "engaging") or PB.L("hud.card_calm", "no contact"))
	local distLine = PB.L("hud.card_dist", "%d m away", floor(math.sqrt(d2) * 0.0254))
	local cardW = max(Measure("PB_Small", titleLine), Us.LabelW[i], Measure("PB_Small", stateLine), Measure("PB_Small", distLine)) + 20
	local lineH = Height("PB_Small")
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
					surface.SetFont("PB_Score")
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

-- Top left, below the scoreboard when it is shown (the game's own kill feed, top right, never lists PB soldiers).
local function DrawFeed(now, y)
	surface.SetFont("PB_Small")
	for i = #Feed, 1, -1 do if now > Feed[i].Exp then table.remove(Feed, i) end end
	for i = 1, #Feed do
		local entry = Feed[i]
		local alpha = min(255, (entry.Exp - now) * 255)
		local total = entry.KW + entry.MW + entry.VW
		local x = 16
		surface.SetDrawColor(0, 0, 0, alpha * 0.45)
		surface.DrawRect(x - 6, y - 2, total + 12, 20)
		surface.SetFont("PB_Small")
		Text(entry.KText, x, y, entry.KCol.r, entry.KCol.g, entry.KCol.b, alpha)
		Text(entry.Mid, x + entry.KW, y, 220, 220, 220, alpha)
		Text(entry.VText, x + entry.KW + entry.MW, y, entry.VCol.r, entry.VCol.g, entry.VCol.b, alpha)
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
			local entry = Aggro[i]
			local left = entry.Until - now
			if left <= 0 then table.remove(Aggro, i) else
				local base = Entity(entry.Base)
				local name = IsValid(base) and base.GetFactionName and base:GetFactionName() or "A faction"
				entry.Col = FactionColor(base)
				entry.Label = PB.L("hud.hostile", "%s hostile  %d:%02d", name, floor(left / 60), floor(left % 60))
			end
		end
	end
	local w = ScrW()
	for i, entry in ipairs(Aggro) do
		local tw = Measure("PB_Score", entry.Label)
		Text(entry.Label, w - tw - 24, 24 + (i - 1) * 24, entry.Col.r, entry.Col.g, entry.Col.b, 255)
	end
end

local function DrawRadio(now)
	for i = #Radio, 1, -1 do if now > Radio[i].Exp then table.remove(Radio, i) end end
	local count = #Radio
	if count == 0 then return end
	local w, h = ScrW(), ScrH()
	local lh = Height("PB_Small") + 6
	local y = floor(h * 0.80)
	for i = 1, count do
		local entry = Radio[i]
		local alpha = min(255, (entry.Exp - now) / RADIO_FADE * 255)
		local ww, tw = Measure("PB_Small", entry.Who), Measure("PB_Small", entry.Text)
		local x = floor((w - ww - tw) / 2)
		surface.SetDrawColor(0, 0, 0, alpha * 0.45)
		surface.DrawRect(x - 8, y - 3, ww + tw + 16, lh)
		local base = Entity(entry.Base)
		local col = IsValid(base) and FactionColor(base) or WHITE
		surface.SetFont("PB_Small")
		Text(entry.Who, x, y, col.r, col.g, col.b, alpha)
		Text(entry.Text, x + ww, y, 235, 235, 235, alpha)
		y = y - lh
	end
end

-- Gold marks with their distance: the side's contract target (sv_contract.lua, NW2 PB_Contract) and the supply drop
-- (sv_drop.lua, Global2 PB_Drop); zero = none.
local function DrawMark(pos, lift, label)
	if pos.x == 0 and pos.y == 0 and pos.z == 0 then return end
	ScreenPos:SetUnpacked(pos.x, pos.y, pos.z + lift)
	local screen = ScreenPos:ToScreen()
	if not screen.visible then return end
	local x, y = screen.x, screen.y
	surface.SetDrawColor(0, 0, 0, 200)
	surface.DrawRect(x - 9, y - 9, 18, 18)
	surface.SetDrawColor(255, 200, 60, 255)
	surface.DrawOutlinedRect(x - 7, y - 7, 14, 14, 2)
	local tw = Measure("PB_Small", label)
	Text(label, x - tw / 2, y + 12, 255, 200, 60, 255)
end

local ContractLabel, DropLabel, MarkAt = "", "", 0
local function DrawContract(now)
	local lp = LocalPlayer()
	if not IsValid(lp) then return end
	local contractPos, dropPos = lp:GetNW2Vector("PB_Contract", vector_origin), GetGlobal2Vector("PB_Drop", vector_origin)
	if now >= MarkAt then
		MarkAt = now + 0.5
		local here = lp:GetPos()
		ContractLabel = PB.L("hud.contract", "CONTRACT  %d m", floor(here:Distance(contractPos) * 0.01905))
		DropLabel = PB.L("hud.drop", "SUPPLY DROP  %d m", floor(here:Distance(dropPos) * 0.01905))
	end
	DrawMark(contractPos, 220, ContractLabel)
	DrawMark(dropPos, 60, DropLabel)
end

-- The round clock (sv_campaign.lua RoundTick): the side holding most of the map and how long until it wins the day.
local RoundLabel, RoundLabelAt = "", 0
local function DrawRound(now)
	local roundEnd = GetGlobal2Float("PB_RoundAt", 0)
	if roundEnd <= 0 then return end
	local side = GetGlobal2Entity("PB_RoundSide", NULL)
	if not IsValid(side) then return end
	if now >= RoundLabelAt then
		RoundLabelAt = now + 0.25
		local left = max(0, roundEnd - now)
		RoundLabel = PB.L("hud.round", "%s wins the day in %d:%02d", side.GetFactionName and side:GetFactionName() or "?", floor(left / 60), floor(left % 60))
	end
	local color = FactionColor(side)
	local tw = Measure("PB_Score", RoundLabel)
	local x, y = floor((ScrW() - tw) / 2), 12
	surface.SetDrawColor(0, 0, 0, 170)
	surface.DrawRect(x - 10, y - 4, tw + 20, Height("PB_Score") + 8)
	Text(RoundLabel, x, y, color.r, color.g, color.b, 255)
end

-- The player's career (sv_campaign.lua C.Badge, NW2 PB_Title/PB_Score/PB_NextAt): title, score and progress to the next.
local CareerLabel, CareerFill, CareerAt = "", 0, 0
local function DrawCareer(now)
	local lp = LocalPlayer()
	if not IsValid(lp) then return end
	if now >= CareerAt then
		CareerAt = now + 1
		local title = lp:GetNW2String("PB_Title", "")
		local score, nextAt = lp:GetNW2Int("PB_Score", 0), lp:GetNW2Int("PB_NextAt", 0)
		CareerLabel = title ~= "" and (nextAt > 0 and PB.L("hud.career", "%s  %d / %d", title, score, nextAt) or PB.L("hud.career_top", "%s  %d", title, score)) or ""
		local streak, free = lp:GetNW2Int("PB_Streak", 0), lp:GetNW2Int("PB_Free", 0)
		if streak > 0 then CareerLabel = CareerLabel .. PB.L("hud.streak", "   streak %d", streak) end
		if free > 0 then CareerLabel = CareerLabel .. PB.L("hud.free_strike", "   FREE STRIKE x%d", free) end
		CareerFill = nextAt > 0 and score / nextAt or 1
	end
	if CareerLabel == "" then return end
	local tw = Measure("PB_Small", CareerLabel)
	local x, y = floor((ScrW() - tw) / 2), ScrH() - 30
	surface.SetDrawColor(0, 0, 0, 150)
	surface.DrawRect(x - 8, y - 3, tw + 16, 22)
	surface.SetDrawColor(255, 200, 60, 200)
	surface.DrawRect(x - 8, y + 17, floor((tw + 16) * CareerFill), 2)
	Text(CareerLabel, x, y, 255, 220, 140, 255)
end

-- Opt-in (pb_chat_titles 1): chat lines from players with a career carry their title, as the default line would read
-- otherwise. This replaces the line, so it is off unless the player asks: other chat addons then see every message.
local GOLD, DEAD_RED, TEAM_GREEN = Color(255, 200, 60), Color(255, 30, 40), Color(30, 160, 40)
hook.Add("OnPlayerChat", "PB_Title", function(ply, text, isTeam, dead)
	if not (CCV.ChatTitles:GetBool() and HudVar:GetBool() and IsValid(ply) and ply.GetNW2String) then return end
	local title = ply:GetNW2String("PB_Title", "")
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

-- The base alarm (sv_strike.lua S.Defend, NW2 PB_Alarm = until): a blinking red banner under the round clock.
local function DrawAlarm(now)
	local lp = LocalPlayer()
	if not IsValid(lp) or now >= lp:GetNW2Float("PB_Alarm", 0) or now * 2 % 1 > 0.65 then return end
	local label = PB.L("hud.alarm", "BASE UNDER ATTACK")
	local tw = Measure("PB_Score", label)
	local x, y = floor((ScrW() - tw) / 2), 48
	surface.SetDrawColor(0, 0, 0, 190)
	surface.DrawRect(x - 10, y - 4, tw + 20, Height("PB_Score") + 8)
	Text(label, x, y, 255, 80, 60, 255)
end

hook.Add("HUDPaint", "PB_Hud", function()
	if not HudVar:GetBool() then return end
	local now = CurTime()
	if now >= NextRefresh then Refresh(now) end

	local scores = HudScores:GetBool() and Bs.N > 0
	if scores then DrawScores() end
	DrawZones()
	DrawContract(now)
	DrawRound(now)
	DrawCareer(now)
	DrawAlarm(now)
	if HudUnits:GetBool() then DrawUnits() end
	if HudFeed:GetBool() then DrawFeed(now, scores and 16 + (Bs.N + 1) * 24 + 14 or 16) end
	if HudIntel:GetBool() then
		DrawRadio(now)
		DrawAggro(now)
	end
end)
