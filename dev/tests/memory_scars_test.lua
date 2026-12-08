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
for i = 1, M.MAX_SCARS do scars[i] = { x = i * 10 - 5000, y = -i * 3, z = -300 + i % 7 } end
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
	if not (b and b.x == math.floor(s.x) and b.y == math.floor(s.y) and b.z == math.floor(s.z)) then same = false end
end
check(same, "scars: each comes back where it was (whole units)")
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
local cl = assert(loadfile("lua/tw/cl_memory.lua"))
setfenv(cl, cenv)
local okLoad, why = pcall(cl) if not okLoad then print("cl_memory load: " .. tostring(why)) end
check(steps.TW_MemoryScars == "PostDrawTranslucentRenderables",
	"scars: drawn after the translucent renderables, where the world's ground cannot cover them (got " .. tostring(steps.TW_MemoryScars) .. ")")

print(("memory_scars: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
