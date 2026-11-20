-- PB debug overlay client: draws the frames sv_debug_overlay.lua sends to superadmins (pb_debug_overlay <layers>).
-- Hooks exist only while an overlay is active; an empty frame (mask 0) removes them. Never runs for normal players.

local D = PB.DebugLog
local NET = "pb_debug_ov"
local Frame

local R = { UInt = net.ReadUInt, Float = net.ReadFloat, String = net.ReadString, Bool = net.ReadBool }
local WHITE, RED, GREEN, ORANGE, CYAN = Color(255, 255, 255), Color(255, 60, 60), Color(80, 255, 80), Color(255, 160, 40), Color(80, 220, 255)
local NAV_OK, NAV_BAD = Color(90, 160, 255, 120), Color(255, 40, 200)
local ColCache = {}

local function Col(c)
	local k = c[1] * 65536 + c[2] * 256 + c[3]
	local out = ColCache[k]
	if not out then out = Color(c[1], c[2], c[3]) ColCache[k] = out end
	return out
end

local function Draw3D()
	local f = Frame
	if not f then return end
	render.SetColorMaterial()
	for _, p in ipairs(f.paths or {}) do
		local pts = p.Pts
		for i = 2, #pts do render.DrawLine(pts[i - 1], pts[i], CYAN, true) end
	end
	for _, u in ipairs(f.units or {}) do
		if u.Tgt then render.DrawLine(u.Pos, u.Tgt, RED, true) end
	end
	local nav = f.nav
	if nav then
		for _, e in ipairs(nav.Edges) do
			local a, b = nav.Nodes[e[1]], nav.Nodes[e[2]]
			if a and b then render.DrawLine(a, b, e[3] and NAV_BAD or NAV_OK, true) end
		end
	end
	for _, z in ipairs(f.zones or {}) do render.DrawWireframeSphere(z.Pos, z.Radius, 16, 4, Col(z.Col), true) end
	for _, s in ipairs(f.spawn or {}) do render.DrawWireframeSphere(s.Pos, 24, 6, 4, s.Ok and GREEN or RED, true) end
	for _, m in ipairs(f.missiles or {}) do
		render.DrawWireframeSphere(m.Pos, 16, 6, 4, ORANGE, true)
		if m.Tgt then render.DrawLine(m.Pos, m.Tgt, ORANGE, true) end
	end
end

local function Label(pos, text, c, y)
	local s = pos:ToScreen()
	if s.visible then draw.SimpleTextOutlined(text, "DermaDefault", s.x, s.y + (y or 0), c, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 1, color_black) end
end

local function Draw2D()
	local f = Frame
	if not f then return end
	for _, u in ipairs(f.units or {}) do Label(u.Pos, u.Label, Col(u.Col)) end
	for _, z in ipairs(f.zones or {}) do Label(z.Pos, z.Label, Col(z.Col)) end
	for _, p in ipairs(f.plan or {}) do Label(p.Pos, p.Label, Col(p.Col)) end
	local me = LocalPlayer():GetPos()
	for _, s in ipairs(f.spawn or {}) do
		if not s.Ok and s.Pos:DistToSqr(me) < 2500 * 2500 then Label(s.Pos, s.Label, RED, -10) end
	end
	draw.SimpleTextOutlined("PB debug overlay (pb_debug_overlay off)", "DermaDefault", 10, ScrH() * 0.3, WHITE, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP, 1, color_black)
end

net.Receive(NET, function()
	local ok, f = pcall(D.UnpackOverlay, R, Vector)
	if not ok or f.Mask == 0 then
		Frame = nil
		hook.Remove("PostDrawTranslucentRenderables", "PB_DebugOverlay")
		hook.Remove("HUDPaint", "PB_DebugOverlay")
		return
	end
	if not Frame then
		hook.Add("PostDrawTranslucentRenderables", "PB_DebugOverlay", function(depth, sky) if not depth and not sky then Draw3D() end end)
		hook.Add("HUDPaint", "PB_DebugOverlay", Draw2D)
	end
	Frame = f
end)
