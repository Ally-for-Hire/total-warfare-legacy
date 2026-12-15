-- Assaults (sv_assault.lua; territory slice 4, replacing the hot zone): a general launches its main body at a region
-- once it beats the enemy there and has the supply to rebuy what it expects to lose; the launch is announced, the region
-- is worth TW.Assault.VALUE to every general while it lasts, and it ends when the main body turns away.
return function(check, root)
	if not TW.Assault then dofile(root .. "lua/tw/sv_assault.lua") end
	local gen, assault = TW.General, TW.Assault
	check(gen and assault and assault.Note and assault.Value, "assault: the general and sv_assault.lua are loaded")
	if not (gen and assault and assault.Note) then return end
	local function Pt(x, y) return { x = x, y = y, z = 0 } end
	local region = { Valid = true, Name = "C3" }
	local function Zones() return {
		{ Id = 1, Name = "B1", Pos = Pt(4000, 0), Radius = 600, Owner = 1, Value = 1, Contact = 0, Enemy = 0, EnemyCls = {} },
		{ Id = 2, Name = "C3", Ent = region, Pos = Pt(12000, 0), Radius = 600, Owner = -1, Value = 1, Contact = 400, Enemy = 400, EnemyCls = { armor = 400 } },
	} end
	local army = {}
	for i = 1, 6 do army[i] = { Id = i, Cost = 150, Class = "MBT", Pos = Pt(3100 + (i % 4) * 40, (i % 3) * 40) } end
	local function World(now, supply)
		return { Now = now, Home = Pt(0, 0), Zones = Zones(), Units = army, Threats = {}, Roles = { "LT", "IFV", "MBT" }, Income = 15, Supply = supply }
	end
	local g = gen.New()
	local result
	for k = 1, 4 do result = g:Think(World(k * 4, 50)) end
	check(g.Stats.Assaults == 0 and (g.Stats.SupplyWaits or 0) > 0 and result.Assault == nil,
		"assault: massed but short of supply to rebuy its losses, it waits (" .. tostring(g.Stats.SupplyWaits) .. " waits)")
	result = g:Think(World(24, 5000))
	check(g.Stats.Assaults == 1 and result.Assault and result.Assault.Ent == region, "assault: with the supply it launches, and names the region")

	local saved = { Tell = TW.Tell, Drop = TW.CV.SupplyDrop }
	TW.CV.SupplyDrop = { GetInt = function() return 0 end } -- crates: drop_test
	local said, launched, ended = {}, {}, {}
	TW.Tell = function(kind, facts) said[#said + 1] = { Kind = kind, Facts = facts } end -- the one voice (sv_voice.lua)
	hook.Add("TW_AssaultLaunched", "assault_test", function(b, r) launched[#launched + 1] = { b, r } end)
	hook.Add("TW_AssaultEnded", "assault_test", function(b, r, taken) ended[#ended + 1] = { b, r, taken } end)
	local base = { Valid = true, GetFactionName = function() return "Azure" end }
	local owner
	region.GetName, region.GetOwnerBase, region.GetPos = function() return "C3" end, function() return owner end, function() return Vector(1, 2, 3) end
	region.GetRadius = function() return 600 end
	assault.Note(base, region, 10)
	assault.Note(base, region, 12)
	check(#launched == 1 and launched[1][2] == region and #said == 1 and said[1].Kind == "assault_launched" and said[1].Facts.Side == base and said[1].Facts.Place == "C3",
		"assault: told once when it launches, naming its side and region")
	check(assault.Value(region) == assault.VALUE and assault.Value({}) == 1, "assault: the region is worth more to every general while it lasts")
	owner = base
	assault.Note(base, nil, 40)
	check(#ended == 1 and ended[1][3] == true and said[2] and said[2].Kind == "assault_taken" and said[2].Facts.Place == "C3", "assault: ends when the main body turns away; a taken region is told")
	owner = nil
	assault.Note(base, region, 50)
	assault.Note(base, nil, 60)
	check(said[4] and said[4].Kind == "assault_over", "assault: an assault called off without the region is told as over")
	check(assault.Value(region) == 1, "assault: an ended assault adds no worth")
	local src = io.open(root .. "lua/tw/sv_war.lua", "rb") local text = src:read("*a") src:close()
	check(not text:find("TW_HotZone", 1, true) and not text:find("NewHot", 1, true), "assault: the timer-picked hot zone is gone")
	src = io.open(root .. "lua/tw/sv_assault.lua", "rb") text = src:read("*a") src:close()
	check(not text:find("TW.Notify", 1, true), "assault: every announcement goes through TW.Tell, none through TW.Notify")

	hook.Remove("TW_AssaultLaunched", "assault_test")
	hook.Remove("TW_AssaultEnded", "assault_test")
	TW.Tell, TW.CV.SupplyDrop = saved.Tell, saved.Drop
end
