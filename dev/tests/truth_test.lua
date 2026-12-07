-- Headless test of the truth's rings (lua/tw/sv_truth.lua): run with `luajit dev/tests/truth_test.lua` from the addon.
SERVER = false
TW = nil
local T = dofile("lua/tw/sv_truth.lua")
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end

local r = T.Ring(3)
check(#T.Rows(r) == 0, "truth: an empty ring has no rows")
T.Push(r, 1, 0, 0, 0, "a", 1) T.Push(r, 2, 0, 0, 0, "b", 2)
local rows = T.Rows(r)
check(#rows == 2 and rows[1].t == 1 and rows[2].t == 2, "truth: rows come oldest first")
T.Push(r, 3, 0, 0, 0) T.Push(r, 4, 0, 0, 0) T.Push(r, 5, 0, 0, 0)
rows = T.Rows(r)
check(#rows == 3 and rows[1].t == 3 and rows[3].t == 5, "truth: a full ring keeps the last N, oldest first")
check(#r.T == 3, "truth: a full ring stops growing")
print(("truth: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
