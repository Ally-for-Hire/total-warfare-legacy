-- PB debug overlay client: draws the frames sv_debug_overlay.lua sends to superadmins (pb_debug_overlay <layers>).
-- Hooks exist only while an overlay is active; an empty frame (mask 0) removes them. Never runs for normal players.

local debugLog = PB.DebugLog
local NET = "pb_debug_ov"
local Frame

local reader = { UInt = net.ReadUInt, Float = net.ReadFloat, String = net.ReadString, Bool = net.ReadBool }
local WHITE, RED, GREEN, ORANGE, CYAN = Color(255, 255, 255), Color(255, 60, 60), Color(80, 255, 80), Color(255, 160, 40), Color(80, 220, 255)
local NAV_OK, NAV_BAD = Color(90, 160, 255, 120), Color(255, 40, 200)
local ColCache = {}

local function Col(rgb)
	local key = rgb[1] * 65536 + rgb[2] * 256 + rgb[3]
	local out = ColCache[key]
	if not out then out = Color(rgb[1], rgb[2], rgb[3]) ColCache[key] = out end
	return out
end

local function Draw3D()
	local frame = Frame
	if not frame then return end
	render.SetColorMaterial()
	for _, path in ipairs(frame.paths or {}) do
		local pts = path.Pts
		for i = 2, #pts do render.DrawLine(pts[i - 1], pts[i], CYAN, true) end
	end
	for _, unit in ipairs(frame.units or {}) do
		if unit.Tgt then render.DrawLine(unit.Pos, unit.Tgt, RED, true) end
	end
	local nav = frame.nav
	if nav then
		for _, edge in ipairs(nav.Edges) do
			local fromPos, toPos = nav.Nodes[edge[1]], nav.Nodes[edge[2]]
			if fromPos and toPos then render.DrawLine(fromPos, toPos, edge[3] and NAV_BAD or NAV_OK, true) end
		end
	end
	for _, zone in ipairs(frame.zones or {}) do render.DrawWireframeSphere(zone.Pos, zone.Radius, 16, 4, Col(zone.Col), true) end
	for _, spot in ipairs(frame.spawn or {}) do render.DrawWireframeSphere(spot.Pos, 24, 6, 4, spot.Ok and GREEN or RED, true) end
	for _, missile in ipairs(frame.missiles or {}) do
		render.DrawWireframeSphere(missile.Pos, 16, 6, 4, ORANGE, true)
		if missile.Tgt then render.DrawLine(missile.Pos, missile.Tgt, ORANGE, true) end
	end
end

local function Label(pos, text, color, y)
	local screen = pos:ToScreen()
	if screen.visible then draw.SimpleTextOutlined(text, "DermaDefault", screen.x, screen.y + (y or 0), color, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 1, color_black) end
end

local function Draw2D()
	local frame = Frame
	if not frame then return end
	for _, unit in ipairs(frame.units or {}) do Label(unit.Pos, unit.Label, Col(unit.Col)) end
	for _, zone in ipairs(frame.zones or {}) do Label(zone.Pos, zone.Label, Col(zone.Col)) end
	for _, plan in ipairs(frame.plan or {}) do Label(plan.Pos, plan.Label, Col(plan.Col)) end
	local me = LocalPlayer():GetPos()
	for _, spot in ipairs(frame.spawn or {}) do
		if not spot.Ok and spot.Pos:DistToSqr(me) < 2500 * 2500 then Label(spot.Pos, spot.Label, RED, -10) end
	end
	draw.SimpleTextOutlined("PB debug overlay (pb_debug_overlay off)", "DermaDefault", 10, ScrH() * 0.3, WHITE, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP, 1, color_black)
end

net.Receive(NET, function()
	local ok, frame = pcall(debugLog.UnpackOverlay, reader, Vector)
	if not ok or frame.Mask == 0 then
		Frame = nil
		hook.Remove("PostDrawTranslucentRenderables", "PB_DebugOverlay")
		hook.Remove("HUDPaint", "PB_DebugOverlay")
		return
	end
	if not Frame then
		hook.Add("PostDrawTranslucentRenderables", "PB_DebugOverlay", function(depth, sky) if not depth and not sky then Draw3D() end end)
		hook.Add("HUDPaint", "PB_DebugOverlay", Draw2D)
	end
	Frame = frame
end)
