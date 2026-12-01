-- War map (client): the whole war from above, as TW Command's Battlefield area. Territory (each cell tinted by its
-- holder) under the region grid, regions (cl_territory.lua: owner, the strongest challenger's share, assault), bases,
-- every unit with its faction, health and tactic, players, and engagement lines between units in a firefight. Click a
-- region to select it (the area's cards act on the selection); scroll to zoom, drag to pan,
-- double-click to fit the war again. Bind a key: bind m "tw_menu battlefield".
--
-- Cost rules: the overhead picture is one orthographic render into a render target, made when the map first shows,
-- after a pan or zoom settles and every PIC_REFRESH s while shown, never per frame. Positions, colours and labels are
-- refreshed at CACHE_DT; per frame only numbers go to surface.*. While no map is shown the server sends no unit data
-- for it (tw_warmap_open, read by sv_net.lua) and the map costs nothing.

TW = TW or {}
local WM = TW.WarMap or {}
TW.WarMap = WM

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
	local scale = size / (2 * half)
	return (x - cx + half) * scale, (cy + half - y) * scale
end

--- The inverse of WM.ToView.
function WM.FromView(cx, cy, half, size, px, py)
	local scale = (2 * half) / size
	return cx - half + px * scale, cy + half - py * scale
end

--- Zoom about a fixed view point: the world point under (px, py) stays under it. Returns the new cx, cy, half.
function WM.Zoom(cx, cy, half, size, px, py, factor, minHalf, maxHalf)
	local wx, wy = WM.FromView(cx, cy, half, size, px, py)
	local newHalf = math.min(math.max(half * factor, minHalf), maxHalf)
	local scale = (2 * newHalf) / size
	return wx + newHalf - px * scale, wy - newHalf + py * scale, newHalf
end

--- Drops the strikes in List ({ X, Y, R, Until, Kind }) that are over by Now; returns how many are left.
function WM.Live(list, now)
	for i = #list, 1, -1 do if now >= list[i].Until then table.remove(list, i) end end
	return #list
end
WM.Strikes = WM.Strikes or {}
if net and net.Receive then
	net.Receive(TW.Net.Strike, function()
		local kind = net.ReadUInt(2)
		local x, y = net.ReadFloat(), net.ReadFloat()
		local radius, life = net.ReadUInt(12), net.ReadUInt(8)
		local list = WM.Strikes
		if #list < 32 then list[#list + 1] = { X = x, Y = y, R = radius, Until = RealTime() + life, Kind = kind } end
	end)
end

--- Engagement pairs: each engaged unit to its nearest unit of another side within RANGE. Fills ea/eb (unit indices) and
--- returns the count. Inputs are the HUD's received arrays (x, y, side, engaged), n units.
function WM.Engagements(x, y, side, eng, n, range, ea, eb)
	local rangeSq, count = range * range, 0
	for i = 1, n do
		if eng[i] then
			local best, bestDistSq = nil, rangeSq
			for j = 1, n do
				if side[j] ~= side[i] then
					local dx, dy = x[j] - x[i], y[j] - y[i]
					local distSq = dx * dx + dy * dy
					if distSq < bestDistSq then best, bestDistSq = j, distSq end
				end
			end
			if best then count = count + 1 ea[count], eb[count] = i, best end
		end
	end
	return count
end

--- Wreck positions from the server's "x,y;x,y" (sv_drop.lua D.WreckString): xs, ys.
function WM.Wrecks(text)
	local xs, ys = {}, {}
	for x, y in string.gmatch(text or "", "(-?%d+),(-?%d+)") do xs[#xs + 1], ys[#ys + 1] = tonumber(x), tonumber(y) end
	return xs, ys
end

if not (CLIENT and vgui and render) then return end

-- Panel ------------------------------------------------------------------------------------------------------------------

local UI, C = TW.UI, TW.UI.C
local function LT(text, ...) return TW.LT and TW.LT(text, ...) or (select("#", ...) > 0 and string.format(text, ...) or text) end

local PIC_SIZE, PIC_REFRESH, PIC_SETTLE = 1024, 10, 0.25
local CACHE_DT, FIT_DT = 0.5, 5
local PAD, MIN_HALF, MAX_HALF = 0.25, 1500, 40000
local ENGAGE_RANGE = 6000
local HOVER_PX = 12
local GRID_MAX = 60 -- more region lines than this across the view (zoomed far out) are not drawn

local Rt = GetRenderTarget("tw_warmap_rt", PIC_SIZE, PIC_SIZE)
local PicMat = CreateMaterial("tw_warmap_pic", "UnlitGeneric", { ["$basetexture"] = Rt:GetName(), ["$vertexcolor"] = 1, ["$vertexalpha"] = 1 })
local Disc = Material("sgm/playercircle")
local OpenVar = CreateClientConVar("tw_warmap_open", "0", false, true, "Internal: 1 while a war map is shown (the server then sends it every unit).")
local Rendering = false

-- No fog in the overhead picture: map fog is set for eye level and would grey out the whole view from above.
local function NoFog()
	if Rendering then render.FogMode(MATERIAL_FOG_NONE) return true end
end
hook.Add("SetupWorldFog", "TW_WarMap", NoFog)
hook.Add("SetupSkyboxFog", "TW_WarMap", NoFog)

local Shown = 0 -- maps currently shown; the convar follows it
local function SetShown(delta)
	Shown = math.max(0, Shown + delta)
	local valueStr = Shown > 0 and "1" or "0"
	if OpenVar:GetString() ~= valueStr then RunConsoleCommand("tw_warmap_open", valueStr) end
end
if OpenVar:GetBool() then RunConsoleCommand("tw_warmap_open", "0") end -- a map left open when the game closed

local function OnScreen(widget)
	while IsValid(widget) do
		if not widget:IsVisible() then return false end
		widget = widget:GetParent()
	end
	return true
end

local PANEL = {}

function PANEL:Init()
	self.Cx, self.Cy, self.Half = 0, 0, 4000
	self.Manual = false
	self.Zx, self.Zy, self.Zz, self.Zr, self.Zname, self.Zcol, self.Zcap, self.Zprog, self.Zhot, self.Zcont, self.Zent =
		{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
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

--- Select a region by Id (nil clears); the view centres on it when it is off the map.
function PANEL:Select(idx)
	self.Sel = idx
	if self.OnSelect then self:OnSelect(idx) end
	local region = idx and TW.Territory.Regions[idx]
	if region then
		if math.abs(region.X - self.Cx) > self.Half or math.abs(region.Y - self.Cy) > self.Half then
			self.Cx, self.Cy, self.Manual, self.Dirty = region.X, region.Y, true, RealTime()
		end
	end
end

-- Caches (CACHE_DT): regions, bases, side colours, engagement lines, and the framing of everything that matters.
-- A region's ring shows its strongest challenger's share of it (half fills the ring: that side takes it).
function PANEL:Refresh(now)
	local territory = TW.Territory
	local assault, radius = territory.AssaultName(), territory.Sec.Size
	for i, region in ipairs(territory.Regions) do
		self.Zx[i], self.Zy[i], self.Zz[i], self.Zr[i], self.Zname[i], self.Zent[i] = region.X, region.Y, region.Z, radius, region.Name, region.Id
		local owner, lead = Entity(region.Owner), Entity(region.Lead)
		self.Zcol[i] = IsValid(owner) and TW.HudFactionColor(owner) or C.Dim
		self.Zcap[i] = IsValid(lead) and TW.HudFactionColor(lead) or nil
		self.Zprog[i], self.Zhot[i], self.Zcont[i] = math.min(region.LeadShare * 2, 1), region.Name == assault, region.Owner ~= 0 and region.Lead ~= 0
	end
	self.Nz = #territory.Regions
	local baseCount = 0
	self.SecCol = self.SecCol or {}
	for _, base in ipairs(ents.FindByClass("tw_base")) do
		baseCount = baseCount + 1
		local pos = base:GetPos()
		self.Bx[baseCount], self.By[baseCount], self.Bname[baseCount], self.Bcol[baseCount] = pos.x, pos.y, UI.Upper(base:GetFactionName()), TW.HudFactionColor(base)
		self.SecCol[base:EntIndex()] = self.Bcol[baseCount]
	end
	self.Nb = baseCount
	local hudData = TW.HudData
	local units, sides = hudData and hudData.Us, hudData and hudData.Bs
	if sides then
		for i = 1, sides.N do self.SideCol[i] = TW.HudFactionColor(Entity(sides.Ent[i])) end
	end
	self.Ne = units and WM.Engagements(units.X, units.Y, units.B, units.Eng, units.N, ENGAGE_RANGE, self.Ea, self.Eb) or 0

	-- Fit the war: every zone, base and unit, and the viewer.
	if not self.Manual and now >= self.FitAt then
		self.FitAt = now + FIT_DT
		local pointCount, fitXs, fitYs = 0, self.Fx, self.Fy
		for i = 1, zoneCount do pointCount = pointCount + 1 fitXs[pointCount], fitYs[pointCount] = self.Zx[i], self.Zy[i] end
		for i = 1, baseCount do pointCount = pointCount + 1 fitXs[pointCount], fitYs[pointCount] = self.Bx[i], self.By[i] end
		for i = 1, units and units.N or 0 do pointCount = pointCount + 1 fitXs[pointCount], fitYs[pointCount] = units.X[i], units.Y[i] end
		local lp = LocalPlayer()
		if IsValid(lp) then local pos = lp:GetPos() pointCount = pointCount + 1 fitXs[pointCount], fitYs[pointCount] = pos.x, pos.y end
		local cx, cy, half = WM.Frame(fitXs, fitYs, pointCount, PAD, MIN_HALF)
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
	if self.Nz > 0 then ground = 0 for i = 1, self.Nz do ground = ground + self.Zz[i] end ground = ground / self.Nz end
	local trace = util.TraceLine({ start = Vector(cx, cy, ground + 100), endpos = Vector(cx, cy, ground + 32768), mask = MASK_SOLID_BRUSHONLY })
	local top = trace.Hit and trace.HitPos.z - 8 or ground + 8000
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
		local scale = 2 * self.Half / size
		self.Cx, self.Cy = self.Drag[3] - (mx - self.Drag[1]) * scale, self.Drag[4] + (my - self.Drag[2]) * scale
		if math.abs(mx - self.Drag[1]) + math.abs(my - self.Drag[2]) > 3 then self.Dragged, self.Manual, self.Dirty = true, true, now end
	end
end

-- Hover target under the cursor: "z", "u" (unit) or "b" (base) and its index.
function PANEL:HoverAt(mx, my)
	local size, ox, oy = self.Size or 1, self.Ox or 0, self.Oy or 0
	local cx, cy, half = self.Cx, self.Cy, self.Half
	local bestDistSq, hoverKind, hoverIndex = HOVER_PX * HOVER_PX, nil, nil
	local hudData = TW.HudData
	local units = hudData and hudData.Us
	for i = 1, units and units.N or 0 do
		local x, y = WM.ToView(cx, cy, half, size, units.X[i], units.Y[i])
		local distSq = (x + ox - mx) ^ 2 + (y + oy - my) ^ 2
		if distSq < bestDistSq then bestDistSq, hoverKind, hoverIndex = distSq, "u", i end
	end
	if hoverKind then return hoverKind, hoverIndex end
	for i = 1, self.Nb do
		local x, y = WM.ToView(cx, cy, half, size, self.Bx[i], self.By[i])
		local distSq = (x + ox - mx) ^ 2 + (y + oy - my) ^ 2
		if distSq < bestDistSq then bestDistSq, hoverKind, hoverIndex = distSq, "b", i end
	end
	if hoverKind then return hoverKind, hoverIndex end
	local scale = size / (2 * half)
	for i = 1, self.Nz do
		local x, y = WM.ToView(cx, cy, half, size, self.Zx[i], self.Zy[i])
		local radius = math.max(self.Zr[i] * scale, HOVER_PX)
		if (x + ox - mx) ^ 2 + (y + oy - my) ^ 2 < radius * radius then return "z", i end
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
	local hoverKind, hoverIndex = self:HoverAt(self:CursorPos())
	if hoverKind == "z" then self:Select(self.Zent[hoverIndex]) else self:Select(nil) end
end

local STRIKE_COST = { he = 120, smoke = 40 } -- sv_strike.lua S.KINDS costs
local FORT_MODEL = "models/props_c17/concrete_barrier001a.mdl" -- sv_fort.lua F.MODEL
local MINE_MODEL = "models/props_combine/combine_mine01.mdl" -- sv_fort.lua F.MINE_MODEL
-- Right-click: buy a strike (sv_strike.lua tw_strike) on the ground under the cursor.
function PANEL:StrikeMenu()
	local mx, my = self:CursorPos()
	local wx, wy = WM.FromView(self.Cx, self.Cy, self.Half, self.Size or 1, mx - (self.Ox or 0), my - (self.Oy or 0))
	local lp = LocalPlayer()
	local groundZ = IsValid(lp) and lp:GetPos().z or 0
	local trace = util.TraceLine({ start = Vector(wx, wy, groundZ + 16000), endpos = Vector(wx, wy, groundZ - 16000), mask = MASK_SOLID_BRUSHONLY })
	if trace.Hit then groundZ = trace.HitPos.z end
	local atArgs = string.format("%d %d %d", wx, wy, groundZ)
	local menu = DermaMenu()
	menu:AddOption(LT("Fire mission here (%d supply)", STRIKE_COST.he), function() RunConsoleCommand("tw_strike", "he", unpack(string.Explode(" ", atArgs))) end)
	menu:AddOption(LT("Smoke screen here (%d supply)", STRIKE_COST.smoke), function() RunConsoleCommand("tw_strike", "smoke", unpack(string.Explode(" ", atArgs))) end)
	menu:AddSpacer()
	menu:AddOption(LT("Request an infantry escort (again: dismiss it)"), function() RunConsoleCommand("tw_request_escort") end)
	menu:AddOption(LT("Request a wingman vehicle (again: dismiss it)"), function() RunConsoleCommand("tw_request_armor") end)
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

local function Ring(x, y, radius, segs, from, to, red, green, blue, alpha)
	surface.SetDrawColor(red, green, blue, alpha)
	local step = (to - from) / segs
	local ringAngle = from
	local px, py = x + math.cos(ringAngle) * radius, y + math.sin(ringAngle) * radius
	for _ = 1, segs do
		ringAngle = ringAngle + step
		local nx, ny = x + math.cos(ringAngle) * radius, y + math.sin(ringAngle) * radius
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
	local scale = size / (2 * half)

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

	-- Region grid: the lines between regions, lettered across and numbered by row, as the regions are named.
	local sec, secCol = TW.Territory.Sec, self.SecCol
	local step = TW.Territory.BLOCK * sec.Size
	if sec.N > 0 and step > 0 and half * 2 / step < GRID_MAX then
		surface.SetDrawColor(C.Line.r, C.Line.g, C.Line.b, 90)
		for col = math.floor((cx - half - sec.X0) / step), math.floor((cx + half - sec.X0) / step) do
			local x = WM.ToView(cx, cy, half, size, sec.X0 + col * step, cy)
			if x > 0 then surface.DrawLine(ox + x, oy, ox + x, oy + size) end
			local mid = WM.ToView(cx, cy, half, size, sec.X0 + (col + 0.5) * step, cy)
			if col >= 0 and mid > 0 and mid < size then UI.Text(col < 26 and string.char(65 + col) or "Z" .. col, "TWUI.Caps", ox + mid, oy + 4, C.Faint, TEXT_ALIGN_CENTER) end
		end
		for row = math.floor((cy - half - sec.Y0) / step), math.floor((cy + half - sec.Y0) / step) do
			local _, y = WM.ToView(cx, cy, half, size, cx, sec.Y0 + row * step)
			if y < size then surface.DrawLine(ox, oy + y, ox + size, oy + y) end
			local _, mid = WM.ToView(cx, cy, half, size, cx, sec.Y0 + (row + 0.5) * step)
			if row >= 0 and mid > 0 and mid < size then UI.Text(tostring(row + 1), "TWUI.Caps", ox + 6, oy + mid, C.Faint, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER) end
		end
	end

	-- Territory: each held cell tinted its holder's colour, stronger the more it is worth; unheld cells worth more
	-- than plain ground show faintly.
	if secCol then
		for i = 1, sec.N do
			local col, extra = secCol[sec.Owner[i]], (sec.Val and sec.Val[i] or 1) - 1
			if col or extra > 0 then
				local wx, wy = sec.X0 + sec.Gx[i] * sec.Size, sec.Y0 + sec.Gy[i] * sec.Size
				local x0, y0 = WM.ToView(cx, cy, half, size, wx, wy + sec.Size)
				local x1, y1 = WM.ToView(cx, cy, half, size, wx + sec.Size, wy)
				x0, y0, x1, y1 = math.floor(x0), math.floor(y0), math.floor(x1), math.floor(y1)
				if col then surface.SetDrawColor(col.r, col.g, col.b, 35 + 15 * extra) else surface.SetDrawColor(220, 220, 220, 10 * extra) end
				surface.DrawRect(ox + x0, oy + y0, x1 - x0, y1 - y0)
			end
		end
	end

	-- Strikes: a pulsing red ring for a barrage, a grey disc ring for smoke, until they end.
	local pulse = 0.5 + 0.5 * math.sin(now * 6)
	local strikes = WM.Strikes
	for i = 1, WM.Live(strikes, now) do
		local strike = strikes[i]
		local x, y = WM.ToView(cx, cy, half, size, strike.X, strike.Y)
		local radius = math.max(strike.R * scale, 5)
		if strike.Kind == 1 then Ring(ox + x, oy + y, radius, 24, 0, 6.2832, 255, 80, 60, 120 + 120 * pulse)
		else Ring(ox + x, oy + y, radius, 24, 0, 6.2832, 200, 200, 195, 170) end
	end

	-- The side's contract target (sv_contract.lua): a pulsing gold ring.
	local lp = LocalPlayer()
	local contractPos = IsValid(lp) and lp:GetNW2Vector("TW_Contract", vector_origin)
	if contractPos and (contractPos.x ~= 0 or contractPos.y ~= 0) then
		local x, y = WM.ToView(cx, cy, half, size, contractPos.x, contractPos.y)
		Ring(ox + x, oy + y, 9 + 3 * pulse, 16, 0, 6.2832, 255, 200, 60, 255)
	end
	-- The supply drop (sv_drop.lua): a pale gold double ring.
	local dropPos = GetGlobal2Vector("TW_Drop", vector_origin)
	if dropPos.x ~= 0 or dropPos.y ~= 0 then
		local x, y = WM.ToView(cx, cy, half, size, dropPos.x, dropPos.y)
		Ring(ox + x, oy + y, 7, 16, 0, 6.2832, 255, 230, 140, 255)
		Ring(ox + x, oy + y, 12 + 2 * pulse, 16, 0, 6.2832, 255, 230, 140, 160)
	end
	-- Fortifications (sv_fort.lua, NW2 TW_Fort): a grey bar along each barrier; the list is refreshed every 2 s.
	if RealTime() >= (WM.FortAt or 0) and ents.FindByModel then
		WM.FortAt = RealTime() + 2
		local list, fortCount = WM.Forts or {}, 0
		for _, ent in ipairs(ents.FindByModel(FORT_MODEL)) do if ent:GetNW2Bool("TW_Fort", false) then fortCount = fortCount + 1 list[fortCount] = ent end end
		for i = fortCount + 1, #list do list[i] = nil end
		WM.Forts = list
		local mines, mineCount = WM.MineList or {}, 0
		for _, ent in ipairs(ents.FindByModel(MINE_MODEL)) do if ent:GetNW2Bool("TW_Mine", false) then mineCount = mineCount + 1 mines[mineCount] = ent end end
		for i = mineCount + 1, #mines do mines[i] = nil end
		WM.MineList = mines
	end
	-- Mines (sv_fort.lua): a small square in the colour of the side that laid it. Wrecks (sv_drop.lua salvage): a cross.
	for _, ent in ipairs(WM.MineList or {}) do
		if IsValid(ent) then
			local mineBase, pos = ent:GetNW2Entity("TW_MineBase"), ent:GetPos()
			local colorObj = IsValid(mineBase) and mineBase.GetColorObj and mineBase:GetColorObj()
			surface.SetDrawColor(colorObj and colorObj.r or 200, colorObj and colorObj.g or 200, colorObj and colorObj.b or 200, 220)
			local x, y = WM.ToView(cx, cy, half, size, pos.x, pos.y)
			surface.DrawRect(ox + x - 1.5, oy + y - 1.5, 3, 3)
		end
	end
	local wreckText = GetGlobal2String("TW_Wrecks", "")
	if wreckText ~= WM.WreckSrc then WM.WreckSrc, WM.Wx, WM.Wy = wreckText, WM.Wrecks(wreckText) end
	surface.SetDrawColor(210, 130, 60, 230)
	for i = 1, #(WM.Wx or {}) do
		local x, y = WM.ToView(cx, cy, half, size, WM.Wx[i], WM.Wy[i])
		x, y = ox + x, oy + y
		surface.DrawLine(x - 4, y - 4, x + 4, y + 4)
		surface.DrawLine(x - 4, y + 4, x + 4, y - 4)
	end
	surface.SetDrawColor(150, 150, 140, 255)
	for _, ent in ipairs(WM.Forts or {}) do
		if IsValid(ent) then
			local pos, right = ent:GetPos(), ent:GetRight()
			local x1, y1 = WM.ToView(cx, cy, half, size, pos.x - right.x * 50, pos.y - right.y * 50)
			local x2, y2 = WM.ToView(cx, cy, half, size, pos.x + right.x * 50, pos.y + right.y * 50)
			surface.DrawLine(ox + x1, oy + y1, ox + x2, oy + y2)
			surface.DrawLine(ox + x1, oy + y1 + 1, ox + x2, oy + y2 + 1)
		end
	end

	-- Regions: owner-tinted disc at the heart, the challenger's share as a ring in its colour, a pulse while another side
	-- holds part of a held region, the assault tag, name.
	for i = 1, self.Nz do
		local x, y = WM.ToView(cx, cy, half, size, self.Zx[i], self.Zy[i])
		x, y = ox + x, oy + y
		local radius = math.max(self.Zr[i] * scale, 6)
		local col = self.Zcol[i]
		surface.SetMaterial(Disc)
		surface.SetDrawColor(col.r, col.g, col.b, 55)
		surface.DrawTexturedRect(x - radius, y - radius, radius * 2, radius * 2)
		Ring(x, y, radius, 32, 0, math.pi * 2, col.r, col.g, col.b, self.Zcont[i] and 120 + 135 * pulse or 200)
		local cap, prog = self.Zcap[i], self.Zprog[i]
		if cap and prog > 0 and prog < 1 then Ring(x, y, radius + 3, 32, -math.pi / 2, -math.pi / 2 + prog * math.pi * 2, cap.r, cap.g, cap.b, 255) end
		if self.Zent[i] == self.Sel then UI.Brackets(x - radius - 6, y - radius - 6, radius * 2 + 12, radius * 2 + 12, 6, C.Accent) end
		UI.Text(UI.Upper(self.Zname[i]), "TWUI.Caps", x, y + radius + 4, C.Bright, TEXT_ALIGN_CENTER)
		if self.Zhot[i] then UI.Text(UI.Upper(LT("Assault")), "TWUI.Caps", x, y - radius - 16, C.Warn, TEXT_ALIGN_CENTER) end
	end

	-- Bases.
	for i = 1, self.Nb do
		local x, y = WM.ToView(cx, cy, half, size, self.Bx[i], self.By[i])
		x, y = ox + x, oy + y
		local col = self.Bcol[i]
		UI.Rect(x - 8, y - 8, 16, 16, C.Ink)
		surface.SetDrawColor(col.r, col.g, col.b, 255)
		surface.DrawRect(x - 6, y - 6, 12, 12)
		UI.Text(self.Bname[i], "TWUI.Button", x, y - 12, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
	end

	-- Engagement lines between units in a firefight, flickering like tracer fire.
	local hudData = TW.HudData
	local units = hudData and hudData.Us
	if units then
		for lineIndex = 1, self.Ne do
			local unitA, unitB = self.Ea[lineIndex], self.Eb[lineIndex]
			if unitA <= units.N and unitB <= units.N then
				local x0, y0 = WM.ToView(cx, cy, half, size, units.X[unitA], units.Y[unitA])
				local x1, y1 = WM.ToView(cx, cy, half, size, units.X[unitB], units.Y[unitB])
				surface.SetDrawColor(C.Warn.r, C.Warn.g, C.Warn.b, 60 + 120 * (0.5 + 0.5 * math.sin(now * 13 + lineIndex)))
				surface.DrawLine(ox + x0, oy + y0, ox + x1, oy + y1)
			end
		end
		-- Units: a diamond per vehicle, a dot per squad, in the side's colour; dim when badly hurt; a ring when engaged.
		draw.NoTexture()
		for i = 1, units.N do
			local x, y = WM.ToView(cx, cy, half, size, units.X[i], units.Y[i])
			x, y = ox + x, oy + y
			local col = self.SideCol[units.B[i]] or C.Dim
			local alpha = units.HP[i] < 0.35 and 150 or 255
			if units.Role[i] == 0 then
				surface.SetDrawColor(0, 0, 0, alpha)
				surface.DrawRect(x - 3, y - 3, 6, 6)
				surface.SetDrawColor(col.r, col.g, col.b, alpha)
				surface.DrawRect(x - 2, y - 2, 4, 4)
			else
				surface.SetDrawColor(0, 0, 0, alpha)
				surface.DrawTexturedRectRotated(x, y, 11, 11, 45)
				surface.SetDrawColor(col.r, col.g, col.b, alpha)
				surface.DrawTexturedRectRotated(x, y, 8, 8, 45)
			end
			if units.Eng[i] then Ring(x, y, 8, 12, 0, math.pi * 2, C.Warn.r, C.Warn.g, C.Warn.b, 255 * pulse) end
		end
	end

	-- Players: you as an arrow along your view, others as a white dot with a name.
	local lp = LocalPlayer()
	for _, ply in ipairs(player.GetAll()) do
		local pos = ply:GetPos()
		local x, y = WM.ToView(cx, cy, half, size, pos.x, pos.y)
		x, y = ox + x, oy + y
		if ply == lp then
			local yaw = math.rad(ply:EyeAngles().y)
			local dirX, dirY = math.cos(yaw), -math.sin(yaw) -- screen y grows south
			local poly = self.Poly
			poly[1].x, poly[1].y = x + dirX * 11, y + dirY * 11
			poly[2].x, poly[2].y = x - dirX * 7 - dirY * 7, y - dirY * 7 + dirX * 7
			poly[3].x, poly[3].y = x - dirX * 7 + dirY * 7, y - dirY * 7 - dirX * 7
			draw.NoTexture()
			surface.SetDrawColor(C.Accent.r, C.Accent.g, C.Accent.b, 255)
			surface.DrawPoly(poly)
		else
			UI.Rect(x - 2, y - 2, 5, 5, C.Bright)
			UI.Text(ply:Nick(), "TWUI.Caps", x + 6, y, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
	end

	render.SetScissorRect(0, 0, 0, 0, false)
	UI.Brackets(ox, oy, size, size, 14, C.Accent)

	-- Hover card.
	local mx, my = self:CursorPos()
	if self:IsHovered() and not self.Dragged then
		local hoverKind, hoverIndex = self:HoverAt(mx, my)
		local title, sub
		if hoverKind == "u" then title, sub = units.Label[hoverIndex], string.format("%d%%", math.floor(units.HP[hoverIndex] * 100 + 0.5))
		elseif hoverKind == "b" then title, sub = self.Bname[hoverIndex], LT("Base")
		elseif hoverKind == "z" then
			title = UI.Upper(self.Zname[hoverIndex])
			sub = self.Zcont[hoverIndex] and LT("Contested") or LT("Click to select")
		end
		if title then
			surface.SetFont("TWUI.Body")
			local textW = surface.GetTextSize(title)
			local bw, bh = math.max(textW, 90) + 20, 46
			local bx, by = math.min(mx + 16, w - bw - 4), math.min(my + 16, h - bh - 4)
			UI.RectA(bx, by, bw, bh, C.Panel, 240)
			UI.Outline(bx, by, bw, bh, C.Line)
			UI.Text(title, "TWUI.Body", bx + 10, by + 6, C.Bright)
			UI.Text(sub, "TWUI.Caps", bx + 10, by + 27, C.Dim)
		end
	end
	UI.Text(UI.Upper(LT("Scroll to zoom - drag to pan - double-click to fit - click a region")), "TWUI.Caps", ox + 8, oy + size - 8, C.Faint, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
	return true
end

vgui.Register("TWUI_WarMap", PANEL, "DPanel")
