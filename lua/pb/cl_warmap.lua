-- War map (client): the whole war from above, as PB Command's Battlefield area. Bases, capture zones (owner, capture
-- progress, contested, hot), every unit with its faction, health and tactic, players, and engagement lines between
-- units in a firefight. Click a zone to select it (the area's cards act on the selection); scroll to zoom, drag to pan,
-- double-click to fit the war again. Bind a key: bind m "pb_menu battlefield".
--
-- Cost rules: the overhead picture is one orthographic render into a render target, made when the map first shows,
-- after a pan or zoom settles and every PIC_REFRESH s while shown, never per frame. Positions, colours and labels are
-- refreshed at CACHE_DT; per frame only numbers go to surface.*. While no map is shown the server sends no unit data
-- for it (pb_warmap_open, read by sv_net.lua) and the map costs nothing.

PB = PB or {}
local WM = PB.WarMap or {}
PB.WarMap = WM

-- Pure helpers (also run by the headless tests) ------------------------------------------------------------------------

--- Square framing of N points (xs, ys): centre and half-size, padded by PAD (a share of the span) and at least MIN_HALF.
function WM.Frame(xs, ys, n, pad, minHalf)
	if n == 0 then return 0, 0, minHalf end
	local x0, x1, y0, y1 = xs[1], xs[1], ys[1], ys[1]
	for i = 2, n do
		local x, y = xs[i], ys[i]
		if x < x0 then x0 = x elseif x > x1 then x1 = x end
		if y < y0 then y0 = y elseif y > y1 then y1 = y end
	end
	local half = math.max(x1 - x0, y1 - y0) * 0.5 * (1 + pad)
	return (x0 + x1) * 0.5, (y0 + y1) * 0.5, math.max(half, minHalf)
end

--- World (x, y) to a view square of SIZE px framed on (cx, cy, half); north (+y) is up, +x is right.
function WM.ToView(cx, cy, half, size, x, y)
	local k = size / (2 * half)
	return (x - cx + half) * k, (cy + half - y) * k
end

--- The inverse of WM.ToView.
function WM.FromView(cx, cy, half, size, px, py)
	local k = (2 * half) / size
	return cx - half + px * k, cy + half - py * k
end

--- Zoom about a fixed view point: the world point under (px, py) stays under it. Returns the new cx, cy, half.
function WM.Zoom(cx, cy, half, size, px, py, factor, minHalf, maxHalf)
	local wx, wy = WM.FromView(cx, cy, half, size, px, py)
	local nh = math.min(math.max(half * factor, minHalf), maxHalf)
	local k = (2 * nh) / size
	return wx + nh - px * k, wy - nh + py * k, nh
end

--- Drops the strikes in List ({ X, Y, R, Until, Kind }) that are over by Now; returns how many are left.
function WM.Live(list, now)
	for i = #list, 1, -1 do if now >= list[i].Until then table.remove(list, i) end end
	return #list
end
WM.Strikes = WM.Strikes or {}
if net and net.Receive then
	net.Receive(PB.Net.Strike, function()
		local kind = net.ReadUInt(2)
		local x, y = net.ReadFloat(), net.ReadFloat()
		local r, life = net.ReadUInt(12), net.ReadUInt(8)
		local list = WM.Strikes
		if #list < 32 then list[#list + 1] = { X = x, Y = y, R = r, Until = RealTime() + life, Kind = kind } end
	end)
end

--- Engagement pairs: each engaged unit to its nearest unit of another side within RANGE. Fills ea/eb (unit indices) and
--- returns the count. Inputs are the HUD's received arrays (x, y, side, engaged), n units.
function WM.Engagements(x, y, side, eng, n, range, ea, eb)
	local r2, m = range * range, 0
	for i = 1, n do
		if eng[i] then
			local best, bestD = nil, r2
			for j = 1, n do
				if side[j] ~= side[i] then
					local dx, dy = x[j] - x[i], y[j] - y[i]
					local d = dx * dx + dy * dy
					if d < bestD then best, bestD = j, d end
				end
			end
			if best then m = m + 1 ea[m], eb[m] = i, best end
		end
	end
	return m
end

--- Wreck positions from the server's "x,y;x,y" (sv_drop.lua D.WreckString): xs, ys.
function WM.Wrecks(s)
	local xs, ys = {}, {}
	for x, y in string.gmatch(s or "", "(-?%d+),(-?%d+)") do xs[#xs + 1], ys[#ys + 1] = tonumber(x), tonumber(y) end
	return xs, ys
end

if not (CLIENT and vgui and render) then return end

-- Panel ------------------------------------------------------------------------------------------------------------------

local UI, C = PB.UI, PB.UI.C
local function LT(text, ...) return PB.LT and PB.LT(text, ...) or (select("#", ...) > 0 and string.format(text, ...) or text) end

local PIC_SIZE, PIC_REFRESH, PIC_SETTLE = 1024, 10, 0.25
local CACHE_DT, FIT_DT = 0.5, 5
local PAD, MIN_HALF, MAX_HALF = 0.25, 1500, 40000
local ENGAGE_RANGE = 6000
local HOVER_PX = 12
local GRID = 8
local GRID_LETTERS = { "A", "B", "C", "D", "E", "F", "G", "H" }

local Rt = GetRenderTarget("pb_warmap_rt", PIC_SIZE, PIC_SIZE)
local PicMat = CreateMaterial("pb_warmap_pic", "UnlitGeneric", { ["$basetexture"] = Rt:GetName(), ["$vertexcolor"] = 1, ["$vertexalpha"] = 1 })
local Disc = Material("sgm/playercircle")
local OpenVar = CreateClientConVar("pb_warmap_open", "0", false, true, "Internal: 1 while a war map is shown (the server then sends it every unit).")
local Rendering = false

-- No fog in the overhead picture: map fog is set for eye level and would grey out the whole view from above.
local function NoFog()
	if Rendering then render.FogMode(MATERIAL_FOG_NONE) return true end
end
hook.Add("SetupWorldFog", "PB_WarMap", NoFog)
hook.Add("SetupSkyboxFog", "PB_WarMap", NoFog)

local Shown = 0 -- maps currently shown; the convar follows it
local function SetShown(delta)
	Shown = math.max(0, Shown + delta)
	local v = Shown > 0 and "1" or "0"
	if OpenVar:GetString() ~= v then RunConsoleCommand("pb_warmap_open", v) end
end
if OpenVar:GetBool() then RunConsoleCommand("pb_warmap_open", "0") end -- a map left open when the game closed

local function OnScreen(p)
	while IsValid(p) do
		if not p:IsVisible() then return false end
		p = p:GetParent()
	end
	return true
end

local PANEL = {}

function PANEL:Init()
	self.Cx, self.Cy, self.Half = 0, 0, 4000
	self.Manual = false
	self.Zx, self.Zy, self.Zr, self.Zname, self.Zcol, self.Zcap, self.Zprog, self.Zhot, self.Zcont, self.Zent =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}
	self.Nz = 0
	self.Bx, self.By, self.Bname, self.Bcol = {}, {}, {}, {}
	self.Nb = 0
	self.SideCol = {}
	self.Ea, self.Eb, self.Ne = {}, {}, 0
	self.Fx, self.Fy = {}, {}
	self.CacheAt, self.FitAt, self.PicAt = 0, 0, -1
	self.Pic = nil -- the frame the picture was rendered with: { Cx, Cy, Half }
	self.Sel = nil
	self.Poly = { { x = 0, y = 0 }, { x = 0, y = 0 }, { x = 0, y = 0 } }
	self.WasShown = false
	self:SetMouseInputEnabled(true)
	self:SetCursor("crosshair")
end

function PANEL:OnRemove() if self.WasShown then self.WasShown = false SetShown(-1) end end

--- Select a zone by entity index (nil clears); the view centres on it when it is off the map.
function PANEL:Select(idx)
	self.Sel = idx
	if self.OnSelect then self:OnSelect(idx) end
	local e = idx and Entity(idx)
	if IsValid(e) then
		local p = e:GetPos()
		if math.abs(p.x - self.Cx) > self.Half or math.abs(p.y - self.Cy) > self.Half then
			self.Cx, self.Cy, self.Manual, self.Dirty = p.x, p.y, true, RealTime()
		end
	end
end

-- Caches (CACHE_DT): zones, bases, side colours, engagement lines, and the framing of everything that matters.
function PANEL:Refresh(now)
	local zi = 0
	for z in pairs(PB.ClientZones or {}) do
		if IsValid(z) then
			zi = zi + 1
			local p = z:GetPos()
			self.Zx[zi], self.Zy[zi], self.Zr[zi] = p.x, p.y, z:GetRadius()
			self.Zname[zi], self.Zent[zi] = z:GetZoneName(), z:EntIndex()
			local owner, cap = z:GetOwnerBase(), z:GetCapBase()
			self.Zcol[zi] = IsValid(owner) and PB.HudFactionColor(owner) or C.Dim
			self.Zcap[zi] = IsValid(cap) and PB.HudFactionColor(cap) or nil
			self.Zprog[zi], self.Zhot[zi], self.Zcont[zi] = z:GetProgress(), z:GetHot(), z:GetContested()
		end
	end
	self.Nz = zi
	local bi = 0
	for _, b in ipairs(ents.FindByClass("pb_base")) do
		bi = bi + 1
		local p = b:GetPos()
		self.Bx[bi], self.By[bi], self.Bname[bi], self.Bcol[bi] = p.x, p.y, UI.Upper(b:GetFactionName()), PB.HudFactionColor(b)
	end
	self.Nb = bi
	local hd = PB.HudData
	local us, bs = hd and hd.Us, hd and hd.Bs
	if bs then
		for i = 1, bs.N do self.SideCol[i] = PB.HudFactionColor(Entity(bs.Ent[i])) end
	end
	self.Ne = us and WM.Engagements(us.X, us.Y, us.B, us.Eng, us.N, ENGAGE_RANGE, self.Ea, self.Eb) or 0

	-- Fit the war: every zone, base and unit, and the viewer.
	if not self.Manual and now >= self.FitAt then
		self.FitAt = now + FIT_DT
		local n, fx, fy = 0, self.Fx, self.Fy
		for i = 1, zi do n = n + 1 fx[n], fy[n] = self.Zx[i], self.Zy[i] end
		for i = 1, bi do n = n + 1 fx[n], fy[n] = self.Bx[i], self.By[i] end
		for i = 1, us and us.N or 0 do n = n + 1 fx[n], fy[n] = us.X[i], us.Y[i] end
		local lp = LocalPlayer()
		if IsValid(lp) then local p = lp:GetPos() n = n + 1 fx[n], fy[n] = p.x, p.y end
		local cx, cy, half = WM.Frame(fx, fy, n, PAD, MIN_HALF)
		if math.abs(cx - self.Cx) + math.abs(cy - self.Cy) + math.abs(half - self.Half) > self.Half * 0.05 then
			self.Cx, self.Cy, self.Half, self.Dirty = cx, cy, half, now
		end
	end
end

-- The overhead picture: an orthographic camera looking straight down from under the sky (or the roof) over the view.
function PANEL:RenderPic(now)
	self.PicAt, self.Dirty = now, nil
	local cx, cy, half = self.Cx, self.Cy, self.Half
	local ground = 0
	local lp = LocalPlayer()
	if IsValid(lp) then ground = lp:GetPos().z end
	if self.Nz > 0 then ground = 0 for i = 1, self.Nz do ground = ground + Entity(self.Zent[i]):GetPos().z end ground = ground / self.Nz end
	local tr = util.TraceLine({ start = Vector(cx, cy, ground + 100), endpos = Vector(cx, cy, ground + 32768), mask = MASK_SOLID_BRUSHONLY })
	local top = tr.Hit and tr.HitPos.z - 8 or ground + 8000
	Rendering = true
	local pushed = false
	local ok = pcall(function()
		render.PushRenderTarget(Rt)
		pushed = true
		render.Clear(12, 14, 18, 255, true, true)
		render.RenderView({
			origin = Vector(cx, cy, top), angles = Angle(90, 90, 0), x = 0, y = 0, w = PIC_SIZE, h = PIC_SIZE,
			ortho = { left = -half, right = half, top = -half, bottom = half },
			znear = 4, zfar = top - ground + 6000, drawhud = false, drawviewmodel = false, drawviewer = false,
			drawmonitors = false, dopostprocess = false, bloomtone = false,
		})
		render.PopRenderTarget()
		pushed = false
	end)
	Rendering = false
	if pushed then render.PopRenderTarget() end
	self.Pic = ok and { Cx = cx, Cy = cy, Half = half } or nil
end

function PANEL:Think()
	local shown = OnScreen(self)
	if shown ~= self.WasShown then self.WasShown = shown SetShown(shown and 1 or -1) end
	if not shown then return end
	local now = RealTime()
	if now >= self.CacheAt then self.CacheAt = now + CACHE_DT self:Refresh(now) end
	if self.Drag then
		local mx, my = self:CursorPos()
		local size = self.Size or 1
		local k = 2 * self.Half / size
		self.Cx, self.Cy = self.Drag[3] - (mx - self.Drag[1]) * k, self.Drag[4] + (my - self.Drag[2]) * k
		if math.abs(mx - self.Drag[1]) + math.abs(my - self.Drag[2]) > 3 then self.Dragged, self.Manual, self.Dirty = true, true, now end
	end
end

-- Hover target under the cursor: "z", "u" (unit) or "b" (base) and its index.
function PANEL:HoverAt(mx, my)
	local size, ox, oy = self.Size or 1, self.Ox or 0, self.Oy or 0
	local cx, cy, half = self.Cx, self.Cy, self.Half
	local best, bk, bi = HOVER_PX * HOVER_PX, nil, nil
	local hd = PB.HudData
	local us = hd and hd.Us
	for i = 1, us and us.N or 0 do
		local x, y = WM.ToView(cx, cy, half, size, us.X[i], us.Y[i])
		local d = (x + ox - mx) ^ 2 + (y + oy - my) ^ 2
		if d < best then best, bk, bi = d, "u", i end
	end
	if bk then return bk, bi end
	for i = 1, self.Nb do
		local x, y = WM.ToView(cx, cy, half, size, self.Bx[i], self.By[i])
		local d = (x + ox - mx) ^ 2 + (y + oy - my) ^ 2
		if d < best then best, bk, bi = d, "b", i end
	end
	if bk then return bk, bi end
	local k = size / (2 * half)
	for i = 1, self.Nz do
		local x, y = WM.ToView(cx, cy, half, size, self.Zx[i], self.Zy[i])
		local r = math.max(self.Zr[i] * k, HOVER_PX)
		if (x + ox - mx) ^ 2 + (y + oy - my) ^ 2 < r * r then return "z", i end
	end
end

function PANEL:OnMousePressed(code)
	local mx, my = self:CursorPos()
	self.Drag, self.Dragged = { mx, my, self.Cx, self.Cy }, false
	self:MouseCapture(true)
	self.PressCode = code
end

function PANEL:OnMouseReleased(code)
	self:MouseCapture(false)
	local dragged = self.Dragged
	self.Drag, self.Dragged = nil, false
	if dragged then return end
	if code == MOUSE_RIGHT then self:StrikeMenu() return end
	if code ~= MOUSE_LEFT then return end
	local k, i = self:HoverAt(self:CursorPos())
	if k == "z" then self:Select(self.Zent[i]) else self:Select(nil) end
end

local STRIKE_COST = { he = 120, smoke = 40 } -- sv_strike.lua S.KINDS costs
local FORT_MODEL = "models/props_c17/concrete_barrier001a.mdl" -- sv_fort.lua F.MODEL
local MINE_MODEL = "models/props_combine/combine_mine01.mdl" -- sv_fort.lua F.MINE_MODEL
-- Right-click: buy a strike (sv_strike.lua pb_strike) on the ground under the cursor.
function PANEL:StrikeMenu()
	local mx, my = self:CursorPos()
	local wx, wy = WM.FromView(self.Cx, self.Cy, self.Half, self.Size or 1, mx - (self.Ox or 0), my - (self.Oy or 0))
	local lp = LocalPlayer()
	local z = IsValid(lp) and lp:GetPos().z or 0
	local tr = util.TraceLine({ start = Vector(wx, wy, z + 16000), endpos = Vector(wx, wy, z - 16000), mask = MASK_SOLID_BRUSHONLY })
	if tr.Hit then z = tr.HitPos.z end
	local at = string.format("%d %d %d", wx, wy, z)
	local menu = DermaMenu()
	menu:AddOption(LT("Fire mission here (%d supply)", STRIKE_COST.he), function() RunConsoleCommand("pb_strike", "he", unpack(string.Explode(" ", at))) end)
	menu:AddOption(LT("Smoke screen here (%d supply)", STRIKE_COST.smoke), function() RunConsoleCommand("pb_strike", "smoke", unpack(string.Explode(" ", at))) end)
	menu:AddSpacer()
	menu:AddOption(LT("Request an infantry escort (again: dismiss it)"), function() RunConsoleCommand("pb_request_escort") end)
	menu:AddOption(LT("Request a wingman vehicle (again: dismiss it)"), function() RunConsoleCommand("pb_request_armor") end)
	menu:Open()
end

function PANEL:DoDoubleClick() self.Manual, self.FitAt = false, 0 end

function PANEL:OnMouseWheeled(delta)
	local mx, my = self:CursorPos()
	local size = self.Size or 1
	self.Cx, self.Cy, self.Half = WM.Zoom(self.Cx, self.Cy, self.Half, size, mx - (self.Ox or 0), my - (self.Oy or 0),
		delta > 0 and 0.8 or 1.25, MIN_HALF * 0.5, MAX_HALF)
	self.Manual, self.Dirty = true, RealTime()
	return true
end

local function Ring(x, y, r, segs, from, to, cr, cg, cb, ca)
	surface.SetDrawColor(cr, cg, cb, ca)
	local step = (to - from) / segs
	local a = from
	local px, py = x + math.cos(a) * r, y + math.sin(a) * r
	for _ = 1, segs do
		a = a + step
		local nx, ny = x + math.cos(a) * r, y + math.sin(a) * r
		surface.DrawLine(px, py, nx, ny)
		px, py = nx, ny
	end
end

function PANEL:Paint(w, h)
	local now = RealTime()
	local size = math.min(w, h)
	local ox, oy = math.floor((w - size) / 2), math.floor((h - size) / 2)
	self.Size, self.Ox, self.Oy = size, ox, oy
	if self.WasShown and (self.PicAt < 0 or (self.Dirty and not self.Drag and now - self.Dirty > PIC_SETTLE) or now - self.PicAt > PIC_REFRESH) then
		self:RenderPic(now)
	end
	local cx, cy, half = self.Cx, self.Cy, self.Half
	local k = size / (2 * half)

	UI.Rect(0, 0, w, h, C.Void)
	render.SetScissorRect(0, 0, 0, 0, false)
	local sx, sy = self:LocalToScreen(ox, oy)
	render.SetScissorRect(sx, sy, sx + size, sy + size, true)

	-- Picture, placed where its own frame falls in the current view (it lags a pan or zoom until re-rendered).
	local pic = self.Pic
	if pic then
		local x0, y0 = WM.ToView(cx, cy, half, size, pic.Cx - pic.Half, pic.Cy + pic.Half)
		local x1, y1 = WM.ToView(cx, cy, half, size, pic.Cx + pic.Half, pic.Cy - pic.Half)
		surface.SetMaterial(PicMat)
		surface.SetDrawColor(255, 255, 255, 255)
		surface.DrawTexturedRect(ox + x0, oy + y0, x1 - x0, y1 - y0)
		UI.RectA(ox, oy, size, size, C.Void, 110) -- dimmed so the markers read
	else
		UI.Carbon(w, h)
	end

	-- Grid: GRID x GRID squares over the view, lettered across and numbered down.
	surface.SetDrawColor(C.Line.r, C.Line.g, C.Line.b, 90)
	for i = 1, GRID - 1 do
		local p = math.floor(size * i / GRID)
		surface.DrawLine(ox + p, oy, ox + p, oy + size)
		surface.DrawLine(ox, oy + p, ox + size, oy + p)
	end
	for i = 1, GRID do
		local p = size * (i - 0.5) / GRID
		UI.Text(GRID_LETTERS[i], "PBUI.Caps", ox + p, oy + 4, C.Faint, TEXT_ALIGN_CENTER)
		UI.Text(tostring(i), "PBUI.Caps", ox + 6, oy + p, C.Faint, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end

	-- Strikes: a pulsing red ring for a barrage, a grey disc ring for smoke, until they end.
	local pulse = 0.5 + 0.5 * math.sin(now * 6)
	local fx = WM.Strikes
	for i = 1, WM.Live(fx, now) do
		local s = fx[i]
		local x, y = WM.ToView(cx, cy, half, size, s.X, s.Y)
		local r = math.max(s.R * k, 5)
		if s.Kind == 1 then Ring(ox + x, oy + y, r, 24, 0, 6.2832, 255, 80, 60, 120 + 120 * pulse)
		else Ring(ox + x, oy + y, r, 24, 0, 6.2832, 200, 200, 195, 170) end
	end

	-- The side's contract target (sv_contract.lua): a pulsing gold ring.
	local lp = LocalPlayer()
	local cv = IsValid(lp) and lp:GetNW2Vector("PB_Contract", vector_origin)
	if cv and (cv.x ~= 0 or cv.y ~= 0) then
		local x, y = WM.ToView(cx, cy, half, size, cv.x, cv.y)
		Ring(ox + x, oy + y, 9 + 3 * pulse, 16, 0, 6.2832, 255, 200, 60, 255)
	end
	-- The supply drop (sv_drop.lua): a pale gold double ring.
	local dv = GetGlobal2Vector("PB_Drop", vector_origin)
	if dv.x ~= 0 or dv.y ~= 0 then
		local x, y = WM.ToView(cx, cy, half, size, dv.x, dv.y)
		Ring(ox + x, oy + y, 7, 16, 0, 6.2832, 255, 230, 140, 255)
		Ring(ox + x, oy + y, 12 + 2 * pulse, 16, 0, 6.2832, 255, 230, 140, 160)
	end
	-- Fortifications (sv_fort.lua, NW2 PB_Fort): a grey bar along each barrier; the list is refreshed every 2 s.
	if RealTime() >= (WM.FortAt or 0) and ents.FindByModel then
		WM.FortAt = RealTime() + 2
		local list, n = WM.Forts or {}, 0
		for _, e in ipairs(ents.FindByModel(FORT_MODEL)) do if e:GetNW2Bool("PB_Fort", false) then n = n + 1 list[n] = e end end
		for i = n + 1, #list do list[i] = nil end
		WM.Forts = list
		local mines, m = WM.MineList or {}, 0
		for _, e in ipairs(ents.FindByModel(MINE_MODEL)) do if e:GetNW2Bool("PB_Mine", false) then m = m + 1 mines[m] = e end end
		for i = m + 1, #mines do mines[i] = nil end
		WM.MineList = mines
	end
	-- Mines (sv_fort.lua): a small square in the colour of the side that laid it. Wrecks (sv_drop.lua salvage): a cross.
	for _, e in ipairs(WM.MineList or {}) do
		if IsValid(e) then
			local b, p = e:GetNW2Entity("PB_MineBase"), e:GetPos()
			local c = IsValid(b) and b.GetColorObj and b:GetColorObj()
			surface.SetDrawColor(c and c.r or 200, c and c.g or 200, c and c.b or 200, 220)
			local x, y = WM.ToView(cx, cy, half, size, p.x, p.y)
			surface.DrawRect(ox + x - 1.5, oy + y - 1.5, 3, 3)
		end
	end
	local ws = GetGlobal2String("PB_Wrecks", "")
	if ws ~= WM.WreckSrc then WM.WreckSrc, WM.Wx, WM.Wy = ws, WM.Wrecks(ws) end
	surface.SetDrawColor(210, 130, 60, 230)
	for i = 1, #(WM.Wx or {}) do
		local x, y = WM.ToView(cx, cy, half, size, WM.Wx[i], WM.Wy[i])
		x, y = ox + x, oy + y
		surface.DrawLine(x - 4, y - 4, x + 4, y + 4)
		surface.DrawLine(x - 4, y + 4, x + 4, y - 4)
	end
	surface.SetDrawColor(150, 150, 140, 255)
	for _, e in ipairs(WM.Forts or {}) do
		if IsValid(e) then
			local p, rt = e:GetPos(), e:GetRight()
			local x1, y1 = WM.ToView(cx, cy, half, size, p.x - rt.x * 50, p.y - rt.y * 50)
			local x2, y2 = WM.ToView(cx, cy, half, size, p.x + rt.x * 50, p.y + rt.y * 50)
			surface.DrawLine(ox + x1, oy + y1, ox + x2, oy + y2)
			surface.DrawLine(ox + x1, oy + y1 + 1, ox + x2, oy + y2 + 1)
		end
	end

	-- Zones: owner-tinted disc, capture progress ring in the capturer's colour, contested pulse, hot tag, name.
	for i = 1, self.Nz do
		local x, y = WM.ToView(cx, cy, half, size, self.Zx[i], self.Zy[i])
		x, y = ox + x, oy + y
		local r = math.max(self.Zr[i] * k, 6)
		local col = self.Zcol[i]
		surface.SetMaterial(Disc)
		surface.SetDrawColor(col.r, col.g, col.b, 55)
		surface.DrawTexturedRect(x - r, y - r, r * 2, r * 2)
		Ring(x, y, r, 32, 0, math.pi * 2, col.r, col.g, col.b, self.Zcont[i] and 120 + 135 * pulse or 200)
		local cap, prog = self.Zcap[i], self.Zprog[i]
		if cap and prog > 0 and prog < 1 then Ring(x, y, r + 3, 32, -math.pi / 2, -math.pi / 2 + prog * math.pi * 2, cap.r, cap.g, cap.b, 255) end
		if self.Zent[i] == self.Sel then UI.Brackets(x - r - 6, y - r - 6, r * 2 + 12, r * 2 + 12, 6, C.Accent) end
		UI.Text(UI.Upper(self.Zname[i]), "PBUI.Caps", x, y + r + 4, C.Bright, TEXT_ALIGN_CENTER)
		if self.Zhot[i] then UI.Text(UI.Upper(LT("Hot")), "PBUI.Caps", x, y - r - 16, C.Warn, TEXT_ALIGN_CENTER) end
	end

	-- Bases.
	for i = 1, self.Nb do
		local x, y = WM.ToView(cx, cy, half, size, self.Bx[i], self.By[i])
		x, y = ox + x, oy + y
		local col = self.Bcol[i]
		UI.Rect(x - 8, y - 8, 16, 16, C.Ink)
		surface.SetDrawColor(col.r, col.g, col.b, 255)
		surface.DrawRect(x - 6, y - 6, 12, 12)
		UI.Text(self.Bname[i], "PBUI.Button", x, y - 12, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
	end

	-- Engagement lines between units in a firefight, flickering like tracer fire.
	local hd = PB.HudData
	local us = hd and hd.Us
	if us then
		for m = 1, self.Ne do
			local a, b = self.Ea[m], self.Eb[m]
			if a <= us.N and b <= us.N then
				local x0, y0 = WM.ToView(cx, cy, half, size, us.X[a], us.Y[a])
				local x1, y1 = WM.ToView(cx, cy, half, size, us.X[b], us.Y[b])
				surface.SetDrawColor(C.Warn.r, C.Warn.g, C.Warn.b, 60 + 120 * (0.5 + 0.5 * math.sin(now * 13 + m)))
				surface.DrawLine(ox + x0, oy + y0, ox + x1, oy + y1)
			end
		end
		-- Units: a diamond per vehicle, a dot per squad, in the side's colour; dim when badly hurt; a ring when engaged.
		draw.NoTexture()
		for i = 1, us.N do
			local x, y = WM.ToView(cx, cy, half, size, us.X[i], us.Y[i])
			x, y = ox + x, oy + y
			local col = self.SideCol[us.B[i]] or C.Dim
			local a = us.HP[i] < 0.35 and 150 or 255
			if us.Role[i] == 0 then
				surface.SetDrawColor(0, 0, 0, a)
				surface.DrawRect(x - 3, y - 3, 6, 6)
				surface.SetDrawColor(col.r, col.g, col.b, a)
				surface.DrawRect(x - 2, y - 2, 4, 4)
			else
				surface.SetDrawColor(0, 0, 0, a)
				surface.DrawTexturedRectRotated(x, y, 11, 11, 45)
				surface.SetDrawColor(col.r, col.g, col.b, a)
				surface.DrawTexturedRectRotated(x, y, 8, 8, 45)
			end
			if us.Eng[i] then Ring(x, y, 8, 12, 0, math.pi * 2, C.Warn.r, C.Warn.g, C.Warn.b, 255 * pulse) end
		end
	end

	-- Players: you as an arrow along your view, others as a white dot with a name.
	local lp = LocalPlayer()
	for _, p in ipairs(player.GetAll()) do
		local pos = p:GetPos()
		local x, y = WM.ToView(cx, cy, half, size, pos.x, pos.y)
		x, y = ox + x, oy + y
		if p == lp then
			local yaw = math.rad(p:EyeAngles().y)
			local fx, fy = math.cos(yaw), -math.sin(yaw) -- screen y grows south
			local poly = self.Poly
			poly[1].x, poly[1].y = x + fx * 11, y + fy * 11
			poly[2].x, poly[2].y = x - fx * 7 - fy * 7, y - fy * 7 + fx * 7
			poly[3].x, poly[3].y = x - fx * 7 + fy * 7, y - fy * 7 - fx * 7
			draw.NoTexture()
			surface.SetDrawColor(C.Accent.r, C.Accent.g, C.Accent.b, 255)
			surface.DrawPoly(poly)
		else
			UI.Rect(x - 2, y - 2, 5, 5, C.Bright)
			UI.Text(p:Nick(), "PBUI.Caps", x + 6, y, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
	end

	render.SetScissorRect(0, 0, 0, 0, false)
	UI.Brackets(ox, oy, size, size, 14, C.Accent)

	-- Hover card.
	local mx, my = self:CursorPos()
	if self:IsHovered() and not self.Dragged then
		local hk, hi = self:HoverAt(mx, my)
		local title, sub
		if hk == "u" then title, sub = us.Label[hi], string.format("%d%%", math.floor(us.HP[hi] * 100 + 0.5))
		elseif hk == "b" then title, sub = self.Bname[hi], LT("Base")
		elseif hk == "z" then
			title = UI.Upper(self.Zname[hi])
			sub = self.Zcont[hi] and LT("Contested") or LT("Click to select")
		end
		if title then
			surface.SetFont("PBUI.Body")
			local tw = surface.GetTextSize(title)
			local bw, bh = math.max(tw, 90) + 20, 46
			local bx, by = math.min(mx + 16, w - bw - 4), math.min(my + 16, h - bh - 4)
			UI.RectA(bx, by, bw, bh, C.Panel, 240)
			UI.Outline(bx, by, bw, bh, C.Line)
			UI.Text(title, "PBUI.Body", bx + 10, by + 6, C.Bright)
			UI.Text(sub, "PBUI.Caps", bx + 10, by + 27, C.Dim)
		end
	end
	UI.Text(UI.Upper(LT("Scroll to zoom - drag to pan - double-click to fit - click a zone")), "PBUI.Caps", ox + 8, oy + size - 8, C.Faint, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
	return true
end

vgui.Register("PBUI_WarMap", PANEL, "DPanel")
