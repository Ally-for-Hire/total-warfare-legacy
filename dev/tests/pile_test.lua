-- The material pile beside an unfinished building lies on the ground under it, not at the building's own height
-- (seen on gm_marsh: crates hung at chest height and soldiers showed only their legs under them).
local V = {}
V.__index = V
function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V) end
V.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function V:Rotate() end
function Angle(p, y, r) return { p = p, y = y, r = r } end
function Color() return {} end
function Material() return {} end
TW = { Kits = { GRID = 64, SLAB = 8, STYLES = { any = { Life = {} } }, DEFS = { hut = { W = 2, D = 2, H = 1 } } }, Structure = { STAGES = { 1, 2, 3 } } }
util = { PrecacheModel = function() end, IsValidModel = function(m) return m:find("props_junk") ~= nil end }
MASK_SOLID_BRUSHONLY, RENDERGROUP_OPAQUE = 1, 1
local GROUND = -40 -- the ground lies under the building's origin (it stands on a slab over a slope)
util.TraceLine = function(t) return { Hit = true, HitPos = Vector(t.start.x, t.start.y, GROUND) } end
local placed = {}
function ClientsideModel(model)
	local prop = { SetAngles = function() end, OBBCenter = function() return Vector(0, 0, 0) end,
		OBBMins = function() return Vector(-20, -20, -20) end, Remove = function() end }
	prop.SetPos = function(_, p) placed[#placed + 1] = { Model = model, Bottom = p.z - 20 } end
	return prop
end
local site = { GetStyle = function() return "any" end, GetKind = function() return "hut" end, GetStage = function() return 1 end,
	GetAngles = function() return Angle(0, 0, 0) end, IsDormant = function() return false end,
	LocalToWorld = function(_, v) return v end }
ents = { FindByClass = function() return { site } end, GetAll = function() return {} end }
IsValid = function(e) return e ~= nil end
local scan
timer = { Create = function(_, _, _, fn) scan = fn end }
hook = { Add = function() end }

dofile("lua/tw/cl_structure_life.lua")
scan()

local fails = 0
local function check(ok, what) if not ok then fails = fails + 1 print("FAIL " .. what) end end
check(#placed > 0, "pile: something is piled")
for _, p in ipairs(placed) do check(math.abs(p.Bottom - GROUND) < 1, "pile: " .. p.Model .. " rests on the ground, bottom " .. p.Bottom) end
print(fails == 0 and ("pile_test: ok, " .. #placed .. " pieces on the ground") or ("pile_test: " .. fails .. " failed"))
os.exit(fails == 0 and 0 or 1)
