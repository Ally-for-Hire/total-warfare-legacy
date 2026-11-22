-- Context: the general's decisions are keyed by the situation (map geometry from the vehicle lanes' clearance, human
-- players among the threats, server load) and start from derived priors: the learned counter's effectiveness times
-- context weights (a tight map favours infantry, an open one armour and guns, a loaded server the cheaper soldier).
-- Records fall back from the specific context to the outcome alone, then to its kind, so learning carries over.
return function(check, root)
	local brain, gen, vn = PB.Brain, PB.General, PB.VNav
	local b = brain.New("ctx_t", { x = { Prior = 0.5 }, y = { Prior = 0.5 } })
	local probe = { Progress = function() return 0 end, Done = function() return false end, Expected = 10 }
	local t = b:Begin("take:Z@tight:bots:ok", probe, 0)
	t:Fail(1, "killed:inf")
	check(b.Rec["take:Z"] and b.Rec["take:Z"][t.Key] and b.Rec["take:Z"][t.Key].Tries == 1, "brain context: a contextual attempt also teaches the outcome without context")
	check(b:Chance("take:Z@open:pvp:ok", t.Key) < 0.5, "brain context: an unseen context falls back to the outcome's record")
	check(gen.Geo and gen.ContextMult and gen.Context and vn.RoomyFrac, "brain context: Gen.Geo, Gen.ContextMult, Gen.Context and VNav.RoomyFrac exist")
	if not (gen.Geo and gen.ContextMult and gen.Context and vn.RoomyFrac) then return end
	check(gen.Geo(0.1) == "tight" and gen.Geo(0.8) == "open" and gen.Geo(0.45) == "mixed" and gen.Geo(nil) == "mixed", "brain context: lane clearance names the geometry")
	check(gen.ContextMult("INF", "tight", 1) > 1 and gen.ContextMult("MBT", "tight", 1) < 1, "brain context: a tight map favours infantry over tanks")
	check(gen.ContextMult("SPG", "open", 1) > 1 and gen.ContextMult("INF", "open", 1) < 1, "brain context: an open map favours guns and armour")
	check(gen.ContextMult("MBT", "mixed", 1) == 1, "brain context: a mixed map at full speed changes nothing")
	check(gen.ContextMult("INF", "mixed", 0.5) > 1 and gen.ContextMult("MBT", "mixed", 0.5) < 1, "brain context: a loaded server leans to the cheaper soldier")
	check(gen.Context({ Geo = 0.1, Lag = 1, Threats = { { Player = true } } }) == "tight:pvp:ok", "brain context: the context names geometry, players and load")
	check(gen.Context({ Lag = 0.5, Threats = {} }) == "mixed:bots:lag", "brain context: no lanes is mixed; a scaled-down governor is lag")
	local savedCl, savedN, savedFrac = vn.Cl, vn.N, vn.RoomyCache
	vn.Cl, vn.N, vn.RoomyCache = string.char(1, 3, 4, 2), 4, nil
	check(vn.RoomyFrac() == 0.5, "brain context: the roomy share is lane nodes a tank's hull fits (" .. tostring(vn.RoomyFrac()) .. ")")
	vn.Cl, vn.N, vn.RoomyCache = savedCl, savedN, savedFrac
	local think = io.open(root .. "lua/pb/sv_general_think.lua"):read("*a")
	local g = io.open(root .. "lua/pb/sv_general.lua"):read("*a")
	check(think:find("Gen.ContextMult(role", 1, true) and g:find('"@" .. Gen.Context(w)', 1, true), "brain context: purchases and attempts use the context")
	local intel = io.open(root .. "lua/pb/sv_intel.lua"):read("*a")
	check(intel:find("Geo =", 1, true) and intel:find("Lag =", 1, true), "brain context: the general's world carries geometry and load")
end
