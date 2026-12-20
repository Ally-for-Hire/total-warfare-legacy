-- The projected look (the notices, reason tags and nameplates draw with it): light thrown into the world by field projectors that only
-- half work. A panel hangs in space over what it describes, tied to it by its projector's beam; what must be read at any
-- distance is a faint light where it stands, and the few things read from the screen are thin, clean 2D lines. The
-- projection is its own light: fog never greys it; a panel fades by distance instead (Handover), its projector's light never does. Everything flickers a little, never more than DIP_HZ dips a second and never
-- below DIP_LOW brightness (no strobe). tw_hud_calm 1 holds it all still; tw_hud_contrast 1 puts solid backing behind
-- every word and drops the scanlines.
TW = TW or {}
local H = TW.Holo or {}
TW.Holo = H
local floor, sin, min, max = math.floor, math.sin, math.min, math.max

H.DIP_HZ, H.DIP_CHANCE, H.DIP_LOW = 2.5, 0.06, 0.45
H.TEAR_HZ, H.TEAR_CHANCE = 6, 0.035

--- A repeatable 0..1 from N.
function H.Hash(n)
	local x = sin(n * 12.9898 + 78.233) * 43758.5453
	return x - floor(x)
end
--- Brightness 0..1 of element Seed at time T: a slow hum and, now and then, a dip. Calm: steady.
function H.Flicker(seed, t, calm)
	if calm then return 0.95 end
	local hum = 0.9 + 0.05 * sin(t * 7.3 + seed) + 0.05 * sin(t * 2.1 + seed * 2.7)
	if H.Hash(floor(t * H.DIP_HZ) * 131 + seed * 977) < H.DIP_CHANCE then hum = hum * H.DIP_LOW end
	return min(1, max(0, hum))
end
--- A torn band of element Seed at time T: its sideways shift in px and its top as a share of the height; 0, 0 when whole.
function H.Tear(seed, t, calm)
	if calm then return 0, 0 end
	local slot = floor(t * H.TEAR_HZ)
	if H.Hash(slot * 71 + seed * 313) >= H.TEAR_CHANCE then return 0, 0 end
	return (H.Hash(slot + seed) - 0.5) * 16, H.Hash(slot * 3 + seed)
end
--- World scale of a panel Dist away: true size up close, growing with distance so its words stay readable.
function H.PanelScale(dist, base, near)
	return base * max(1, (dist or 0) / near)
end

--- How much of a panel shows at Dist: all of it up to the last quarter before Near, fading to nothing at Near.
function H.Handover(dist, near)
	return math.Clamp((near - dist) / (near * 0.25), 0, 1)
end
--- A far light's slow pulse 0..1 (a 2.6 s breath, never a flash); calm: steady.
function H.Pulse(seed, t, calm)
	if calm then return 0.7 end
	return 0.45 + 0.55 * (0.5 + 0.5 * sin(t * 2.4 + seed)) * H.Flicker(seed, t, false)
end
--- V moved toward Target by at most Rate per second over Dt: a fade that never jumps.
function H.Approach(v, target, dt, rate)
	local step = rate * math.max(0, dt)
	if v < target then return math.min(target, v + step) end
	return math.max(target, v - step)
end

if not CLIENT then return end

local CCV = TW.ClientCV
H.LIGHT = { 170, 228, 255 } -- the projectors' own light
H.WARN = { 255, 176, 72 }
local GLOW = Material("sprites/light_glow02_add")
local LineCol, SpriteCol, Ang = Color(255, 255, 255), Color(255, 255, 255), Angle()

function H.Calm() return CCV.HudCalm and CCV.HudCalm:GetBool() end
function H.Contrast() return CCV.HudContrast and CCV.HudContrast:GetBool() end
local function Scale() return math.Clamp(CCV.HudScale and CCV.HudScale:GetFloat() or 1, 0.75, 2) end

function H.Fonts()
	local s, height = Scale(), ScrH()
	surface.CreateFont("TW_HoloBig", { font = "Roboto Condensed", size = floor(60 * s), weight = 500, extended = true })
	surface.CreateFont("TW_HoloMid", { font = "Roboto Condensed", size = floor(32 * s), weight = 400, extended = true })
	surface.CreateFont("TW_HoloSmall", { font = "Roboto", size = floor(24 * s), weight = 400, extended = true })
	surface.CreateFont("TW_SleekBig", { font = "Roboto Condensed", size = floor(max(20, height / 34) * s), weight = 300, extended = true })
	surface.CreateFont("TW_SleekSmall", { font = "Roboto", size = floor(max(13, height / 74) * s), weight = 400, extended = true })
	surface.CreateFont("TW_SleekCaps", { font = "Roboto Condensed", size = floor(max(12, height / 72) * s), weight = 600, extended = true })
end
H.Fonts()
hook.Add("OnScreenSizeChanged", "TW_HoloFonts", function() H.Fonts() end)
if cvars and cvars.AddChangeCallback then cvars.AddChangeCallback("tw_hud_scale", function() H.Fonts() end, "TW_HoloFonts") end

-- Whether a panel can be seen: a sight line from the eye to it, past Ent (what it hangs over) and the player, thrown at
-- most SEEN_HZ times a second each; the answer fades in or out over SEEN_FADE seconds.
local SEEN_HZ, SEEN_FADE = 10, 0.25
local SeenFilter = {}
local SeenTr, SeenState = { mask = MASK_OPAQUE, output = {}, filter = SeenFilter }, setmetatable({}, { __mode = "k" })
function H.Seen(key, ent, at)
	local now = RealTime()
	local state = SeenState[key]
	if not state then state = { V = 0, Next = 0, Clear = false, At = now } SeenState[key] = state end
	if now >= state.Next then
		state.Next = now + 1 / SEEN_HZ
		SeenTr.start, SeenTr.endpos, SeenFilter[1], SeenFilter[2] = EyePos(), at, LocalPlayer(), ent
		util.TraceLine(SeenTr)
		state.Clear = not SeenTr.output.Hit
	end
	state.V = H.Approach(state.V, state.Clear and 1 or 0, now - state.At, 1 / SEEN_FADE)
	state.At = now
	return state.V
end

--- Light from a projector: a line in the world.
function H.Beam(from, to, r, g, b, a)
	LineCol.r, LineCol.g, LineCol.b, LineCol.a = r, g, b, a
	render.DrawLine(from, to, LineCol, true) -- depth-tested: the world hides the beam
end
--- The projector itself: a soft point of light.
function H.Emitter(pos, r, g, b, a, size)
	SpriteCol.r, SpriteCol.g, SpriteCol.b, SpriteCol.a = r, g, b, a
	render.SetMaterial(GLOW)
	render.DrawSprite(pos, size, size, SpriteCol)
end

--- Start drawing a panel standing upright at Pos, turned to face the eye. Light adds to what is behind it.
--- OnTop: drawn whole over what stands in front (leaves never slice it); pair it with Seen so a wall still hides it.
function H.Begin3D(pos, scale, onTop)
	Ang:SetUnpacked(0, EyeAngles().y - 90, 90)
	cam.Start3D2D(pos, Ang, scale)
	if onTop then cam.IgnoreZ(true) end
	if not H.Contrast() then render.OverrideBlend(true, BLEND_SRC_ALPHA, BLEND_ONE, BLENDFUNC_ADD) end
end
function H.End3D()
	cam.IgnoreZ(false)
	render.OverrideBlend(false)
	cam.End3D2D()
end

--- Text that is light: a faint colour fringe either side unless calm or high contrast; a dark plate under it if high contrast.
function H.Text(text, font, x, y, r, g, b, a, alignX)
	surface.SetFont(font)
	local w, h = surface.GetTextSize(text)
	local left = alignX == 1 and x - w / 2 or alignX == 2 and x - w or x
	if H.Contrast() then
		surface.SetDrawColor(0, 0, 0, 230)
		surface.DrawRect(left - 4, y - 2, w + 8, h + 4)
		a = 255
	elseif not H.Calm() then
		surface.SetTextColor(255, 70, 70, a * 0.22)
		surface.SetTextPos(left + 2, y)
		surface.DrawText(text)
		surface.SetTextColor(70, 150, 255, a * 0.22)
		surface.SetTextPos(left - 2, y)
		surface.DrawText(text)
	end
	surface.SetTextColor(r, g, b, a)
	surface.SetTextPos(left, y)
	surface.DrawText(text)
	return w, h
end

--- A projected plate W x H centred on the panel's origin: faint fill, corner brackets, drifting scanlines.
function H.Plate(w, h, r, g, b, a, t)
	local x, y = -w / 2, -h / 2
	if H.Contrast() then
		surface.SetDrawColor(0, 0, 0, 220)
		surface.DrawRect(x, y, w, h)
	else
		surface.SetDrawColor(r * 0.3, g * 0.3, b * 0.3, a * 0.5)
		surface.DrawRect(x, y, w, h)
		local drift = H.Calm() and 0 or floor(t * 12) % 4
		surface.SetDrawColor(r, g, b, a * 0.07)
		for line = y + drift, y + h - 1, 4 do surface.DrawRect(x, line, w, 1) end
	end
	local arm = min(w, h) * 0.18
	surface.SetDrawColor(r, g, b, a)
	surface.DrawRect(x, y, arm, 2) surface.DrawRect(x, y, 2, arm)
	surface.DrawRect(x + w - arm, y, arm, 2) surface.DrawRect(x + w - 2, y, 2, arm)
	surface.DrawRect(x, y + h - 2, arm, 2) surface.DrawRect(x, y + h - arm, 2, arm)
	surface.DrawRect(x + w - arm, y + h - 2, arm, 2) surface.DrawRect(x + w - 2, y + h - arm, 2, arm)
end

--- A thin bar: the track, then Share of it lit.
function H.Bar(x, y, w, share, r, g, b, a)
	surface.SetDrawColor(r, g, b, a * 0.25)
	surface.DrawRect(x, y, w, 2)
	surface.SetDrawColor(r, g, b, a)
	surface.DrawRect(x, y - 1, w * math.Clamp(share, 0, 1), 4)
end

--- A clean 2D word for the screen: a soft dark edge only, or a plate in high contrast.
function H.Text2D(text, font, x, y, r, g, b, a, alignX)
	surface.SetFont(font)
	local w, h = surface.GetTextSize(text)
	local left = alignX == 1 and x - w / 2 or alignX == 2 and x - w or x
	if H.Contrast() then
		surface.SetDrawColor(0, 0, 0, 230)
		surface.DrawRect(left - 5, y - 2, w + 10, h + 4)
		a = 255
	else
		surface.SetTextColor(0, 0, 0, a * 0.55)
		surface.SetTextPos(left + 1, y + 1)
		surface.DrawText(text)
	end
	surface.SetTextColor(r, g, b, a)
	surface.SetTextPos(left, y)
	surface.DrawText(text)
	return w, h
end
