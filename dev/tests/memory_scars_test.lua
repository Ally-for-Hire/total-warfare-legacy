-- Headless test of the kept scars (lua/tw/sh_memory.lua), level 6 History: the engine drops the oldest of its 2048
-- decals, so a scar is drawn by TW from the kept list (cl_memory.lua), and the list reaches every client in the memory
-- snapshot. Run with `luajit dev/tests/memory_scars_test.lua` from the addon.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end

local Any = setmetatable({}, {})
getmetatable(Any).__index = function() return Any end
getmetatable(Any).__call = function() return Any end
local env = setmetatable({}, { __index = function(_, k) local v = _G[k] if v ~= nil then return v end return Any end })
env._G, env.TW, env.SERVER, env.CLIENT = env, {}, true, false
setfenv(assert(loadfile("lua/tw/sh_common.lua")), env)()
local chunk = assert(loadfile("lua/tw/sh_memory.lua"))
setfenv(chunk, env)
chunk()
local M = env.TW.Memory
check(type(M) == "table" and M.Snapshot and M.WriteSnapshot and M.ReadSnapshot, "scars: the memory file loads")

-- A net stand-in: every write is kept in order, and read back in the same order.
local function Net()
	local q, at = {}, 0
	local n = {}
	local function W(v) q[#q + 1] = v end
	local function R() at = at + 1 return q[at] end
	n.WriteUInt, n.WriteInt, n.WriteString, n.WriteFloat = W, W, W, W
	n.ReadUInt, n.ReadInt, n.ReadString, n.ReadFloat = R, R, R, R
	return n
end

check(M.MAX_SCARS >= 512, "scars: at least 512 places are kept (the owner: more than the last 48)")
local scars = {}
for i = 1, M.MAX_SCARS do scars[i] = { x = i * 10 - 5000, y = -i * 3, z = -300 + i % 7, k = i % 4, n = 1 + i % 7 } end
local state = { Regions = {}, Chronicle = {}, Scars = scars }
local snap = M.Snapshot(state)
check(snap.Scars and #snap.Scars == M.MAX_SCARS, "scars: the snapshot carries every kept scar")
local net = Net()
M.WriteSnapshot(net, snap)
local back = M.ReadSnapshot(net)
check(back and back.Scars and #back.Scars == M.MAX_SCARS, "scars: every scar comes back off the wire")
local same = back and back.Scars and true
for i = 1, #scars do
	local s, b = scars[i], back and back.Scars and back.Scars[i]
	if not (b and b.x == math.floor(s.x) and b.y == math.floor(s.y) and b.z == math.floor(s.z) and b.k == s.k and b.n == s.n) then same = false end
end
check(same, "scars: each comes back where it was (whole units), with what made it and how heavy")
-- What made a scar is kept: an old save without it is a plain scorch; anything out of range is bounded, never trusted.
local kept = M.Clean({ Scars = { { x = 1, y = 2, z = 3 }, { x = 1, y = 2, z = 3, k = 2, n = 5 }, { x = 1, y = 2, z = 3, k = 99, n = -4 },
	{ x = 1, y = 2, z = 3, k = "blood", n = 1e9 } } })
local ks = kept and kept.Scars
check(ks and #ks == 4 and ks[1].k == 0 and ks[1].n == 1 and ks[2].k == 2 and ks[2].n == 5 and ks[3].k == 0 and ks[3].n == 1
	and ks[4].k == 0 and ks[4].n == 7, "scars: kind and weight survive a save; missing or hostile ones are bounded")
check(M.SCAR_KIND and M.SCAR_KIND.blood and M.SCAR_KIND.crater and M.SCAR_KIND.burn and M.SCAR_KIND.scorch == 0, "scars: the kinds are named")
local none = Net()
M.WriteSnapshot(none, M.Snapshot({ Regions = {}, Chronicle = {}, Scars = {} }))
local empty = M.ReadSnapshot(none)
check(empty and empty.Scars and #empty.Scars == 0, "scars: no scars, an empty list")

-- Drawing step: a map's ground can be drawn after the opaque renderables (rp_salla's snow is), and it covers anything
-- drawn there, even lifted 30 u; after the translucent renderables nothing of the world is drawn over a scar.
local steps = {}
local cenv = setmetatable({}, { __index = env })
cenv._G, cenv.SERVER, cenv.CLIENT = cenv, false, true
cenv.TW = setmetatable({ Memory = M }, { __index = function() return Any end })
cenv.hook = { Add = function(event, name) steps[name] = event end, Remove = function() end }
local cl = assert(loadfile("lua/tw/cl_scars.lua"))
setfenv(cl, cenv)
local okLoad, why = pcall(cl) if not okLoad then print("cl_scars load: " .. tostring(why)) end
check(steps.TW_MemoryScars == "PostDrawTranslucentRenderables",
	"scars: drawn after the translucent renderables, where the world's ground cannot cover them (got " .. tostring(steps.TW_MemoryScars) .. ")")

-- Each cause leaves its own mark (owner: "the scars are all the explosion effect"): a death leaves blood, a shell or a
-- cook-off a crater with spoil round it, a burning hulk a burn; more deaths in one place leave a bigger stain.
local function Textures(k, n)
	local out = {}
	for _, layer in ipairs(M.ScarLayers and M.ScarLayers({ x = 10, y = 20, z = 0, k = k, n = n }) or {}) do out[#out + 1] = layer.Tex end
	return table.concat(out, " ")
end
local function Size(k, n) local l = M.ScarLayers and M.ScarLayers({ x = 10, y = 20, z = 0, k = k, n = n }) return l and l[1] and l[1].Size or 0 end
check(Textures(M.SCAR_KIND.blood, 1):find("blood") and not Textures(M.SCAR_KIND.blood, 1):find("scorch"), "scars: a death leaves blood, not a scorch")
check(Textures(M.SCAR_KIND.crater, 3):find("crater") and Textures(M.SCAR_KIND.crater, 3):find("rubble"), "scars: a blast leaves a crater with spoil")
check(Textures(M.SCAR_KIND.burn, 3):find("burn"), "scars: a burning hulk leaves a burn")
check(Textures(0, 1):find("scorch"), "scars: an old scar stays a scorch")
check(Size(M.SCAR_KIND.blood, 6) > Size(M.SCAR_KIND.blood, 1), "scars: more deaths in one place leave a bigger stain")
check(Textures(M.SCAR_KIND.blood, 2) == Textures(M.SCAR_KIND.blood, 2), "scars: the same place looks the same on every machine")
local missing = {}
for _, tex in ipairs(M.SCAR_TEXTURES or {}) do if not tex:find("^decals/") then missing[#missing + 1] = tex end end
check(M.SCAR_TEXTURES and #M.SCAR_TEXTURES >= 8 and #missing == 0, "scars: every texture is one of the game's own decals")

-- Cost and fading: a frame builds at most one mesh, one more death rebuilds only its own texture, and the places next
-- to be dropped are drawn thinner, the newest solid.
do
	local function V(x, y, z)
		return setmetatable({ x = x, y = y, z = z }, { __add = function(a, b) return V(a.x + b.x, a.y + b.y, a.z + b.z) end,
			__sub = function(a, b) return V(a.x - b.x, a.y - b.y, a.z - b.z) end, __mul = function(a, k) return V(a.x * k, a.y * k, a.z * k) end,
			__index = { Angle = function() return { Right = function() return V(1, 0, 0) end, Up = function() return V(0, 1, 0) end, RotateAroundAxis = function() end } end } })
	end
	local draw, clock, builds, alphas = nil, 0, 0, {}
	local e = setmetatable({}, { __index = env })
	e._G, e.SERVER, e.CLIENT, e.Vector = e, false, true, V
	e.TW = { Memory = { SCAR_KIND = M.SCAR_KIND, MAX_SCARS = M.MAX_SCARS }, CV = { Memory = { GetBool = function() return true end } } }
	e.RealTime = function() return clock end
	e.Color = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
	e.util = { TraceLine = function(q) return { Hit = true, HitPos = V(q.start.x, q.start.y, 0), HitNormal = V(0, 0, 1) } end }
	e.render = { ComputeLighting = function() return V(0.5, 0.5, 0.5) end, SetMaterial = function() end }
	e.math = setmetatable({ Clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end }, { __index = math })
	e.CreateMaterial = function(name) return name end
	e.Mesh = function() return { BuildFromTriangles = function(_, verts) builds = builds + 1 alphas[#alphas + 1] = verts[1].color.a end, Draw = function() end, Destroy = function() end } end
	e.hook = { Add = function(_, _, fn) draw = fn end, Remove = function() end }
	local f = assert(loadfile("lua/tw/cl_scars.lua"))
	setfenv(f, e)
	f()
	local C = e.TW.Memory
	local function Frames(n)
		local most = 0
		for _ = 1, n do
			clock = clock + 0.1
			local before = builds
			draw(false, false)
			most = math.max(most, builds - before)
		end
		return most
	end
	local list = {}
	for i = 1, 40 do list[i] = { x = i * 100, y = i * 50, z = 0, k = i % 4, n = 1 } end
	C.SetScars(list)
	check(Frames(40) == 1 and builds > 3, "scars: a frame builds one mesh at most, and every texture gets built")
	builds = 0
	list[41] = { x = 5, y = 5, z = 0, k = M.SCAR_KIND.blood, n = 1 }
	C.SetScars(list)
	Frames(40)
	check(builds == 1, "scars: one more death rebuilds its own texture only (built " .. builds .. ")")
	check(C.ScarShade and C.ScarShade(1, 40, 512) == 1 and C.ScarShade(1, 512, 512) <= 0.125 and C.ScarShade(48, 512, 512) == 0.5
		and C.ScarShade(512, 512, 512) == 1, "scars: the places next to be dropped thin out; the others are solid")
	local last = 0
	for i = 1, 512 do local v = C.ScarShade and C.ScarShade(i, 512, 512) or 0 check(v >= last, "scars: older is never more solid than newer") last = v end
end

print(("memory_scars: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
