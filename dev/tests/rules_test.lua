-- Headless test of the rules (lua/tw/sv_rules.lua), one or more checks per pillar; run with
-- `luajit dev/tests/rules_test.lua` from the addon. Cells are sets of 32-bit words as sv_know.lua keeps them.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end
TW = {}
local R = dofile("lua/tw/sv_rules.lua")
local function Set(...) local w = { 0, 0 } for _, c in ipairs({ ... }) do local i = math.floor((c - 1) / 32) + 1 w[i] = bit.bor(w[i], bit.lshift(1, (c - 1) % 32)) end return w end

-- Players
local he = { Now = Set(1, 2), Soon = Set(1, 2, 3) }
check(R.Tier(2, { he }) == "Body", "players: a row he sees is a body")
check(R.Tier(3, { he }) == "Body", "players: a row he could soon see is a body")
check(R.Tier(40, { he }) == "Abstract", "players: a row nobody can see may be abstract")
check(R.Tier(0, { he }) == "Body", "players: a row with no nav area under it is a body, to be safe")
check(R.Tier(40, { he, { Soon = nil } }) == "Body", "players: a player whose sight is unknown may see anything")
check(R.Tier(40, {}) == "Abstract", "players: with nobody watching, every row on a cell may be abstract")
local seen = R.Witness({}, he.Now, 3, { 11, 12, 13 }, { 1, 40, 41 })
check(seen[11] and not seen[12], "players: a row in his Now is witnessed, one out of it is not")
seen = R.Witness(seen, Set(40), 2, { 11, 12 }, { 41, 40 })
check(seen[11] and seen[12], "players: a witnessed row stays witnessed after he looks away")
seen = R.Witness(seen, Set(), 1, { 12 }, { 40 })
check(not seen[11], "players: a row that is gone is no longer listed")
check(R.Heard(2500 ^ 2, true) and not R.Heard(2500 ^ 2, false), "players: a shot carries 3000 u on open ground, 1000 u through walls")
check(R.Heard(900 ^ 2, false) and not R.Heard(3100 ^ 2, true), "players: near shots are heard through walls, none past 3000 u")

-- Minds
check(R.Target(nil) == nil and R.Target({}) == nil, "minds: a side that knows of no enemy has no target")
local t = R.Target({ rebels = { T = 5, X = 1, Y = 2, Z = 3 }, zombies = { T = 9, X = 7, Y = 8, Z = 9 } })
check(t.Enemy == "zombies" and t.X == 7 and t.T == 9, "minds: the target is the freshest place an enemy was known")

-- Map
local vis = { Set(1, 2, 3, 4, 5, 6, 7, 8), Set(2, 3), Set(3, 1, 2), Set(4, 1, 2), Set(5, 1, 2), Set(6) }
local uses, mid = R.Uses(vis, 6)
check(mid == 3, "map: the median cell sees 3 cells")
check(uses[1] == "watch" and uses[3] == "open" and uses[6] == "cover", "map: many is a watch post, few is cover, the rest is open")

-- Install
local kinds = { zombie = { "z.mdl" }, hunter = { "h.mdl" }, both = { "z.mdl", "h.mdl" } }
local server = { SProps = true, Models = { ["z.mdl"] = true, ["h.mdl"] = true } }
local client = { SProps = false, Models = { ["z.mdl"] = true } }
local names, sprops = R.Allowed(kinds, { server, client })
check(#names == 1 and names[1] == "zombie", "install: a kind is fielded only if every machine has all its models")
check(sprops == false, "install: SProps only if every machine has it")
names, sprops = R.Allowed(kinds, { server })
check(#names == 3 and sprops == true, "install: the server alone allows all it has")
check(#R.Allowed(kinds, {}) == 0, "install: with no machine known, nothing is fielded")

-- Bodies
local hp, dead = R.Hit(100, 30)
check(hp == 70 and not dead, "bodies: a hit takes its amount")
hp, dead = R.Hit(20, 50)
check(hp == 0 and dead, "bodies: a hit past zero kills and leaves 0")
check(R.Hit(50, -10) == 50 and R.Hit(50, 0 / 0) == 50 and R.Hit(50, "9") == 50, "bodies: a bad amount does nothing")
check(R.Hit(50, math.huge) == 0, "bodies: an infinite hit kills, never goes below 0")

-- Forces
local p1 = R.Purpose(1234, "cmdr_nova", "combine")
check(p1 == R.Purpose(1234, "cmdr_nova", "combine"), "forces: the same world gives the same purpose")
local all = {}
for seed = 1, 60 do all[R.Purpose(seed, "cmdr_nova", "drifters")] = true end
check(all.hold and all.raid and all.emerge, "forces: seeds reach every purpose")

-- History
local marks = R.Marks({ { T = 1, Side = "a", X = 10, Y = 10, Z = 0 }, { T = 2, Side = "a", X = 100, Y = 60, Z = 20 }, { T = 3, Side = "b", X = 900, Y = 10, Z = 0 } })
check(#marks == 2 and marks[1].N == 2 and marks[1].First == 1 and marks[1].Last == 2, "history: deaths in one place make one mark with a count")
check(#R.Marks({}) == 0, "history: no deaths, no marks")

-- Cost
check(R.BodyCap({ TickMs = 15, WorstGapMs = 48, HeapGrowKBs = 1000, EdictRoom = 5000 }, 24) == 24, "cost: within budget the war's cap stands")
check(R.BodyCap({ TickMs = 15, WorstGapMs = 120, EdictRoom = 5000 }, 24) == 12, "cost: a worst gap of 8 ticks halves the cap")
check(R.BodyCap({ TickMs = 15, HeapGrowKBs = 8192, EdictRoom = 5000 }, 24) == 6, "cost: heap growth of 8 MB/s quarters it")
check(R.BodyCap({ TickMs = 15, EdictRoom = 1034 }, 24) == 10, "cost: the last 1024 edicts are kept")
check(R.BodyCap({ TickMs = 15, WorstGapMs = 10000 }, 24) == 4, "cost: never under 4")
-- A collected heap swings by megabytes a second without growing; only a rising floor is growth.
local saw, leak = {}, {}
for t = 1, 120 do
	saw[t] = { t = t, x = 100000 + (t % 8) * 20000 }
	leak[t] = { t = t, x = 100000 + (t % 8) * 20000 + t * 4096 }
end
check(R.HeapGrowth and R.HeapGrowth(saw) == 0, "cost: a sawtooth heap is not growing")
check(R.HeapGrowth and math.abs(R.HeapGrowth(leak) - 4096) < 800, "cost: a leak under the sawtooth still shows")
check(R.HeapGrowth and R.HeapGrowth({ saw[1], saw[2], saw[3] }) == nil, "cost: a few seconds say nothing")

-- Level 4 reads: what a spare squad is sent to, where a use is nearest, Body now, fielded now
local home, near, far = { X = 0, Y = 0, Z = 0 }, { X = 1500, Y = 0, Z = 0 }, { X = 9000, Y = 0, Z = 0 }
local post = { X = 10, Y = 20, Z = 0 }
check(R.Order("raid", home, far, post).Why == "search", "order: a raiding side goes after what it knew, however far")
check(R.Order("hold", home, near, post).Why == "search", "order: a holding side goes after what it knew close to home")
local held = R.Order("hold", home, far, post)
check(held.Why == "watch" and held.X == 10, "order: a holding side does not chase; it takes its watch post")
check(R.Order("emerge", home, far, post).Why == "cover", "order: an emerging side waits in cover")
check(R.Order("raid", home, nil, post) == nil and R.Order("hold", home, far, nil) == nil, "order: nothing known and no post, no order")
local nuses = { "open", "watch", "cover", "watch" }
check(R.Nearest(nuses, { 0, 100, 0, 900 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 4, "watch", 800, 0, 0) == 4, "map: the nearest cell of a use")
check(R.Nearest(nuses, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 4, "none", 0, 0, 0) == nil, "map: no cell of that use, none")
-- Level 6, Map: a post is counted from the threat (live, the nearest "cover" cell was open toward the enemy).
-- Five cells on a line; the threat stands in cell 5 and sees cells 2 and 4 (and itself). Home is at cell 1.
local function Words(...) local w = { 0 } for _, c in ipairs({ ... }) do w[1] = bit.bor(w[1], bit.lshift(1, c - 1)) end return w end
local pvis = { Words(1, 2), Words(1, 2, 5), Words(3), Words(4, 5), Words(2, 4, 5) }
local px, py, pz = { 0, 100, 200, 300, 400 }, { 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0 }
local puses = { "open", "cover", "cover", "watch", "open" }
check(R.Post(puses, pvis, px, py, pz, 5, "cover", 0, 0, 0, 5) == 3,
	"map: cover is the nearest cover cell the threat cannot see, not the nearest cover cell")
check(R.Post(puses, pvis, px, py, pz, 5, "watch", 0, 0, 0, 5) == 4, "map: a watch post sees the threat")
local blind = { "open", "open", "open", "open", "open" }
check(R.Post(blind, pvis, px, py, pz, 5, "cover", 0, 0, 0, 5) == 1, "map: no cover cell hidden from it: the nearest hidden cell")
check(R.Post(blind, pvis, px, py, pz, 5, "watch", 0, 0, 0, 5) == 2, "map: no watch cell sees it: the nearest cell that does")
check(R.Post(puses, pvis, px, py, pz, 5, "cover", 0, 0, 0, nil) == 2, "map: no threat known: the nearest cell of the use")

-- Level 6, Forces: a purpose comes from what a side is (the owner's premise: the Combine sent to hold, the Resistance
-- raids, antlions emerged); the seed decides only for a side with no known nature.
for seed = 1, 20 do
	check(R.Purpose(seed, "cmdr_nova", "combine 1") == "hold" and R.Purpose(seed, "gm_x", "rebels 2") == "raid"
		and R.Purpose(seed, "cmdr_nova", "antlions 3") == "emerge", "forces: a side's nature decides its purpose (seed " .. seed .. ")")
end
local free = {}
for seed = 1, 60 do free[R.Purpose(seed, "cmdr_nova", "scavengers 4")] = true end
check(free.hold and free.raid and free.emerge, "forces: a side with no known nature still draws from the seed")

R.Viewers, R.Now = nil, nil
check(R.IsBody(40) and not R.Fielded("zombie"), "apply: before the first decision every row is a body and no kind is fielded")
R.Viewers, R.Now = { he }, { KindSet = { zombie = true } }
check(R.IsBody(2) and not R.IsBody(40), "apply: after it, Body follows the players' sight")
check(R.Fielded("zombie") and not R.Fielded("hunter"), "apply: only decided kinds are fielded")

print(("rules: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
