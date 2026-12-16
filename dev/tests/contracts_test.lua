-- Headless test of the prototype's contracts, wave 0 (lua/tw/sh_contracts.lua, dev/PLAN_PROTOTYPE.md section 2), and
-- F7-1's rule: a player's kill is the same death event as a soldier's, plus his soul's name.
-- Run with `luajit dev/tests/contracts_test.lua` from the addon.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end

TW = {}
local chunk = loadfile("lua/tw/sh_contracts.lua")
check(chunk ~= nil, "contracts: the file loads")
if not chunk then print(("contracts: %d passed, %d failed"):format(passed, failed)) os.exit(1) end
chunk()
local C = TW.Contracts

-- School
check(C.School({ Id = "combine", Look = "combine" }) == "combine", "school: Combine")
check(C.School({ Id = "resistance", Look = "rebels" }) == "resistance", "school: Rebels by their look")
check(C.School({ Id = "civil_protection", Look = "police" }) == "combine", "school: Civil Protection dresses as the Combine")
check(C.School("Antlions 3") == "infestation", "school: a side name with a number")
check(C.School({}) == "combine" and C.School(nil) == "combine", "school: unknown is the default dress")

-- Premise
local function Purpose(_, _, side) return ({ combine = "hold", rebels = "raid" })[side:match("^(%S+)"):lower()] or "emerge" end
local p = C.Premise(42, "gm_test", { "Combine 1", "Rebels 2", "", 7 }, Purpose)
check(p.Seed == 42, "premise: keeps the seed")
local f = p.Forces["Combine 1"]
check(f and f.Origin == "sent" and f.Purpose.Verb == "hold" and f.Purpose.Place == "home" and f.School == "combine", "premise: a holding side was sent")
local r = p.Forces["Rebels 2"]
check(r and r.Origin == "native" and r.Purpose.Verb == "raid" and r.School == "resistance", "premise: a raiding side is native")
local n = 0 for _ in pairs(p.Forces) do n = n + 1 end
check(n == 2, "premise: names that are empty or not text are dropped")
local q = C.Premise(42, "gm_test", { "Combine 1" }, Purpose)
check(q.Forces["Combine 1"].Origin == f.Origin and q.Forces["Combine 1"].Purpose.Verb == f.Purpose.Verb, "premise: same inputs, same premise")
for _, force in pairs(p.Forces) do check(C.ORIGINS[force.Origin], "premise: origin is one of the four") end

-- Soul
local s = C.Soul({ Id = "leader:7", Name = "Sgt|Vance\n", Nature = "careful", Strength = -3, Deeds = { 1, 2.7, "x", 0 / 0 } })
check(s and s.Name == "SgtVance" and s.Strength == 0 and #s.Deeds == 2 and s.Deeds[2] == 2, "soul: text, strength and deeds are bounded")
check(C.Soul({ Name = "no id" }) == nil and C.Soul("x") == nil, "soul: no id, no soul")
check(C.Soul({ Id = "a" }).Name == "Unknown", "soul: the stub name is Unknown")
local ally = C.PlayerSoul("STEAM_0:1:42", "Ally")
check(ally and ally.Id == "player:STEAM_0:1:42" and ally.Name == "Ally" and ally.Nature == "player", "soul: a player is a soul of the same shape")

-- Event and F7-1
local here = { X = 120.6, Y = -40.2, Z = 8 }
local bySoldier = C.Death(10, "Combine 1", "Rebels 2", here, "smg1")
local byPlayer = C.Death(11, "Combine 1", ally.Id, here, "smg1")
check(bySoldier and byPlayer, "death: both kills are events")
local same = true
for k in pairs(bySoldier) do if byPlayer[k] == nil then same = false end end
for k in pairs(byPlayer) do if bySoldier[k] == nil then same = false end end
check(same and byPlayer.Kind == bySoldier.Kind, "death: one shape for a player's kill and a soldier's")
check(byPlayer.Where.X == 120 and byPlayer.Where.Y == -41 and byPlayer.Where.Z == 8, "death: at the place, in whole units")
check(C.Line(byPlayer, { [ally.Id] = ally }) == "Ally killed Combine 1 at 120 -41.", "death: the line names him")
check(C.Line(bySoldier, {}) == "Rebels 2 killed Combine 1 at 120 -41.", "death: a soldier's kill names his side")
check(C.Line(C.Death(1, "Combine 1", nil, here), {}) == "someone killed Combine 1 at 120 -41.", "death: no killer, someone")
check(C.Death(1, "a", "b", { X = 0 / 0, Y = 0, Z = 0 }) == nil, "death: no place, no event")
check(C.Event({ Kind = "party", Where = here }) == nil, "event: unknown kinds are refused")
local back = C.Event(byPlayer)
check(back and back.Who == byPlayer.Who and back.Where.Y == byPlayer.Where.Y and back.T == byPlayer.T, "event: survives being cleaned again (a save round trip)")

-- Say
check(TW.Voice.Say == C.Say, "say: the stub stands in until lane L5 writes TW.Voice.Say")
check(C.Say("Combine 1", "contact", { Text = "Contact!" }) == "Contact!" and C.Say("x", "hold") == "hold", "say: returns its line")

print(("contracts: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
