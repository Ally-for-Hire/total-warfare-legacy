-- PB debug overlay client: draws the frames sv_debug_overlay.lua sends to superadmins (pb_debug_overlay <layers>).
-- Hooks exist only while an overlay is active; an empty frame (mask 0) removes them. Never runs for normal players.

local D = PB.DebugLog
local NET = "pb_debug_ov"
local Frame

local R = { UInt = net.ReadUInt, Float = net.ReadFloat, String = net.ReadString, Bool = net.ReadBool }
local WHITE, RED, GREEN, ORANGE, CYAN = Color(255, 255, 255), Color(255, 60, 60), Color(80, 255, 80), Color(255, 160, 40), Color(80, 220, 255)
local NAV_OK, NAV_BAD = Color(90, 160, 255, 120), Color(255, 40, 200)
local ColCache = {}

local function Col(C)
	local K = C[1] * 65536 + C[2] * 256 + C[3]
	local Out = ColCache[K]
	if not Out then Out = Color(C[1], C[2], C[3]) ColCache[K] = Out end
	return Out
end

local function Draw3D()
	local F = Frame
	if not F then return end
	render.SetColorMaterial()
	for _, P in ipairs(F.paths or {}) do
		local Pts = P.Pts
		for I = 2, #Pts do render.DrawLine(Pts[I - 1], Pts[I], CYAN, true) end
	end
	for _, U in ipairs(F.units or {}) do
		if U.Tgt then render.DrawLine(U.Pos, U.Tgt, RED, true) end
	end
	local Nav = F.nav
	if Nav then
		for _, E in ipairs(Nav.Edges) do
			local A, B = Nav.Nodes[E[1]], Nav.Nodes[E[2]]
			if A and B then render.DrawLine(A, B, E[3] and NAV_BAD or NAV_OK, true) end
		end
	end
	for _, Z in ipairs(F.zones or {}) do render.DrawWireframeSphere(Z.Pos, Z.Radius, 16, 4, Col(Z.Col), true) end
	for _, S in ipairs(F.spawn or {}) do render.DrawWireframeSphere(S.Pos, 24, 6, 4, S.Ok and GREEN or RED, true) end
	for _, M in ipairs(F.missiles or {}) do
		render.DrawWireframeSphere(M.Pos, 16, 6, 4, ORANGE, true)
		if M.Tgt then render.DrawLine(M.Pos, M.Tgt, ORANGE, true) end
	end
end

local function Label(Pos, Text, C, Y)
	local S = Pos:ToScreen()
	if S.visible then draw.SimpleTextOutlined(Text, "DermaDefault", S.x, S.y + (Y or 0), C, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 1, color_black) end
end

local function Draw2D()
	local F = Frame
	if not F then return end
	for _, U in ipairs(F.units or {}) do Label(U.Pos, U.Label, Col(U.Col)) end
	for _, Z in ipairs(F.zones or {}) do Label(Z.Pos, Z.Label, Col(Z.Col)) end
	for _, P in ipairs(F.plan or {}) do Label(P.Pos, P.Label, Col(P.Col)) end
	local Me = LocalPlayer():GetPos()
	for _, S in ipairs(F.spawn or {}) do
		if not S.Ok and S.Pos:DistToSqr(Me) < 2500 * 2500 then Label(S.Pos, S.Label, RED, -10) end
	end
	draw.SimpleTextOutlined("PB debug overlay (pb_debug_overlay off)", "DermaDefault", 10, ScrH() * 0.3, WHITE, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP, 1, color_black)
end

net.Receive(NET, function()
	local Ok, F = pcall(D.UnpackOverlay, R, Vector)
	if not Ok or F.Mask == 0 then
		Frame = nil
		hook.Remove("PostDrawTranslucentRenderables", "PB_DebugOverlay")
		hook.Remove("HUDPaint", "PB_DebugOverlay")
		return
	end
	if not Frame then
		hook.Add("PostDrawTranslucentRenderables", "PB_DebugOverlay", function(Depth, Sky) if not Depth and not Sky then Draw3D() end end)
		hook.Add("HUDPaint", "PB_DebugOverlay", Draw2D)
	end
	Frame = F
end)
