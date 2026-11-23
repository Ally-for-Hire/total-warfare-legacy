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
local MAX_DRAWN, MAX_FEED = 48, 6
local UNIT_RANGE_SQR = 14000 * 14000

-- Fonts (rebuilt when the resolution changes) ------------------------------------------------------------------

-- pb_hud_scale (accessibility): every PB HUD font and the zone markers are this many times their usual size.
local HudScale = CCV.HudScale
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
local HotWord = PB.L("hud.hot", "HOT")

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
		local vet = net.ReadUInt(2)
		local spotted = net.ReadBool()
		local t = tac and PB.Tactics[net.ReadUInt(5)]
		if t then t = PB.L("tactic." .. t:gsub(" ", "_"), t) end
		local name = role == 0 and PB.L("hud.infantry", "Infantry x%d", count) or (RoleName[role] or "?")
		if vet > 0 then name = (vet == 1 and PB.L("hud.veteran", "Veteran %s", name) or PB.L("hud.elite", "Elite %s", name)) end
		if t then name = name .. " [" .. t .. "]" end
		local label = w ~= "" and (name .. " - " .. w) or name
		Us.Label[i] = label
		Us.Role[i], Us.Tac[i], Us.Count[i], Us.Word[i], Us.Vet[i], Us.Spot[i] = role, t or false, count, w, vet, spotted
		Us.LabelW[i] = Measure("PB_Small", label)
		D2[i] = (Us.X[i] - eye.x) ^ 2 + (Us.Y[i] - eye.y) ^ 2 + (Us.Z[i] - eye.z) ^ 2
		Order[i] = i
	end
	for i = n + 1, #Order do Order[i] = nil end
	Us.N = n

	-- The nearest MAX_DRAWN units are the only ones ever drawn (text only on the one pointed at).
	table.sort(Order, ByDist)
	local nd = min(n, MAX_DRAWN)
	for i = 1, nd do Us.Draw[i] = Order[i] end
	Us.NDraw = nd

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
		Zs.Hot[i] = z.GetHot and z:GetHot() or false
		local label = string.format(Zs.Hot[i] and "%s  " .. HotWord .. "  %dm" or "%s  %dm", Zs.Name[i], floor(eye:Distance(p) * 0.0254))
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
			if Zs.Hot[i] then -- the war's hot zone: an orange frame
				surface.SetDrawColor(255, 150, 60, 255)
				surface.DrawRect(s.x - size / 2 - 3, s.y - size / 2 - 3, size + 6, size + 6)
			end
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
				if hp > 0.5 then surface.SetDrawColor(c.r, c.g, c.b, 255) else surface.SetDrawColor(255, 220, 60, 255) end
				surface.DrawRect(x - 10, y + 10, 20 * hp, 3)
				-- No text near units on its own: pointing at a marker shows its card (DrawCard).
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

-- Gold marks with their distance: the side's contract target (sv_contract.lua, NW2 PB_Contract) and the supply drop
-- (sv_drop.lua, Global2 PB_Drop); zero = none.
local function DrawMark(v, lift, label)
	if v.x == 0 and v.y == 0 and v.z == 0 then return end
	ScreenPos:SetUnpacked(v.x, v.y, v.z + lift)
	local s = ScreenPos:ToScreen()
	if not s.visible then return end
	local x, y = s.x, s.y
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
	local cv, dv = lp:GetNW2Vector("PB_Contract", vector_origin), GetGlobal2Vector("PB_Drop", vector_origin)
	if now >= MarkAt then
		MarkAt = now + 0.5
		local here = lp:GetPos()
		ContractLabel = PB.L("hud.contract", "CONTRACT  %d m", floor(here:Distance(cv) * 0.01905))
		DropLabel = PB.L("hud.drop", "SUPPLY DROP  %d m", floor(here:Distance(dv) * 0.01905))
	end
	DrawMark(cv, 220, ContractLabel)
	DrawMark(dv, 60, DropLabel)
end

-- The supply helicopter (sv_drop.lua): flies over the release point PB_DropFrom on heading PB_DropYaw, passing it at
-- PB_DropAt (when the crate falls), from HELI_SPAN s before to HELI_SPAN s after. Client-only: no server entity.
local HELI_MODEL, HELI_SOUND, HELI_SPEED, HELI_SPAN, HELI_LIFT = "models/combine_helicopter.mdl", "npc/attack_helicopter/aheli_rotor_loop1.wav", 1200, 8, 250
local Heli, HeliSnd, HeliPos, HeliAng = nil, nil, Vector(), Angle()
local function HeliGone()
	if HeliSnd then HeliSnd:Stop() HeliSnd = nil end
	if IsValid(Heli) then Heli:Remove() end
	Heli = nil
end
hook.Add("Think", "PB_DropHeli", function()
	local at = GetGlobal2Float("PB_DropAt", 0)
	local dt = CurTime() - at
	if at <= 0 or dt < -HELI_SPAN or dt > HELI_SPAN then if Heli then HeliGone() end return end
	if not IsValid(Heli) then
		Heli = ClientsideModel(HELI_MODEL, RENDERGROUP_OPAQUE)
		if not IsValid(Heli) then Heli = nil return end
		local seq = Heli:LookupSequence("idle")
		if seq and seq >= 0 then Heli:ResetSequence(seq) end
		HeliSnd = CreateSound(Heli, HELI_SOUND)
		if HeliSnd then HeliSnd:SetSoundLevel(140) HeliSnd:Play() end
	end
	local from, yaw = GetGlobal2Vector("PB_DropFrom", vector_origin), GetGlobal2Float("PB_DropYaw", 0)
	local r = math.rad(yaw)
	HeliPos:SetUnpacked(from.x + math.cos(r) * dt * HELI_SPEED, from.y + math.sin(r) * dt * HELI_SPEED, from.z + HELI_LIFT + max(0, dt) * 40)
	HeliAng:SetUnpacked(8, yaw, 0)
	Heli:SetPos(HeliPos)
	Heli:SetAngles(HeliAng)
	Heli:SetCycle((CurTime() * 1.5) % 1)
end)

-- The round clock (sv_campaign.lua RoundTick): the side holding most of the map and how long until it wins the day.
local RoundLabel, RoundLabelAt = "", 0
local function DrawRound(now)
	local at = GetGlobal2Float("PB_RoundAt", 0)
	if at <= 0 then return end
	local b = GetGlobal2Entity("PB_RoundSide", NULL)
	if not IsValid(b) then return end
	if now >= RoundLabelAt then
		RoundLabelAt = now + 0.25
		local left = max(0, at - now)
		RoundLabel = PB.L("hud.round", "%s wins the day in %d:%02d", b.GetFactionName and b:GetFactionName() or "?", floor(left / 60), floor(left % 60))
	end
	local c = FactionColor(b)
	local tw = Measure("PB_Score", RoundLabel)
	local x, y = floor((ScrW() - tw) / 2), 12
	surface.SetDrawColor(0, 0, 0, 170)
	surface.DrawRect(x - 10, y - 4, tw + 20, draw.GetFontHeight("PB_Score") + 8)
	Text(RoundLabel, x, y, c.r, c.g, c.b, 255)
end

-- The player's career (sv_campaign.lua C.Badge, NW2 PB_Title/PB_Score/PB_NextAt): title, score and progress to the next.
local CareerLabel, CareerFill, CareerAt = "", 0, 0
local function DrawCareer(now)
	local lp = LocalPlayer()
	if not IsValid(lp) then return end
	if now >= CareerAt then
		CareerAt = now + 1
		local t = lp:GetNW2String("PB_Title", "")
		local score, nextAt = lp:GetNW2Int("PB_Score", 0), lp:GetNW2Int("PB_NextAt", 0)
		CareerLabel = t ~= "" and (nextAt > 0 and PB.L("hud.career", "%s  %d / %d", t, score, nextAt) or PB.L("hud.career_top", "%s  %d", t, score)) or ""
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

-- Chat lines from players with a career carry their title, as the default line would read otherwise.
local GOLD, DEAD_RED, TEAM_GREEN = Color(255, 200, 60), Color(255, 30, 40), Color(30, 160, 40)
hook.Add("OnPlayerChat", "PB_Title", function(ply, text, isTeam, dead)
	if not (HudVar:GetBool() and IsValid(ply) and ply.GetNW2String) then return end
	local t = ply:GetNW2String("PB_Title", "")
	if t == "" then return end
	local parts = {}
	if dead then parts[#parts + 1] = DEAD_RED parts[#parts + 1] = "*DEAD* " end
	if isTeam then parts[#parts + 1] = TEAM_GREEN parts[#parts + 1] = "(TEAM) " end
	parts[#parts + 1] = GOLD
	parts[#parts + 1] = "[" .. t .. "] "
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
	surface.DrawRect(x - 10, y - 4, tw + 20, draw.GetFontHeight("PB_Score") + 8)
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
