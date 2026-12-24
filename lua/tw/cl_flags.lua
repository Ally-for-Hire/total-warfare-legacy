-- Flags: every vehicle flies its side's flag, and every base has a tall pole whose flag sinks as the base is broken
-- (NW2 float TW_Hold, sv_siege.lua); a badly hurt base smokes, then burns. Each side's flag is drawn once into a texture
-- (its design below, in the side's own colour) and that cloth waves in the wind, lit by the light where it hangs. Drawn
-- by each client: no entity, no collision, no armour, no mass. Sides without a design get one picked by their name.
TW = TW or {}
local Flags = TW.Flags or {}
TW.Flags = Flags

local TEX = 256
local STRIPS = 8 -- pieces a cloth bends in
local FAR = 9000 -- u: no vehicle flag past this; a base's is seen from anywhere
local WIND = Vector(-1, 0.3, 0):GetNormalized() -- one wind for every flag
local UP = Vector(0, 0, 1)
local SIDEWAYS = WIND:Cross(UP)
local VEHICLE = { Pole = 190, W = 60, H = 38, Thick = 1.5 }
local BASE = { Pole = 460, W = 170, H = 106, Thick = 5 }

-- Designs -------------------------------------------------------------------------------------------------------------
-- A design is a list of shapes laid over each other, in a unit square (0,0 top left at the pole): { "rect", colour, x, y,
-- w, h }, { "disc", colour, x, y, r } (round on the cloth), { "poly", colour, x1, y1, x2, y2, ... } (convex, any winding).
-- "side" is the side's own colour, "dark" the same at a third.
local WHITE, BLACK, GOLD, BONE = Color(235, 235, 230), Color(22, 22, 24), Color(240, 195, 70), Color(214, 205, 176)
local ASPECT = VEHICLE.W / VEHICLE.H

local function Star(colour, cx, cy, r) -- five kites from the middle: a star is not convex, its points are
	local out = {}
	for i = 0, 4 do
		local at = { colour }
		for k, turn in ipairs({ -36, 0, 36 }) do
			local a, reach = math.rad(i * 72 + turn - 90), k == 2 and r or r * 0.4
			at[#at + 1], at[#at + 2] = cx + math.cos(a) * reach / ASPECT, cy + math.sin(a) * reach
		end
		out[#out + 1] = { "poly", colour, cx, cy, unpack(at, 2) }
	end
	return out
end
local function With(shapes, more) for _, shape in ipairs(more) do shapes[#shapes + 1] = shape end return shapes end

local DESIGNS = {
	-- a blade through a broken ring
	combine = { { "rect", "dark", 0, 0, 1, 1 }, { "disc", "side", 0.5, 0.5, 0.36 }, { "disc", "dark", 0.5, 0.5, 0.26 },
		{ "poly", "dark", 0.5, 0.5, 0.78, 0.16, 0.78, 0.5 }, { "poly", WHITE, 0.46, 0.08, 0.54, 0.08, 0.52, 0.92, 0.48, 0.92 },
		{ "disc", WHITE, 0.5, 0.5, 0.1 } },
	-- the lambda
	resistance = { { "rect", BLACK, 0, 0, 1, 1 }, { "disc", "side", 0.5, 0.5, 0.42 }, { "disc", BLACK, 0.5, 0.5, 0.35 },
		{ "poly", "side", 0.41, 0.24, 0.48, 0.24, 0.63, 0.74, 0.56, 0.74 }, { "poly", "side", 0.49, 0.42, 0.53, 0.54, 0.43, 0.74, 0.36, 0.74 } },
	-- a chevron on a halved field
	civil_protection = { { "rect", BLACK, 0, 0, 1, 1 }, { "rect", "side", 0, 0, 1, 0.5 }, { "rect", WHITE, 0, 0.46, 1, 0.08 },
		{ "poly", GOLD, 0, 0.12, 0.34, 0.5, 0, 0.88 }, { "poly", BLACK, 0, 0.28, 0.2, 0.5, 0, 0.72 } },
	opfor = With({ { "rect", "side", 0, 0, 1, 1 }, { "rect", "dark", 0, 0.8, 1, 0.2 }, { "rect", GOLD, 0, 0.77, 1, 0.04 } }, Star(GOLD, 0.24, 0.37, 0.24)),
	blufor = With({ { "rect", WHITE, 0, 0, 1, 1 }, { "rect", "side", 0, 0, 1, 0.3 }, { "rect", "side", 0, 0.7, 1, 0.3 },
		{ "poly", "dark", 0, 0, 0.44, 0.5, 0, 1 } }, Star(WHITE, 0.14, 0.5, 0.17)),
	-- three claw marks
	zombies = { { "rect", "dark", 0, 0, 1, 1 }, { "poly", BONE, 0.3, 0.1, 0.36, 0.14, 0.24, 0.9, 0.2, 0.84 },
		{ "poly", BONE, 0.53, 0.06, 0.6, 0.1, 0.48, 0.96, 0.43, 0.88 }, { "poly", BONE, 0.76, 0.1, 0.82, 0.14, 0.71, 0.9, 0.66, 0.84 } },
	-- mandibles closing on an eye
	antlions = { { "rect", "side", 0, 0, 1, 1 }, { "poly", BLACK, 0.08, 0.1, 0.46, 0.42, 0.2, 0.5 }, { "poly", BLACK, 0.08, 0.9, 0.2, 0.5, 0.46, 0.58 },
		{ "poly", BLACK, 0.92, 0.1, 0.8, 0.5, 0.54, 0.42 }, { "poly", BLACK, 0.92, 0.9, 0.54, 0.58, 0.8, 0.5 }, { "disc", BLACK, 0.5, 0.5, 0.1 } },
}
local PLAIN = { -- for a side of a player's own making
	{ { "rect", "side", 0, 0, 1, 1 }, { "rect", WHITE, 0, 0.34, 1, 0.32 } },
	{ { "rect", "side", 0, 0, 1, 1 }, { "rect", WHITE, 0.28, 0, 0.12, 1 }, { "rect", WHITE, 0, 0.41, 1, 0.18 } },
	{ { "rect", "dark", 0, 0, 1, 1 }, { "poly", "side", 0, 0, 1, 0, 0, 1 } },
	{ { "rect", "side", 0, 0, 1, 1 }, { "disc", WHITE, 0.5, 0.5, 0.3 }, { "disc", "dark", 0.5, 0.5, 0.18 } },
	With({ { "rect", "side", 0, 0, 1, 1 }, { "rect", "dark", 0, 0, 0.34, 1 } }, Star(WHITE, 0.17, 0.5, 0.24)),
}

--- The design a side of this name flies: its faction's, or one of the plain ones, always the same for the same name.
function Flags.Design(name)
	local faction = TW.FactionData and TW.FactionData.ByName(name)
	local id = faction and faction.Id or string.lower((name:gsub(" %d+$", ""))) -- the clans are known by name alone here (sv_acf_clans.lua)
	return DESIGNS[id] or PLAIN[tonumber(util.CRC(name)) % #PLAIN + 1]
end

--- Points (x, y pairs from index From) as surface.DrawPoly takes them: scaled to the texture, clockwise on the screen.
function Flags.Poly(shape, from, size)
	local out, area = {}, 0
	for i = from, #shape - 1, 2 do out[#out + 1] = { x = shape[i] * size, y = shape[i + 1] * size } end
	for i, p in ipairs(out) do local q = out[i % #out + 1] area = area + p.x * q.y - q.x * p.y end
	if area < 0 then
		for i = 1, math.floor(#out / 2) do out[i], out[#out + 1 - i] = out[#out + 1 - i], out[i] end
	end
	return out
end

local function Paint(flag)
	local side = flag.Colour
	local inks = { side = side, dark = Color(side.r * 0.33, side.g * 0.33, side.b * 0.33) }
	render.PushRenderTarget(flag.Target)
	render.Clear(0, 0, 0, 255)
	cam.Start2D()
	draw.NoTexture()
	for _, shape in ipairs(flag.Design) do
		local ink = inks[shape[2]] or shape[2]
		surface.SetDrawColor(ink.r, ink.g, ink.b, 255)
		if shape[1] == "rect" then
			surface.DrawRect(math.floor(shape[3] * TEX), math.floor(shape[4] * TEX), math.ceil(shape[5] * TEX), math.ceil(shape[6] * TEX))
		elseif shape[1] == "disc" then
			local ring = {}
			for i = 0, 31 do
				local a = math.rad(i * 360 / 32)
				ring[#ring + 1], ring[#ring + 2] = shape[3] + math.cos(a) * shape[5] / ASPECT, shape[4] + math.sin(a) * shape[5]
			end
			surface.DrawPoly(Flags.Poly(ring, 1, TEX))
		else
			surface.DrawPoly(Flags.Poly(shape, 3, TEX))
		end
	end
	cam.End2D()
	render.PopRenderTarget()
end

local Made, Wanted, Count = {}, {}, 0 -- [name and colour] = flag; the ones to paint before the next frame
local function FlagFor(name, colour)
	local key = name .. colour.r .. "," .. colour.g .. "," .. colour.b
	local flag = Made[key]
	if flag then return flag end
	Count = Count + 1
	local id = "tw_flag_" .. Count .. "_" .. math.floor(SysTime())
	flag = { Design = Flags.Design(name), Colour = Color(colour.r, colour.g, colour.b), Target = GetRenderTarget(id, TEX, TEX) }
	flag.Cloth = CreateMaterial(id .. "_cloth", "UnlitGeneric", { ["$basetexture"] = flag.Target:GetName(), ["$vertexcolor"] = 1, ["$nocull"] = 1 })
	Made[key], Wanted[#Wanted + 1] = flag, flag
	return flag
end
hook.Add("PreRender", "TW_Flags", function()
	for i = #Wanted, 1, -1 do Paint(Wanted[i]) Wanted[i] = nil end
end)
hook.Add("OnScreenSizeChanged", "TW_Flags", function() for _, flag in pairs(Made) do Wanted[#Wanted + 1] = flag end end) -- textures drawn into are lost with the old screen

-- Cloth ---------------------------------------------------------------------------------------------------------------
local Steel = CreateMaterial("tw_flagpole", "UnlitGeneric", { ["$basetexture"] = "vgui/white", ["$vertexcolor"] = 1 })
local PoleInk, Top, Low, HighV = Color(0, 0, 0), Vector(), Vector(), Vector()

local function Edge(top, size, k, now, seed, light)
	local along = k / STRIPS
	local swing = math.sin(now * 4 + seed - along * 5)
	local off = SIDEWAYS * (swing * along * size.W * 0.1)
	HighV:Set(top + WIND * (along * size.W) + off - UP * (along * along * size.H * 0.12))
	Low:Set(HighV - UP * size.H)
	local shade = 0.85 + 0.15 * math.cos(now * 4 + seed - along * 5) -- the folds catch the light
	return along, math.min(255, light.x * shade), math.min(255, light.y * shade), math.min(255, light.z * shade)
end
local function Corner(pos, u, v, r, g, b)
	mesh.Position(pos) mesh.TexCoord(0, u, v) mesh.Color(r, g, b, 255) mesh.AdvanceVertex()
end

--- A pole standing at Foot with Flag at Height share of it (1 = the top).
local function Fly(flag, foot, size, height, now, seed)
	Top:Set(foot + UP * size.Pole)
	local seen = render.GetLightColor(Top) -- 0..1 a channel: never quite dark, never brighter than its own colours
	local light = Vector(math.Clamp(seen.x * 1.6, 0.25, 1) * 255, math.Clamp(seen.y * 1.6, 0.25, 1) * 255, math.Clamp(seen.z * 1.6, 0.25, 1) * 255)
	PoleInk.r, PoleInk.g, PoleInk.b = light.x * 0.6, light.y * 0.6, light.z * 0.6
	render.SetMaterial(Steel)
	render.DrawBeam(foot, Top, size.Thick, 0, 1, PoleInk)
	if not flag then return end
	Top.z = foot.z + size.H + (size.Pole - size.H) * height
	render.SetMaterial(flag.Cloth)
	mesh.Begin(MATERIAL_QUADS, STRIPS)
	for k = 1, STRIPS do
		local u, r, g, b = Edge(Top, size, k - 1, now, seed, light)
		Corner(Low, u, 1, r, g, b) Corner(HighV, u, 0, r, g, b)
		u, r, g, b = Edge(Top, size, k, now, seed, light)
		Corner(HighV, u, 0, r, g, b) Corner(Low, u, 1, r, g, b)
	end
	mesh.End()
end

local Plates = {}
timer.Create("TW_Flags", 0.5, 0, function()
	Plates = {}
	for _, plate in ipairs(ents.FindByClass("acf_baseplate")) do
		if plate:GetNW2String("TW_FlagName", "") ~= "" then Plates[#Plates + 1] = plate end
	end
end)

hook.Add("PostDrawTranslucentRenderables", "TW_Flags", function(depth, sky)
	if depth or sky then return end
	local now, eye = CurTime(), EyePos()
	for _, plate in ipairs(Plates) do
		if IsValid(plate) and not plate:IsDormant() and plate:GetPos():DistToSqr(eye) < FAR * FAR then
			local c = plate:GetNW2Vector("TW_FlagColor", vector_origin)
			Fly(FlagFor(plate:GetNW2String("TW_FlagName", ""), { r = c.x, g = c.y, b = c.z }), plate:GetPos(), VEHICLE, 1, now, plate:EntIndex())
		end
	end
	for base in pairs(TW.ClientBases or {}) do
		if IsValid(base) and not base:GetNW2Bool("TW_Hidden", false) and base:GetFactionName() ~= "" then -- a hidden camp flies nothing
			local held = base:GetNW2Bool("TW_Fallen", false) and 0 or base:GetNW2Float("TW_Hold", 100) / 100
			base.TW_FlagAt = math.Approach(base.TW_FlagAt or held, held, FrameTime() * 0.1) -- lowered by hand, not dropped
			Fly(held > 0 and FlagFor(base:GetFactionName(), base:GetColorObj()) or nil, base:LocalToWorld(Vector(-50, 0, 0)), BASE, base.TW_FlagAt, now, base:EntIndex())
		end
	end
end)

-- Smoke from half broken, fire from a quarter.
local SMOKE_AT, FIRE_AT, SMOKE_FAR = 60, 30, 12000
timer.Create("TW_BaseSmoke", 0.15, 0, function()
	local emitter
	for base in pairs(TW.ClientBases or {}) do
		local held = IsValid(base) and not base:GetNW2Bool("TW_Hidden", false) and (base:GetNW2Bool("TW_Fallen", false) and 0 or base:GetNW2Float("TW_Hold", 100)) or 100
		if held <= SMOKE_AT and base:GetPos():Distance(EyePos()) < SMOKE_FAR then
			emitter = emitter or ParticleEmitter(base:GetPos())
			local at = base:LocalToWorld(Vector(math.Rand(-24, 24), math.Rand(-24, 24), math.Rand(20, 50)))
			local puff = emitter:Add("particle/smokesprites_000" .. math.random(1, 9), at)
			if puff then
				local grey = math.random(20, 50)
				puff:SetVelocity(Vector(math.Rand(-15, 15), math.Rand(-15, 15), math.Rand(90, 140)) + WIND * 40)
				puff:SetDieTime(math.Rand(4, 6))
				puff:SetStartAlpha(170 * (1 - held / 100)) puff:SetEndAlpha(0)
				puff:SetStartSize(24) puff:SetEndSize(150)
				puff:SetRoll(math.Rand(0, 360)) puff:SetRollDelta(math.Rand(-0.5, 0.5))
				puff:SetColor(grey, grey, grey)
			end
			local flame = held <= FIRE_AT and emitter:Add("particles/flamelet" .. math.random(1, 5), at)
			if flame then
				flame:SetVelocity(Vector(0, 0, math.Rand(50, 90)))
				flame:SetDieTime(math.Rand(0.4, 0.8))
				flame:SetStartAlpha(230) flame:SetEndAlpha(0)
				flame:SetStartSize(math.Rand(16, 30)) flame:SetEndSize(4)
				flame:SetRoll(math.Rand(0, 360))
			end
		end
	end
	if emitter then emitter:Finish() end
end)
