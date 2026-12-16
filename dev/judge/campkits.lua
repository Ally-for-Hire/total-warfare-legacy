-- Headless: the tier-0 HQ each style generates, as campdraw boxes (8 corners each).  luajit dev/judge/campkits.lua <repo/>
local root = arg[1]
TW = TW or {}
for _, f in ipairs({ "sv_structure", "sv_placer", "sv_kits", "sv_kits_field", "sv_kits_gen" }) do dofile(root .. "lua/tw/" .. f .. ".lua") end
local K = TW.Kits

local function Box(cx, cy, base, sx, sy, sz, yaw)
	local c, s, out = math.cos(math.rad(yaw or 0)), math.sin(math.rad(yaw or 0)), {}
	for _, z in ipairs({ base, base + sz }) do
		for _, q in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
			local x, y = q[1] * sx / 2, q[2] * sy / 2
			out[#out + 1] = string.format("[%.0f,%.0f,%.0f]", cx + x * c - y * s, cy + x * s + y * c, z)
		end
	end
	return "[" .. table.concat(out, ",") .. "]"
end

local function Tint(m)
	if not m then return "walls" end
	if m:find("wood") or m:find("fence") or m:find("pallet") then return "wood" end
	if m:find("container") or m:find("metal") or m:find("combine") or m:find("generator") then return "metal" end
	if m:find("concrete") or m:find("cement") or m:find("cinder") then return "walls" end
	return "clutter"
end

local out = {}
for _, style in ipairs({ "blufor", "opfor", "rebels" }) do
	for n = 0, 1 do
		local gen = K.Generate(style, "hq", K.SeedFor(0, n))
		if gen then
			local def, rows = K.DEFS.hq, {}
			local function Add(kind, box) rows[#rows + 1] = string.format('{"kind":"%s","pieces":[%s]}', kind, box) end
			Add("slab", Box(0, 0, 0, def.W * K.GRID, def.D * K.GRID, K.SLAB, 0))
			for _, p in ipairs(gen.Parts) do Add(Tint(p.M), Box(p.X, p.Y, K.SLAB + p.Z, p.SX, p.SY, p.SZ, p.Yaw)) end
			for _, e in ipairs(gen.Decor) do
				local m = type(e.M) == "table" and e.M[1] or e.M
				local size = K.FIELD_SIZE[m]
				Add("clutter", Box(e.X, e.Y, K.SLAB + (e.Z or 0), e.Size, e.W or e.Size, size and size[3] or e.Size * 0.6, e.Yaw))
			end
			out[#out + 1] = string.format('{"style":"%s","n":%d,"parts":%d,"decor":%d,"rows":[%s]}', style, n, #gen.Parts, #gen.Decor, table.concat(rows, ","))
		end
	end
end
print("[" .. table.concat(out, ",") .. "]")
