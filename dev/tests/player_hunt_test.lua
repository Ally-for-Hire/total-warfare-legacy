-- Harder hunts on players (owner: leave hunt behaviour, make it more extreme; the client gets no warning). A player
-- the side knows about is hunted even when cheap (on foot) and for HuntPlayerAge s after he was last seen (the chase
-- goes on to where he was); a vehicle contact still needs HuntMin worth and HuntAge freshness.
return function(check)
	local gen = PB.General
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
	check(Objective({ Key = "hp7", Cls = "inf", Cost = 40, Pos = Vector(3000, 0, 0), Age = 20, Player = true }),
		"player hunt: a player on foot seen 20 s ago is hunted (cheap and not fresh)")
	check(not Objective({ Key = "u9", Cls = "light", Cost = 40, Pos = Vector(3000, 0, 0), Age = 20 }),
		"player hunt: an AI contact as cheap and as old is not")
	check(Objective({ Key = "hp8", Cls = "armor", Cost = 300, Pos = Vector(5000, 0, 0), Age = 2, Player = true }),
		"player hunt: a player in a tank comes before a free zone")
end
