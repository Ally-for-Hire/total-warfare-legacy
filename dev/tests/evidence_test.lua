-- Headless test of the glance mailbox's door (lua/tw/dev/sv_evidence.lua Ev.Parse): request files are hostile text.
-- Run with `luajit dev/tests/evidence_test.lua` from the addon.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end
AddCSLuaFile = function() end
GetConVar = function() return nil end
timer = { Create = function() end }
unpack = unpack or table.unpack
dofile("lua/tw/dev/sv_evidence.lua")
local P = TW.Evidence.Parse

local r = P("c_look1.txt", "shot\n")
check(r and r.Kind == "c" and r.Id == "look1" and r.Args[1] == "shot", "evidence: shot")
r = P("c_a-b_2.txt", "cam 100 -200.5 30 89 0")
check(r and r.Args[1] == "cam" and r.Args[3] == -200.5 and #r.Args == 6, "evidence: cam with five numbers")
r = P("c_b.txt", "burst 5 2")
check(r and r.Args[2] == 5 and r.Args[3] == 2, "evidence: burst n seconds")
r = P("s_st.txt", "state")
check(r and r.Kind == "s" and r.Id == "st", "evidence: state")

check(P("c_x.txt", "cam 1 2 3 4") == nil, "evidence: cam needs five numbers")
check(P("c_x.txt", "cam 1 2 3 4 5 6") == nil, "evidence: cam takes no sixth word")
check(P("c_x.txt", "cam 1 2 x 4 5") == nil, "evidence: cam refuses a word for a number")
check(P("c_x.txt", "cam 1 2 1e9 4 5") == nil, "evidence: a number past the world is refused")
check(P("c_x.txt", "cam 1 2 inf 4 5") == nil, "evidence: infinity is refused")
check(P("c_x.txt", "burst 21 2") == nil and P("c_x.txt", "burst 0 2") == nil, "evidence: burst is 1 to 20 pictures")
check(P("c_x.txt", "burst 3 31") == nil and P("c_x.txt", "burst 3 -1") == nil, "evidence: burst is 0 to 30 s")
check(P("c_x.txt", "shot now please") == nil, "evidence: shot takes no more words")
check(P("s_x.txt", "shot") == nil, "evidence: s_ takes only state")
check(P("c_x.txt", "state") == nil, "evidence: c_ does not take state")
check(P("c_x.txt", "shot; rcon_password x") == nil, "evidence: nothing chained onto a request")
r = P("c_m.txt", "menu garage")
check(r and r.Args[1] == "menu" and r.Args[2] == "garage", "evidence: menu area")
check(P("c_m.txt", "menu").Args[2] == nil, "evidence: menu alone opens the first area")
check(P("c_x.txt", "menu ../x") == nil and P("c_x.txt", "menu garage X") == nil and P("c_x.txt", "menu a b c") == nil, "evidence: menu takes plain words")
r = P("c_m.txt", "menu bases adjust")
check(r and r.Args[2] == "bases" and r.Args[3] == "adjust", "evidence: menu presses a button by its label")
check(P("c_x.txt", "menu " .. string.rep("a", 17)) == nil, "evidence: menu area is short")
check(P("x_x.txt", "shot") == nil and P("c_.txt", "shot") == nil, "evidence: the file name must be c_<id> or s_<id>")
check(P("c_a b.txt", "shot") == nil and P("c_../x.txt", "shot") == nil, "evidence: an id has no spaces or path")
check(P("c_" .. string.rep("a", 33) .. ".txt", "shot") == nil, "evidence: an id is at most 32 characters")
check(P("c_x.txt", nil) == nil and P(nil, "shot") == nil, "evidence: a missing file or line is refused")

print(("evidence: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
