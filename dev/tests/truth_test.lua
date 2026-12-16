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
-- Sight under a real map's fog controller (on, start -500, end 4500, density 1, far clip 5500)
check(T.SightOf(true, -500, 4500, 1, 5500) == 2500, "sight: a dense map fog bounds sight at 60% of its depth")
check(T.SightOf(false, -500, 4500, 1, 0) == math.huge, "sight: fog off and no far clip bound nothing")
check(T.SightOf(false, 0, 0, 1, 5500) == 5500, "sight: the far clip bounds sight on its own")
check(T.SightOf(true, 0, 4000, 0.3, 0) == math.huge, "sight: a thin fog never hides a figure")
check(T.SightOf(true, 100, 50, 1, 0) >= 50, "sight: a fog whose start is past its end is read sanely")
check(T.SightOf(true, "x", nil, nil, "bad") == math.huge, "sight: junk values bound nothing")
local stale = { N = 2, Head = 0, Count = 0, T = {}, X = {}, Y = {}, Z = {}, A = {}, B = {} } -- a ring kept from before the c column
check(pcall(T.Push, stale, 1, 0, 0, 0, "a", "b", 7) and stale.C and stale.C[1] == 7, "ring: a ring missing a column is mended on push, never thrown on")
print(("truth: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
