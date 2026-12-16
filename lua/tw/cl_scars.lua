-- Scars (client): what the war left on the ground, drawn by TW, not as engine decals (the engine keeps 2048 decals and
-- drops the oldest, so in a busy war every old one went: FOUNDATIONS "Level 6 built"). Each kept place (sh_memory.lua,
-- in the memory snapshot) says what made it: a death leaves dried blood, a blast or a cook-off a crater with spoil round
-- it, a burning hulk a burn, an old scar a scorch; heavier ones are larger. Every image is one of the game's own decal
-- textures, laid as flat patches on the ground, lit like the spot. The patches are built into one static mesh per
-- texture, so a frame only draws those meshes. A change rebuilds only the textures it touched, one a frame, and the
-- places next to be dropped fade out first, so none vanishes at once.
TW.Memory = TW.Memory or {}
local M = TW.Memory
local KIND = M.SCAR_KIND or { scorch = 0, blood = 1, crater = 2, burn = 3 }

local SCORCH = { "decals/scorch1", "decals/scorch2", "decals/scorch3" }
local SPATTER = { "decals/smscorch1", "decals/smscorch2", "decals/smscorch3" }
local BLOOD = { "decals/blood1", "decals/blood2", "decals/blood3", "decals/blood4", "decals/blood5", "decals/blood6",
	"decals/blood7", "decals/blood8", "decals/bloodstain_201" }
local CRATER, RUBBLE, BURN = "decals/decal_crater001a", "decals/rubble01a", "decals/burn01a"
M.SCAR_TEXTURES = { CRATER, BURN, RUBBLE }
for _, list in ipairs({ SCORCH, SPATTER, BLOOD }) do for _, tex in ipairs(list) do M.SCAR_TEXTURES[#M.SCAR_TEXTURES + 1] = tex end end
-- Drawn in this order: ground marks first, then what lies on them.
local ORDER = { [CRATER] = 1, [BURN] = 1, [RUBBLE] = 2 }
local DRIED, PLAIN = { 0.55, 0.42, 0.4 }, { 1, 1, 1 }

local function Pick(list, h) return list[h % #list + 1] end

--- The patches one scar is drawn as: { Tex, Size, DX, DY (offset on the ground), Turn (degrees), Tint }. The same place
--- gives the same patches on every machine.
function M.ScarLayers(sc)
	local h = math.floor((sc.x * 73856093 + sc.y * 19349663) % 997)
	local k, n = sc.k or KIND.scorch, sc.n or 1
	if k == KIND.blood then
		local out = { { Tex = Pick(BLOOD, h), Size = 34 + 9 * n + h % 13, DX = 0, DY = 0, Turn = h % 360, Tint = DRIED } }
		if n >= 3 then out[2] = { Tex = Pick(BLOOD, h + 3), Size = 20 + 4 * n, DX = h % 41 - 20, DY = h % 37 - 18, Turn = h * 7 % 360, Tint = DRIED } end
		return out
	elseif k == KIND.crater then
		return { { Tex = CRATER, Size = 150 + 15 * n + h % 30, DX = 0, DY = 0, Turn = h % 360, Tint = PLAIN },
			{ Tex = RUBBLE, Size = 110 + 10 * n, DX = h % 31 - 15, DY = h % 29 - 14, Turn = h * 3 % 360, Tint = PLAIN },
			{ Tex = Pick(SPATTER, h), Size = 44, DX = 70 + h % 30, DY = h % 50 - 25, Turn = h * 5 % 360, Tint = PLAIN },
			{ Tex = Pick(SPATTER, h + 1), Size = 36, DX = -(60 + h % 40), DY = h % 60 - 30, Turn = h * 11 % 360, Tint = PLAIN } }
	elseif k == KIND.burn then
		return { { Tex = BURN, Size = 130 + 12 * n + h % 20, DX = 0, DY = 0, Turn = h % 360, Tint = PLAIN },
			{ Tex = Pick(SCORCH, h), Size = 70 + 5 * n, DX = h % 21 - 10, DY = h % 23 - 11, Turn = h * 7 % 360, Tint = PLAIN } }
	end
	return { { Tex = Pick(SCORCH, h), Size = 56 + h % 33, DX = 0, DY = 0, Turn = h % 360, Tint = PLAIN } }
end

local LIFT, LIFT_STEP = 2, 0.4 -- lifted 2 u (bumpy ground cut a straight edge at 0.6: view h11); each layer a little more
M.ScarList = M.ScarList or {}
M.ScarsOff = false -- true holds the drawing off (a check)
local FADE, STEPS = 96, 8 -- the last FADE places before one is dropped, in STEPS shades
local Mats, Meshes, Queue, Dirty, BuiltAt = {}, {}, {}, true, 0
for _, m in ipairs(M.Meshes or {}) do m.Mesh:Destroy() end -- a reload builds afresh
M.Meshes = Meshes
local function ScarMaterial(tex)
	if Mats[tex] then return Mats[tex] end
	Mats[tex] = CreateMaterial("tw_scar_" .. tex:gsub("[^%w]", "_"), "UnlitGeneric", { ["$basetexture"] = tex,
		["$translucent"] = 1, ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$nocull"] = 1 })
	M.ScarTexture = tex
	return Mats[tex]
end

--- The kept scars (a snapshot's list): each new place finds its ground once; known places are kept as they are.
function M.SetScars(list)
	local known, out, changed = {}, {}, #(list or {}) ~= #M.ScarList
	for _, s in ipairs(M.ScarList) do known[s.Key] = s end
	for _, sc in ipairs(list or {}) do
		local key = sc.x .. " " .. sc.y .. " " .. sc.z .. " " .. (sc.k or 0) .. " " .. (sc.n or 1)
		local s = known[key]
		if not s then
			local at = Vector(sc.x, sc.y, sc.z)
			local tr = util.TraceLine({ start = at + Vector(0, 0, 48), endpos = at - Vector(0, 0, 64), mask = MASK_SOLID_BRUSHONLY })
			local normal = tr.Hit and tr.HitNormal or Vector(0, 0, 1)
			s = { Key = key, Pos = tr.Hit and tr.HitPos or at, Normal = normal, Layers = M.ScarLayers(sc) }
			changed = true
		end
		out[#out + 1] = s
	end
	M.ScarList, Dirty = out, Dirty or changed -- the meshes are rebuilt only when the places changed
end

--- How solid the place at rank I (1 = oldest) of N kept ones is drawn, 0..1: places are dropped oldest first once
--- Cap are kept, so the last FADE before that thin out step by step.
function M.ScarShade(i, n, cap)
	local left = (cap or M.MAX_SCARS or 512) - n + i -- places that can still be added before this one goes
	return left >= FADE and 1 or math.ceil(left / FADE * STEPS) / STEPS
end

local function Quad(verts, s, layer, lift, light, alpha)
	local ang = s.Normal:Angle()
	local side, up = ang:Right(), ang:Up()
	local center = s.Pos + s.Normal * lift + side * layer.DX + up * layer.DY
	ang:RotateAroundAxis(s.Normal, layer.Turn)
	local r, u = ang:Right() * (layer.Size / 2), ang:Up() * (layer.Size / 2)
	local t = layer.Tint
	local color = Color(light * t[1], light * t[2], light * t[3], alpha)
	-- Texture coordinates kept 2 % inside the edges: the image repeats, and its full edge drew a line (view h15).
	local a = { pos = center - r + u, normal = s.Normal, u = 0.02, v = 0.02, color = color }
	local b = { pos = center + r + u, normal = s.Normal, u = 0.98, v = 0.02, color = color }
	local c = { pos = center + r - u, normal = s.Normal, u = 0.98, v = 0.98, color = color }
	local d = { pos = center - r - u, normal = s.Normal, u = 0.02, v = 0.98, color = color }
	for _, v in ipairs({ a, b, c, a, c, d }) do verts[#verts + 1] = v end
end

local function Sort()
	local list = {}
	for i = 1, #Meshes do list[i] = Meshes[i] end
	table.sort(list, function(x, y) if x.Order ~= y.Order then return x.Order < y.Order end return x.Tex < y.Tex end)
	for i = 1, #list do Meshes[i] = list[i] end
end

local function Drop(tex)
	for i = #Meshes, 1, -1 do
		if Meshes[i].Tex == tex then table.remove(Meshes, i).Mesh:Destroy() end
	end
end

-- What each texture's mesh should now hold; the ones that differ from what is built are queued.
local function Plan()
	local byTex, n = {}, #M.ScarList
	for rank, s in ipairs(M.ScarList) do
		local shade = M.ScarShade(rank, n)
		for i, layer in ipairs(s.Layers) do
			local want = byTex[layer.Tex]
			if not want then want = { Tex = layer.Tex, Items = {}, Sig = {} } byTex[layer.Tex] = want end
			want.Items[#want.Items + 1] = { s, layer, LIFT + (i - 1) * LIFT_STEP, shade }
			want.Sig[#want.Sig + 1] = s.Key .. " " .. i .. " " .. shade
		end
	end
	local built = {}
	for i = #Meshes, 1, -1 do
		local m = Meshes[i]
		if byTex[m.Tex] then built[m.Tex] = m.Sig else Drop(m.Tex) end
	end
	Queue = {}
	for tex, want in pairs(byTex) do
		want.Sig = table.concat(want.Sig, ";")
		if built[tex] ~= want.Sig then Queue[#Queue + 1] = want end
	end
end

-- One texture's mesh; the old one is drawn until the new one is ready.
local function Build(want)
	local verts = {}
	for _, item in ipairs(want.Items) do
		local s = item[1]
		if not s.Light then
			local l = render.ComputeLighting(s.Pos + s.Normal * 4, s.Normal)
			s.Light = math.Clamp(math.max(l.x, l.y, l.z) * 255, 40, 255)
		end
		Quad(verts, s, item[2], item[3], s.Light, math.floor(255 * item[4]))
	end
	local mat = ScarMaterial(want.Tex)
	local mesh = Mesh(mat)
	mesh:BuildFromTriangles(verts)
	Drop(want.Tex)
	Meshes[#Meshes + 1] = { Tex = want.Tex, Sig = want.Sig, Mat = mat, Mesh = mesh, Order = ORDER[want.Tex] or 3 }
	Sort()
end

-- Drawn after the translucent renderables: some maps draw their ground after the opaque ones (rp_salla's snow), and it
-- covered every scar drawn before it, even lifted 30 u. A reload takes the drawing off the older step.
hook.Remove("PostDrawOpaqueRenderables", "TW_MemoryScars")
hook.Add("PostDrawTranslucentRenderables", "TW_MemoryScars", function(depth, sky)
	if M.ScarsOff or depth or sky or #M.ScarList == 0 or not TW.CV.Memory:GetBool() then return end
	local now = RealTime()
	if Dirty and #Queue == 0 and now - BuiltAt >= 1 then Dirty, BuiltAt = false, now Plan() end
	if #Queue > 0 then Build(table.remove(Queue)) end
	for i = 1, #Meshes do
		render.SetMaterial(Meshes[i].Mat)
		Meshes[i].Mesh:Draw()
	end
	M.ScarsDrawn = (M.ScarsDrawn or 0) + #Meshes
end)
