-- Commanders, as seen: a stained war banner at each side's base (its emblem, the warlord's tally and a skull for every
-- enemy officer they have taken), and on each officer in the field a radio pack with a pennant, a ragged cloak for the
-- seniors and a name over the one you are near. Cloth textures are painted once per change, never per frame.
local N = TW.Nemesis
N.Client = N.Client or { Sides = {} }
N.Mats = N.Mats or {}

-- Banners and gear are never cut by distance (that pops): only when behind the eye, or an officer the engine is not sending.
local PLATE_NEAR, PLATE_FAR = 800, 1100 -- a name only over whoever you are near, fading between the two
local POLE_H, FLAG_W, FLAG_H = 330, 120, 232
local TEX_W, TEX_H, CELL = 256, 512, 2

surface.CreateFont("TWNem.Flag", { font = "Roboto Condensed", size = 38, weight = 800 })
surface.CreateFont("TWNem.Motto", { font = "Roboto Condensed", size = 26, weight = 800 })

N.Paint = #N.Client.Sides > 0 -- a reload repaints with what it already knows

net.Receive(N.NET, function()
	local length = net.ReadUInt(16)
	local data = util.JSONToTable(util.Decompress(net.ReadData(length), 65536) or "")
	if not (data and data.Sides) then return end
	N.Client = data
	N.Paint = true
	if N.Refill then N.Refill() end
end)
timer.Simple(2, function() net.Start(N.ASK) net.SendToServer() end)

-- Painting ------------------------------------------------------------------------------------------------------------

local function Rng(seed)
	local s = seed % 2147483647 + 1
	return function() s = (s * 48271) % 2147483647 return s / 2147483647 end
end

-- The emblem of each school, as "is this point painted" over a unit square (x, y from -1 to 1, y down).
local Emblem = {
	combine = function(x, y)
		local r = math.sqrt(x * x + y * y)
		return (r > 0.72 and r < 0.95) or (math.abs(x) < 0.62 and (math.abs(y) < 0.09 or math.abs(math.abs(y) - 0.3) < 0.06))
	end,
	resistance = function(x, y) -- a low sun going under three lines of water
		local r = math.sqrt(x * x + (y + 0.12) ^ 2)
		if y < -0.12 and (r < 0.46 or (r > 0.62 and r < 0.9 and math.abs((math.atan2(y + 0.12, x) * 4) % 1 - 0.5) < 0.17)) then return true end
		for i = 0, 2 do
			if math.abs(y - (0.14 + i * 0.3) - math.sin(x * 9 + i * 2) * 0.06) < 0.07 and math.abs(x) < 0.95 - i * 0.2 then return true end
		end
		return false
	end,
	brood = function(x, y) -- three claw rakes
		for i = -1, 1 do
			local d = x - y * 0.45 - i * 0.48
			if math.abs(d) < 0.12 * (1 - math.abs(y)) + 0.02 and math.abs(y) < 0.95 then return true end
		end
		return false
	end,
	army = function(x, y)
		for i = 0, 2 do
			local d = y - (-0.65 + i * 0.5) - math.abs(x) * 0.55
			if d > 0 and d < 0.22 and math.abs(x) < 0.85 then return true end
		end
		return false
	end,
}

local function Mix(a, b, t) return a + (b - a) * t end

-- One cloth: weave noise, mud rising from the hem, faint ragged stains, burn holes and a torn bottom edge. No strong
-- soft shapes are painted in: on a hanging cloth they read as shadows nothing casts.
local function Weave(w, h, color, seed, emblem, emblemY)
	local rand = Rng(seed)
	local holes, stains = {}, {}
	for i = 1, 3 do holes[i] = { rand() * w, h * (0.64 + rand() * 0.26), 4 + rand() * w * 0.045 } end
	for i = 1, 6 do stains[i] = { rand() * w, rand() * h, w * (0.1 + rand() * 0.25), 0.05 + rand() * 0.08 } end
	local tear, hem = {}, 0
	for col = 0, w / CELL do -- the hem hangs in tatters a few threads wide
		if col % 4 == 0 then hem = rand() * h * 0.04 + (rand() < 0.16 and rand() * h * 0.12 or 0) end
		tear[col] = h - hem - rand() * h * 0.015
	end
	for cy = 0, h - CELL, CELL do
		for cx = 0, w - CELL, CELL do
			local open = cy > tear[cx / CELL]
			local burn = 0
			for _, hole in ipairs(holes) do
				local d = math.sqrt((cx - hole[1]) ^ 2 + (cy - hole[2]) ^ 2) + rand() * 4
				if d < hole[3] then open = true elseif d < hole[3] + 9 then burn = 0.7 end
			end
			if not open then
				local r, g, b = color.r, color.g, color.b
				if emblem then
					local x, y = (cx - w / 2) / (w * 0.34), (cy - emblemY) / (w * 0.34)
					if math.abs(x) <= 1 and math.abs(y) <= 1 and emblem(x, y) and rand() > 0.12 then r, g, b = 196, 184, 156 end -- worn bone paint
				end
				local shade = 0.88 + rand() * 0.14 + (cx % 12 == 0 and -0.07 or 0) + - burn * 0.5
				for _, stain in ipairs(stains) do
					local d = math.sqrt((cx - stain[1]) ^ 2 + (cy - stain[2]) ^ 2) + rand() * stain[3] * 0.5
					if d < stain[3] then shade = shade - stain[4] end
				end
				local mud = math.max(0, (cy / h - 0.6) / 0.4)
				r, g, b = Mix(r, 58, mud * 0.8), Mix(g, 45, mud * 0.8), Mix(b, 30, mud * 0.8)
				surface.SetDrawColor(math.max(0, r * shade), math.max(0, g * shade), math.max(0, b * shade), 255)
				surface.DrawRect(cx, cy, CELL, CELL)
			end
		end
	end
end

local function Texture(name, w, h, paint, keep)
	local rt = GetRenderTargetEx(name, w, h, RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_NONE, bit.bor(4, 8, 8192), 0, IMAGE_FORMAT_BGRA8888)
	render.PushRenderTarget(rt)
	render.OverrideAlphaWriteEnable(true, true)
	if not keep then render.Clear(0, 0, 0, 0) end
	cam.Start2D()
	local ok, err = pcall(paint)
	cam.End2D()
	render.OverrideAlphaWriteEnable(false)
	render.PopRenderTarget()
	if not ok then ErrorNoHalt("[TW] banner paint: " .. tostring(err) .. "\n") end
	local mat = CreateMaterial(name .. "_m", "UnlitGeneric", { ["$basetexture"] = rt:GetName(), ["$alphatest"] = "1", ["$vertexcolor"] = "1", ["$nocull"] = "1" })
	mat:SetTexture("$basetexture", rt)
	return mat
end

local function ClothColor(side) -- the side's colour, dulled by weather
	return { r = Mix(side.R, 40, 0.6) * 0.82, g = Mix(side.G, 36, 0.6) * 0.82, b = Mix(side.B, 30, 0.6) * 0.82 }
end

local function ChiefOf(side)
	for _, o in ipairs(side.Officers) do if o.Chief then return o end end
end

local INK = Color(190, 178, 150, 235)

local function Lettering(side, school)
	draw.SimpleText(string.upper(side.Name), "TWNem.Flag", TEX_W / 2, 34, INK, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	local lines, line = {}, ""
	surface.SetFont("TWNem.Motto")
	for word in (side.Motto or ""):gmatch("%S+") do
		local longer = line == "" and word or line .. " " .. word
		if surface.GetTextSize(longer) > TEX_W - 28 and line ~= "" then lines[#lines + 1], line = line, word else line = longer end
	end
	lines[#lines + 1] = line
	for i, text in ipairs(lines) do draw.SimpleText(text, "TWNem.Motto", TEX_W / 2, 236 + i * 28, INK, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER) end
end

-- The warlord's tally, scratched in fives: strokes From+1 to To are added to the cloth already painted.
local function Tally(from, to)
	surface.SetDrawColor(INK)
	for i = from, to - 1 do
		local x, y = 30 + (math.floor(i / 5) % 4) * 52, 336 + math.floor(i / 20) * 40
		if i % 5 == 4 then surface.DrawLine(x - 6, y + 24, x + 34, y + 4) surface.DrawLine(x - 6, y + 25, x + 34, y + 5)
		else surface.DrawRect(x + (i % 5) * 8, y, 3, 28) end
	end
end

local function Paint()
	N.Paint = false
	local flying = {}
	for i, side in ipairs(N.Client.Sides) do
		local chief = ChiefOf(side)
		flying[i] = { Name = side.Name, School = chief and chief.School or "army" }
	end
	local signs = N.Emblems(flying)
	for _, side in ipairs(N.Client.Sides) do
		local chief = ChiefOf(side)
		local school = chief and chief.School or "army"
		local tally = chief and math.min(35, math.floor(chief.Kills / 3)) or 0
		local key = side.Name .. "|" .. side.R .. side.G .. side.B .. "|" .. school .. "|" .. signs[side.Name] .. "|3"
		local mats = N.Mats[side.Name]
		local seed = tonumber(util.CRC(side.Name))
		local slot = "tw_nem_" .. util.CRC(side.Name)
		if not mats or mats.Key ~= key or tally < mats.Tally then
			local color = ClothColor(side)
			mats = { Key = key, Tally = tally }
			mats.Flag = Texture(slot .. "_flag", TEX_W, TEX_H, function()
				Weave(TEX_W, TEX_H, color, seed, Emblem[signs[side.Name]], 148)
				Lettering(side, school)
				Tally(0, tally)
			end)
			N.Mats[side.Name] = mats
		elseif tally > mats.Tally then
			Texture(slot .. "_flag", TEX_W, TEX_H, function() Tally(mats.Tally, tally) end, true)
			mats.Tally = tally
		end
		side.Mats = mats
	end
end

-- Drawing -------------------------------------------------------------------------------------------------------------

local ColWood, ColSteel = Color(0, 0, 0), Color(0, 0, 0)
local function Tone(col, r, g, b, light) col.r, col.g, col.b = r * light, g * light, b * light return col end

local function LightAt(entry, pos, now)
	if (entry.LightT or 0) < now then
		local l = render.GetLightColor(pos)
		entry.Light, entry.LightT = math.Clamp(0.25 + (l.x + l.y + l.z) * 0.45, 0.25, 0.68), now + 0.5
	end
	return entry.Light
end

-- A hanging cloth: top left corner, across and down vectors, the way it billows, and how far (more toward the hem).
local COLS, ROWS = 4, 7
-- Point narrows it to a pennant's tip. Drawn every frame, so it makes no garbage: the grid's points are plain numbers,
-- worked out once each, and one scratch vector carries them to the mesh.
local PX, PY, PZ, PU, PV, PL, At = {}, {}, {}, {}, {}, {}, Vector()
local function Vertex(k)
	At:SetUnpacked(PX[k], PY[k], PZ[k])
	mesh.Position(At)
	mesh.TexCoord(0, PU[k], PV[k])
	mesh.Color(PL[k], PL[k], PL[k], 255)
	mesh.AdvanceVertex()
end
local function Cloth(mat, corner, across, down, billow, amp, drag, light, t, flip, point)
	point = point or 0
	local shade, steep = light * 255, amp / math.max(1, across:Length())
	local cx, cy, cz = corner:Unpack()
	local ax, ay, az = across:Unpack()
	local dx, dy, dz = down:Unpack()
	local bx, by, bz = billow:Unpack()
	for j = 0, ROWS do
		for i = 0, COLS do
			local k, u, v = j * (COLS + 1) + i + 1, i / COLS, j / ROWS
			local wave = (math.sin(t * 2.3 + v * 4.1 + u * 2.2) + 0.4 * math.sin(t * 5.1 + u * 6)) * amp * v + drag * v * v
			local drop = v + point * u * (0.5 - v)
			PX[k], PY[k], PZ[k] = cx + ax * u + dx * drop + bx * wave, cy + ay * u + dy * drop + by * wave, cz + az * u + dz * drop + bz * wave
			PU[k], PV[k] = flip and 1 - u or u, v
			-- Lit by its own ripple: a fold turned one way is brighter, turned the other darker.
			local slope = (2.2 * math.cos(t * 2.3 + v * 4.1 + u * 2.2) + 2.4 * math.cos(t * 5.1 + u * 6)) * steep * v
			PL[k] = math.min(255, shade * (1 + math.Clamp(slope * 0.6, -0.18, 0.18)))
		end
	end
	render.SetMaterial(mat)
	mesh.Begin(MATERIAL_QUADS, COLS * ROWS)
	for j = 0, ROWS - 1 do
		for i = 0, COLS - 1 do
			local k = j * (COLS + 1) + i + 1
			Vertex(k) Vertex(k + 1) Vertex(k + COLS + 2) Vertex(k + COLS + 1)
		end
	end
	mesh.End()
end

local Ground = {}
local function BannerFoot(base)
	local at = Ground[base]
	if at and at.Home:DistToSqr(base:GetPos()) < 1 then return at end
	local home = base:GetPos()
	local from = home + base:GetRight() * 150 + Vector(0, 0, 120)
	local trace = util.TraceLine({ start = from, endpos = from - Vector(0, 0, 600), mask = MASK_SOLID_BRUSHONLY })
	at = { Home = home, Pos = trace.Hit and trace.HitPos or home + base:GetRight() * 150 }
	Ground[base] = at
	return at
end

local function Skull(pos, ang, scale)
	if not IsValid(N.Skull) then
		N.Skull = ClientsideModel("models/gibs/hgibs.mdl", RENDERGROUP_OPAQUE)
		if not IsValid(N.Skull) then return end
		N.Skull:SetNoDraw(true)
	end
	N.Skull:SetPos(pos)
	N.Skull:SetAngles(ang)
	N.Skull:SetModelScale(scale)
	N.Skull:SetupBones()
	N.Skull:DrawModel()
end

local function Banner(side, base, eye, t)
	local foot = BannerFoot(base)
	local pos = foot.Pos
	local light = LightAt(foot, pos + Vector(0, 0, 80), t)
	local ang = Angle(0, base:GetAngles().y, 0)
	local face, right = ang:Forward(), ang:Right()
	render.SetColorMaterial()
	render.DrawBox(pos, ang, Vector(-3, -3, -8), Vector(3, 3, POLE_H), Tone(ColWood, 58, 44, 30, light))
	render.DrawBox(pos + Vector(0, 0, POLE_H - 14), ang, Vector(-2, -FLAG_W / 2 - 10, -2), Vector(2, FLAG_W / 2 + 10, 2), Tone(ColSteel, 70, 62, 52, light))
	local corner = pos + Vector(0, 0, POLE_H - 16) - right * (FLAG_W / 2) + face * 5
	local flip = (eye - pos):Dot(face) < 0
	Cloth(side.Mats.Flag, corner, right * FLAG_W, Vector(0, 0, -FLAG_H), face, 9, 3, light, t, not flip)
	Skull(pos + Vector(0, 0, POLE_H + 5), ang, 1.7)
	local chief = ChiefOf(side)
	for i = 1, chief and math.min(#chief.Trophies, 6) or 0 do
		local arm = (i % 2 == 0 and 1 or -1) * (FLAG_W / 2 + 8 - math.floor((i - 1) / 2) * 3)
		local hang = 20 + math.floor((i - 1) / 2) * 16
		Skull(pos + Vector(0, 0, POLE_H - 14 - hang) + right * arm, Angle(math.sin(t + i) * 8, ang.y, 0), 0.9)
	end
end

-- Where a model's torso is, read from its own hitboxes: corners in each spine bone's space, found once per model.
local TORSO = { ["ValveBiped.Bip01_Spine1"] = true, ["ValveBiped.Bip01_Spine2"] = true, ["ValveBiped.Bip01_Spine4"] = true }
local Torsos = {}
local function TorsoOf(npc)
	local model = npc:GetModel()
	local boxes = Torsos[model]
	if boxes then return boxes end
	boxes = {}
	for i = 0, npc:GetHitBoxCount(0) - 1 do
		local bone = npc:GetHitBoxBone(i, 0)
		if bone and TORSO[npc:GetBoneName(bone)] then
			local lo, hi = npc:GetHitBoxBounds(i, 0)
			local corners = {}
			for x = 0, 1 do for y = 0, 1 do for z = 0, 1 do
				corners[#corners + 1] = Vector(x == 0 and lo.x or hi.x, y == 0 and lo.y or hi.y, z == 0 and lo.z or hi.z)
			end end end
			boxes[#boxes + 1] = { Bone = bone, Corners = corners }
		end
	end
	Torsos[model] = boxes
	return boxes
end

-- The back of this body as it stands now: spine point, up and backward directions, and how far back gear must sit.
local Depths = {}
local function Back(npc)
	local spine, pelvis = npc:LookupBone("ValveBiped.Bip01_Spine4"), npc:LookupBone("ValveBiped.Bip01_Pelvis")
	local at, hips = spine and npc:GetBoneMatrix(spine), pelvis and npc:GetBoneMatrix(pelvis)
	if not (at and hips) then return nil end
	local origin = at:GetTranslation()
	local up = origin - hips:GetTranslation()
	up:Normalize()
	local back = -Angle(0, npc:GetAngles().y, 0):Forward()
	back = back - up * back:Dot(up)
	back:Normalize()
	local n = 0
	for _, box in ipairs(TorsoOf(npc)) do
		local matrix = npc:GetBoneMatrix(box.Bone)
		if matrix then
			for _, corner in ipairs(box.Corners) do
				n = n + 1
				Depths[n] = (matrix * corner - origin):Dot(back)
			end
		end
	end
	for i = #Depths, n + 1, -1 do Depths[i] = nil end
	local depth = N.Fit(up.z, Depths)
	if not depth then return nil end
	for part, trim in pairs(N.GEAR_TRIM) do
		if npc:GetModel():find(part, 1, true) then depth = depth + trim end
	end
	return origin, up, back, depth
end

local function Radio(pos, ang)
	if not IsValid(N.Radio) then
		N.Radio = ClientsideModel("models/props_lab/citizenradio.mdl", RENDERGROUP_OPAQUE)
		if not IsValid(N.Radio) then return end
		N.Radio:SetNoDraw(true)
		local lo, hi = N.Radio:GetModelBounds()
		N.RadioScale, N.RadioMid = 7 / math.max(hi.z - lo.z, hi.y - lo.y, hi.x - lo.x), (lo + hi) / 2
		N.Radio:SetModelScale(N.RadioScale)
	end
	local mid = Vector(N.RadioMid.x, N.RadioMid.y, N.RadioMid.z) * N.RadioScale
	mid:Rotate(ang)
	N.Radio:SetPos(pos - mid)
	N.Radio:SetAngles(ang)
	N.Radio:SetupBones()
	N.Radio:DrawModel()
end

-- An officer's marks are small: a field radio with a pennant on its whip (a longer one for the warlord). Nothing hangs
-- over the body, so nothing can cut into it. The brood wear nothing.
local Gear = {}
local function Officer(side, o, npc, eye, dist, t)
	local origin, up, back, depth
	if o.School ~= "brood" then origin, up, back, depth = Back(npc) end
	if origin then
		local gear = Gear[o.Id] or {}
		Gear[o.Id] = gear
		local light = LightAt(gear, origin, t)
		local right = back:Cross(up) * -1
		local spine = origin + back * depth
		local pack = spine + back * 0.2 - right * 3 - up * 3
		Radio(pack, back:AngleEx(up))
		local foot = pack + up * 4 - right * 2
		local tip = foot + up * (o.Chief and 26 or 20) + back * 3
		render.SetColorMaterial()
		render.DrawBeam(foot, tip, 0.35, 0, 1, Tone(ColSteel, 80, 76, 64, light))
		Cloth(side.Mats.Flag, tip, back * (o.Chief and 7 or 5), up * (o.Chief and -4.5 or -3.5), right, 0.7, 0, light, t * 2, false, 0.9)
	end
	local holo = TW.Holo
	if not holo or dist >= PLATE_FAR * PLATE_FAR or (TW.Cam and TW.Cam.Live and TW.Cam.Live()) then return end -- the show captions them itself
	local head = npc:GetPos() + Vector(0, 0, npc:OBBMaxs().z + 30)
	local was = surface.GetAlphaMultiplier()
	surface.SetAlphaMultiplier(was * math.Clamp((PLATE_FAR - math.sqrt(dist)) / (PLATE_FAR - PLATE_NEAR), 0, 1))
	cam.Start3D2D(head, Angle(0, EyeAngles().y - 90, 90), 0.09)
		local c = TW.UI.C.Bright
		holo.Text(string.upper(o.RankName .. " " .. o.Name), "TW_HoloBig", 0, -62, c.r, c.g, c.b, 255, 1)
		local sub = o.Epithet ~= "" and o.Epithet or (o.Chief and "commands " .. side.Name or side.Name)
		holo.Text(sub, "TW_HoloMid", 0, 2, side.R, side.G, side.B, 255, 1)
	cam.End3D2D()
	surface.SetAlphaMultiplier(was)
end

N.DrawOfficer = Officer -- (side, officer row, entity, eye, distance squared, time)

hook.Add("PreRender", "TW_Nemesis", function() if N.Paint then Paint() end end)

hook.Add("PostDrawOpaqueRenderables", "TW_Nemesis", function(depth, sky, sky3d)
	if depth or sky or sky3d then return end
	local sides = N.Client.Sides
	if #sides == 0 then return end
	local eye, look, t = EyePos(), EyeVector(), CurTime()
	for _, side in ipairs(sides) do
		if side.Mats then
			local base = Entity(side.Base)
			if IsValid(base) then
				local to = base:GetPos() - eye
				if to:Dot(look) > -400 then Banner(side, base, eye, t) end
			end
			for _, o in ipairs(side.Officers) do
				if o.Ent > 0 then
					local npc = Entity(o.Ent)
					if IsValid(npc) and not npc:IsDormant() and npc:GetNW2String("TW_Nem") == o.Id and npc:Health() > 0 then
						local to = npc:GetPos() - eye
						local dist = to:LengthSqr()
						if to:Dot(look) > -100 then Officer(side, o, npc, eye, dist, t) end
					end
				end
			end
		end
	end
end)
