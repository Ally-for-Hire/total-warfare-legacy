-- Headless test of the world does (lua/tw/sv_apply.lua): History's scars; run with `luajit dev/tests/apply_test.lua`
-- from the addon. Minds, Map and Forces are pure rules (rules_test.lua); here only what sv_apply itself decides.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end
TW = {}
timer = { Create = function() end }
Vector = function(x, y, z) return { x = x, y = y, z = z } end
local R = dofile("lua/tw/sv_rules.lua")
local scars = {}
TW.Memory = { Scar = function(pos) scars[#scars + 1] = pos end }
local A = dofile("lua/tw/sv_apply.lua")
local function Mark(x) return { T = 1, Side = "a", X = x, Y = 0, Z = 0 } end

-- A decision made before marks had keys (a file reloaded into a running game keeps the old decision for a second).
R.Now = { Marks = { { X = 1, Y = 2, Z = 3, N = 1 } } }
local ok = pcall(A.Tick)
check(ok and #scars == 0 and A.Stamped == nil, "apply: a decision from before marks had keys is skipped, not half-seeded")
R.Now = { Marks = R.Marks({ Mark(0), Mark(1000) }) }
A.Tick()
check(#scars == 0 and A.Stamped ~= nil, "apply: the marks there at start are taken as old, nothing scarred")
R.Now = { Marks = R.Marks({ Mark(0), Mark(1000), Mark(5000) }) }
A.Tick()
check(#scars == 1 and scars[1].x == 5000, "apply: a new place of death is scarred once")
A.Tick()
check(#scars == 1, "apply: never twice")

print(("apply: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
