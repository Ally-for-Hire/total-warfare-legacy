-- A finished building shows it is lived in (sv_kits.lua K.STYLES Life): glowing windows and a lamp in the side's
-- light, and a beacon over the roof (a chimney's smoke or a beam of the side's colour) seen from across the map.
-- An unfinished one stands in a scaffold of posts and rails with its materials piled by the door, so a building is
-- seen going up instead of appearing. Client only, drawn over tw_structure: no network, no physics, nothing the
-- server reads.
TW = TW or {}
local Life = TW.StructureLife or {}
TW.StructureLife = Life

local SCAN_EVERY = 1 -- seconds between looks for buildings
local GLOW_FAR, LIGHT_FAR, BEACON_FAR = 5000, 2500, 30000 -- draw distances (units)
local LIGHTS_MAX = 6 -- dynamic lights wanted at once, nearest first
-- Nothing pops: a lamp eases in and out over LIGHT_EASE seconds and dims to nothing at LIGHT_FAR, and a window glow
-- (additive, which the engine's fog does not touch) dims with the map's own fog and to nothing at GLOW_FAR.
local LIGHT_EASE = 0.5
local function FogKeep(dist)
	if render.GetFogMode() ~= MATERIAL_FOG_LINEAR then return 1 end
	local fogStart, fogEnd = render.GetFogDistances()
	if not (fogEnd and fogStart and fogEnd > fogStart) then return 1 end
	return 1 - math.Clamp((dist - fogStart) / (fogEnd - fogStart), 0, 1) * render.GetFogMaxDensity()
end
local BEAM_HEIGHT = 2400
local GlowMat = Material("sprites/light_glow02_add")
local BeamMat = Material("effects/lamp_beam")


Life.List = Life.List or {}

-- One structure entity's look, or nil while it is not a styled building of a known kind. Done: finished.
local function Read(ent)
	local kits, structure = TW.Kits, TW.Structure
	if not (kits and structure and kits.STYLES and kits.DEFS) then return nil end
	if not (ent.GetStyle and ent.GetKind) then return nil end -- its network vars are not set up yet (just arrived)
	local style = kits.STYLES[ent:GetStyle()]
	local def = kits.DEFS[ent:GetKind()]
	if not (style and style.Life and def) then return nil end
	local color
	for _, faction in ipairs(TW.FactionData and TW.FactionData.List or {}) do
		if faction.Look == ent:GetStyle() and faction.Color then color = faction.Color break end
	end
	local hx, hy = def.W * kits.GRID / 2, def.D * kits.GRID / 2
	local roof = kits.SLAB * 2 + def.H * (style.H or 1)
	-- A field build's roof is its tallest part's top, and its beacon stands on that part (not in the air over the yard).
	local parts = kits.Field and kits.Field(ent:GetStyle(), ent:GetKind(), ent.GetSeed and ent:GetSeed() or 0)
	local field, bx, by = parts ~= nil, 0, 0
	if parts then
		roof = 0
		for _, part in ipairs(parts) do
			local top = kits.SLAB + part.Z + part.SZ
			if top > roof then roof, bx, by = top, part.X, part.Y end
		end
	end
	return { Life = style.Life, Color = color or Color(255, 255, 255), HX = hx, HY = hy, Roof = roof, Field = field, BX = bx, BY = by,
		Stage = ent:GetStage(), Done = ent:GetStage() >= #structure.STAGES }
end

-- Scaffold: a connected tube frame round the footprint, POST_OUT outside it: a post every POST_STEP (one tube stretched
-- from the ground to above the roof), a ledger rail at every storey running post to post, and a diagonal brace in every
-- bay, alternating; the material pile by the door (+x). First model of each list that exists; none: left out.
local POST_STEP, POST_OUT, PILE_OUT, STOREY, TOP_OVER = 128, 24, 96, 96, 32
local TUBES = { "models/props_c17/signpole001.mdl", "models/props_docks/dock01_pole01a_128.mdl" }
local PILE = { "models/props_junk/wood_pallet001a.mdl", "models/props_junk/wood_crate001a.mdl", "models/props_junk/wood_crate002a.mdl",
	"models/props_debris/wood_board04a.mdl", "models/props_junk/wood_crate001a.mdl", "models/props_debris/wood_board04a.mdl" }
local OURS = {} -- every model the scaffold uses, to sweep props a reload left behind
for _, list in ipairs({ TUBES, PILE, { "models/props_docks/dock01_pole01a_128.mdl" } }) do for _, m in ipairs(list) do OURS[m] = true end end
Life.Scaffolds = Life.Scaffolds or {} -- entity -> { Stage, Props }; kept across a Lua refresh so no prop is orphaned
local Scaffolds = Life.Scaffolds

-- A model reads as missing on the client until it is loaded: precache it first.
local function Ready(model) util.PrecacheModel(model) return util.IsValidModel(model) end
local function FirstModel(list)
	for _, m in ipairs(list) do if Ready(m) then return m end end
end

-- A clientside prop of Model whose bounding box centre is at world Pos, turned Ang (stands on Pos when Stand is set).
local function Put(props, model, pos, ang, stand)
	local prop = ClientsideModel(model, RENDERGROUP_OPAQUE)
	if not IsValid(prop) then return end
	prop.TW_Scaffold = true
	prop:SetAngles(ang)
	local centre = prop:OBBCenter()
	if stand then centre.z = prop:OBBMins().z end
	centre:Rotate(ang)
	prop:SetPos(pos - centre)
	props[#props + 1] = prop
end

-- A tube of Model from world point A to world point B: its long axis (model z) turned onto A->B and stretched to fit.
local function Span(props, model, a, b)
	local dir = b - a
	local len = dir:Length()
	if len < 1 then return end
	dir:Normalize()
	local prop = ClientsideModel(model, RENDERGROUP_OPAQUE)
	if not IsValid(prop) then return end
	prop.TW_Scaffold = true
	local ang = dir:Angle()
	local up = Angle(ang.p, ang.y, ang.r)
	up:RotateAroundAxis(up:Right(), 90)
	if up:Up():Dot(dir) < 0.99 then up = Angle(ang.p, ang.y, ang.r) up:RotateAroundAxis(up:Right(), -90) end
	local mins, maxs = prop:OBBMins(), prop:OBBMaxs()
	local scale = len / math.max(maxs.z - mins.z, 1)
	local m = Matrix()
	m:Scale(Vector(1, 1, scale))
	prop:EnableMatrix("RenderMultiply", m)
	prop:SetAngles(up)
	prop:SetPos(Vector(0, 0, 0))
	local centre = prop:OBBCenter()
	local foot = prop:LocalToWorld(Vector(centre.x, centre.y, mins.z * scale))
	prop:SetPos(a - foot)
	prop:SetRenderBounds(Vector(mins.x, mins.y, mins.z * scale), Vector(maxs.x, maxs.y, maxs.z * scale))
	props[#props + 1] = prop
end

local function Clear(ent)
	local old = Scaffolds[ent]
	if not old then return end
	for _, prop in ipairs(old.Props) do if IsValid(prop) then prop:Remove() end end
	Scaffolds[ent] = nil
end

-- Props an earlier copy of this file made and lost track of (a reload before the scaffolds were kept): clientside
-- models of the scaffold's own models that no kept scaffold holds.
local function Sweep()
	local kept = {}
	for _, s in pairs(Scaffolds) do for _, prop in ipairs(s.Props) do kept[prop] = true end end
	for _, e in ipairs(ents.GetAll()) do
		if IsValid(e) and e:EntIndex() == -1 and not kept[e] and OURS[e:GetModel() or ""] then e:Remove() end
	end
end
Sweep()
for ent in pairs(Scaffolds) do Clear(ent) end -- the next scan raises them again, as this copy draws them

local function Raise(ent, info)
	local props, tube = {}, FirstModel(TUBES)
	if tube then
		local hx, hy = info.HX + POST_OUT, info.HY + POST_OUT
		local top = info.Roof + TOP_OVER
		local levels = math.max(1, math.floor(info.Roof / STOREY + 0.5))
		local function W(x, y, z) return ent:LocalToWorld(Vector(x, y, z)) end
		local function Side(ax, ay, bx, by)
			local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
			local n = math.max(1, math.floor(len / POST_STEP + 0.5))
			for k = 0, n - 1 do -- each side owns its first post; the next side owns the corner it ends on
				local x0, y0 = ax + (bx - ax) * k / n, ay + (by - ay) * k / n
				local x1, y1 = ax + (bx - ax) * (k + 1) / n, ay + (by - ay) * (k + 1) / n
				Span(props, tube, W(x0, y0, 0), W(x0, y0, top))
				for level = 1, levels do
					local z = math.min(level * STOREY, info.Roof)
					Span(props, tube, W(x0, y0, z), W(x1, y1, z))
				end
				local z0 = (k % 2 == 0) and 0 or math.min(STOREY, info.Roof)
				Span(props, tube, W(x0, y0, z0), W(x1, y1, math.min(STOREY, info.Roof) - z0))
			end
		end
		Side(-hx, -hy, hx, -hy) Side(hx, -hy, hx, hy) Side(hx, hy, -hx, hy) Side(-hx, hy, -hx, -hy)
	end
	for k, model in ipairs(PILE) do
		if Ready(model) then
			local at = ent:LocalToWorld(Vector(info.HX + PILE_OUT + (k % 2) * 48, (k - 3.5) * 36, 0))
			-- on the ground there: a building's own height can be far above the slope beside it
			local down = util.TraceLine({ start = at + Vector(0, 0, 96), endpos = at - Vector(0, 0, 256), mask = MASK_SOLID_BRUSHONLY })
			if down.Hit and not down.StartSolid then Put(props, model, down.HitPos, Angle(0, ent:GetAngles().y + k * 37, 0), true) end
		end
	end
	if #props > 0 then Scaffolds[ent] = { Stage = info.Stage, Props = props } end -- none: models not loaded yet, try again
end

timer.Create("TW_StructureLife_Scan", SCAN_EVERY, 0, function()
	local list = {}
	for _, ent in ipairs(ents.FindByClass("tw_structure")) do
		local info = not ent:IsDormant() and Read(ent)
		if info and info.Done then
			info.Ent = ent
			list[#list + 1] = info
			Clear(ent)
		elseif info and not Scaffolds[ent] then
			Raise(ent, info)
		elseif not info then
			Clear(ent)
		end
	end
	for ent in pairs(Scaffolds) do if not IsValid(ent) then Clear(ent) end end
	Life.List = list
end)

-- Window glows: two on each wall, half way up, a little outside the face. A field build (sv_kits_field.lua) has no wall
-- on its footprint's edge, so it shows none: a glow with no window in front of it floats in the air.
local Windows = { { 1, -0.25 }, { 1, 0.25 }, { -1, -0.25 }, { -1, 0.25 } }
local function DrawGlows(info, eye)
	if info.Field then return end
	local ent, g = info.Ent, info.Life.Glow
	local dist = ent:GetPos():Distance(eye)
	if dist > GLOW_FAR then return end
	local fade = (1 - dist / GLOW_FAR) * FogKeep(dist)
	if fade <= 0.01 then return end
	local c = Color(g[1], g[2], g[3], 255 * fade)
	render.SetMaterial(GlowMat)
	local z = info.Roof * 0.45
	for _, w in ipairs(Windows) do
		render.DrawSprite(ent:LocalToWorld(Vector(w[1] * (info.HX + 6), w[2] * info.HY * 2, z)), 110, 70, c)
		render.DrawSprite(ent:LocalToWorld(Vector(w[2] * info.HX * 2, w[1] * (info.HY + 6), z)), 110, 70, c)
	end
end

local function DrawBeam(info, eye)
	local ent, c = info.Ent, info.Color
	local base = ent:LocalToWorld(Vector(info.BX, info.BY, info.Roof))
	if base:Distance(eye) > BEACON_FAR then return end
	local pulse = 0.75 + 0.25 * math.sin(CurTime() * 2 + ent:EntIndex())
	render.SetMaterial(BeamMat)
	render.DrawBeam(base, base + Vector(0, 0, BEAM_HEIGHT), 90, 0, 1, Color(c.r, c.g, c.b, 200 * pulse))
	render.SetMaterial(GlowMat)
	render.DrawSprite(base + Vector(0, 0, 24), 220, 220, Color(c.r, c.g, c.b, 255 * pulse))
end

hook.Add("PostDrawTranslucentRenderables", "TW_StructureLife", function(depth, sky)
	if depth or sky then return end
	local eye = EyePos()
	for _, info in ipairs(Life.List) do
		if IsValid(info.Ent) then
			DrawGlows(info, eye)
			if info.Life.Beacon == "beam" and TW.ClientCV.WorldMarkers:GetBool() then DrawBeam(info, eye) end -- tw_world_markers
		end
	end
end)

-- Window lamps, a few times a second.
hook.Add("Think", "TW_StructureLife", function()
	local now, eye = CurTime(), EyePos()
	local lit = {}
	for _, info in ipairs(Life.List) do
		local ent = info.Ent
		if IsValid(ent) then
			info.LightD = ent:GetPos():Distance(eye)
			if info.LightD < LIGHT_FAR then lit[#lit + 1] = info end
		end
	end
	table.sort(lit, function(a, b) return a.LightD < b.LightD end)
	local wanted, step = {}, FrameTime() / LIGHT_EASE
	for i = 1, math.min(#lit, LIGHTS_MAX) do wanted[lit[i]] = true end
	for _, info in ipairs(Life.List) do
		info.LightW = math.Approach(info.LightW or 0, wanted[info] and 1 or 0, step)
		local light = info.LightW > 0.01 and IsValid(info.Ent) and DynamicLight(info.Ent:EntIndex() + 4096)
		if light then
			local g, reach = info.Life.Glow, math.Clamp((LIGHT_FAR - info.LightD) / (LIGHT_FAR * 0.4), 0, 1)
			light.pos = info.Ent:LocalToWorld(Vector(0, 0, info.Roof * 0.6))
			light.r, light.g, light.b, light.brightness = g[1], g[2], g[3], 0.6 * info.LightW * reach
			light.decay, light.size, light.dietime = 600, 380, now + 0.5
		end
	end
end)
