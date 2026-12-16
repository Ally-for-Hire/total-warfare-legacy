-- No contact is special: what a contact has cost a side (its toll: the cost of ours it killed, fading) is what makes
-- it worth hunting. A deadly contact is hunted even cheap, worth more the more it took, and one on a rampage (RampageToll) is taken up at once; a player who has killed nothing is just a
-- contact of his cost. Intel books the toll on the killer's key whoever killed (a TW vehicle, a squad, a player).
-- No hunt clock: a contact stays a hunt while what Intel believes of it (its cost fading unseen, its toll fading) is
-- worth one, and Intel:Sweep forgets it once we look where it was and it is gone.
return function(check, root)
	local gen, intel = TW.General, TW.Intel
	local function World(threat)
		local units = {}
		for i = 1, 4 do units[i] = { Id = i, Cost = 120, Class = "MBT", Pos = Vector(i * 100, 0, 0) } end
		return { Now = 100, Home = Vector(0, 0, 0), Units = units, Roles = { "MBT" }, Income = 5, AtCap = false, Foes = { Vector(30000, 0, 0) },
			Zones = { { Id = 1, Name = "far", Pos = Vector(20000, 0, 0), Radius = 800, Owner = -1, Value = 1, Contact = 0, Enemy = 0 } },
			Threats = { threat } }
	end
	local function Objective(threat)
		local g = gen.New({ Name = "hunt test" })
		local logs = {}
		g.Log = function(m) logs[#logs + 1] = m end
		g:Think(World(threat))
		for _, m in ipairs(logs) do if m:find("objective hunt") then return true end end
		return false
	end
	check(not Objective({ Key = "p7", Cls = "inf", Cost = 40, Pos = Vector(3000, 0, 0), Age = 20, Player = true }),
		"toll hunt: a harmless player on foot seen 20 s ago is no hunt")
	check(Objective({ Key = "p7", Cls = "inf", Cost = 40, Pos = Vector(3000, 0, 0), Age = 20, Player = true, Toll = 500 }),
		"toll hunt: the same player after killing 500 of ours is hunted (cheap and not fresh)")
	check(Objective({ Key = "u9", Cls = "light", Cost = 40, Pos = Vector(3000, 0, 0), Age = 20, Toll = 500 }),
		"toll hunt: so is an AI contact with the same toll: nothing is special about players")
	local stale = { W = World({ Key = "u5", Cls = "armor", Cost = 200, Pos = Vector(3000, 0, 0), Age = 20 }), Cfg = gen.New({ Name = "hunt test" }).Cfg, ZById = {} }
	gen.New({ Name = "hunt test" }):PhaseHunts(stale)
	check(#stale.Hunts == 1, "toll hunt: a contact unseen 20 s that is still believed worth a hunt is a hunt candidate (no age gate)")
	stale = { W = World({ Key = "u5", Cls = "armor", Cost = 60, Pos = Vector(3000, 0, 0), Age = 20 }), Cfg = stale.Cfg, ZById = {} }
	gen.New({ Name = "hunt test" }):PhaseHunts(stale)
	check(#stale.Hunts == 0, "toll hunt: one whose belief has faded under HuntMin is not")
	local src = io.open(root .. "lua/tw/sv_general_think.lua"):read("*a") .. io.open(root .. "lua/tw/sv_general.lua"):read("*a")
	check(not src:find("HuntAge", 1, true) and not src:find("TollAge", 1, true), "toll hunt: no hunt age clocks")
	-- A fresh contact worth a hunt is a candidate on its cost and competes on utility (no toll: a free zone may win).
	local g = gen.New({ Name = "hunt test" })
	local tt = { W = World({ Key = "p8", Cls = "armor", Cost = 300, Pos = Vector(5000, 0, 0), Age = 2, Player = true }), Cfg = g.Cfg, ZById = {} }
	tt.W.Now = 100
	g:PhaseHunts(tt)
	check(#tt.Hunts == 1 and tt.Hunts[1].KillWorth == 0.75, "toll hunt: a fresh player tank is a hunt candidate on its cost, worth no more than any contact")
	-- The war's tempo tips the choice for every contact alike, and nothing changes without it.
	TW.Flow = { Bias = function() return 1.2 end }
	local tipped = { W = tt.W, Cfg = g.Cfg, ZById = {} }
	g:PhaseHunts(tipped)
	TW.Flow = nil
	check(#tipped.Hunts == 1 and math.abs(tipped.Hunts[1].KillWorth - 0.9) < 1e-9, "flow: a hunt in the fight the war is building is worth a little more")
	-- What a side has seen enemy guns do: the best penetration among the contacts it remembers.
	local pens = intel.New()
	check(pens:BestPen() == 0, "intel pen: nothing seen, nothing to armour against")
	pens:See("t1", "armor", 300, Vector(0, 0, 0), 0, nil, 180)
	pens:See("t2", "armor", 300, Vector(10, 0, 0), 0, nil, 420)
	pens:See("t2", "armor", 300, Vector(20, 0, 0), 1, nil, 300)
	pens:See("i1", "inf", 40, Vector(0, 0, 0), 0)
	check(pens:BestPen() == 420, "intel pen: the best round a contact was seen to carry is kept (" .. pens:BestPen() .. ")")
	pens:See("t3", "armor", 300, Vector(0, 0, 0), 0, nil, "x")
	check(pens:BestPen() == 420, "intel pen: a bad number is not a penetration")
	pens:Forget("t2")
	check(pens:BestPen() == 180, "intel pen: a contact that is gone is not planned for")
	local i = intel.New()
	i:Toll("p3", 200, 0)
	i:Toll("p3", 100, 0)
	i:See("p3", "inf", 40, Vector(0, 0, 0), 0, true)
	local t = i:Threats(0)[1]
	check(t and t.Toll == 300, "toll hunt: intel sums what a contact killed (" .. tostring(t and t.Toll) .. ")")
	t = i:Threats(intel.Cfg.TollHalf)[1]
	check(t and math.abs(t.Toll - 150) < 1, "toll hunt: the toll halves every TollHalf s")
end
