-- sv_brush.lua and sv_infantry_hitrun.lua: foliage and fog hide a man from sight; raiders shoot, break off and lie quiet.
return function(check, root)
	local saved = { Brush = TW.Brush, Infantry = TW.Infantry, Doctrine = TW.Doctrine, Hook = hook.Add }
	TW.Brush, TW.Infantry = nil, {}
	TW.Doctrine = { Profiles = { guerrilla = { Label = "g" }, standard = { Label = "s" } } }
	hook.Add = function() end
	dofile(root .. "lua/tw/sv_brush.lua")
	dofile(root .. "lua/tw/sv_infantry_hitrun.lua")
	local brush, inf = TW.Brush, TW.Infantry

	check("brush: which models hide a man", function()
		assert(brush.Weight("models/z-o-m-b-i-e/st/trees/st_bush_04.mdl") == 1)
		assert(brush.Weight("models/dimidrol/flora/bulrush_szp_marsh.mdl") == 1)
		assert(brush.Weight("models/z-o-m-b-i-e/st/trees/st_trees_sosna_02.mdl") == 0.35)
		assert(brush.Weight("models/props_foliage/tree_pine_card_cluster_01_skybox.mdl") == 0)
		assert(brush.Weight("models/z-o-m-b-i-e/st/street/st_el_stolb_03_1.mdl") == 0, "a street pole is not a tree")
	end)

	check("brush: fog that goes solid sets how far anyone sees", function()
		local fog = '{ "classname" "env_fog_controller" "fogenable" "1" "fogend" "3000.0" "fogmaxdensity" "1" }'
		assert(brush.FogOf(fog) == 3000)
		assert(brush.FogOf((fog:gsub('"fogmaxdensity" "1"', '"fogmaxdensity" "0.3"'))) == nil, "a haze hides nothing")
		assert(brush.FogOf('{ "classname" "worldspawn" }') == nil)
	end)

	local function Man(x, y, extra)
		local m = extra or {}
		m.GetPos = function() return Vector(x, y, 0) end
		m.IsPlayer, m.IsNPC = function() return false end, function() return false end
		m.TW_Squad = {}
		return m
	end

	check("brush: a man in the bushes is missed far off, noticed close, and given away by firing", function()
		brush.Reset()
		brush.Loaded = true
		for _ = 1, 2 do brush.Add(1600, 0, 0, 1) end
		local viewer, hidden = Man(0, 0), Man(1600, 0)
		local aim = Vector(1600, 0, 40)
		assert(brush.Hides(viewer, hidden, aim, 100), "hidden at 1600 u")
		assert(not brush.Hides(Man(1400, 0), hidden, aim, 100), "noticed at 200 u")
		hidden.TW_Flash = 99
		assert(not brush.Hides(viewer, hidden, aim, 100), "a muzzle flash shows him")
		hidden.TW_Flash = nil
		assert(not brush.Hides(viewer, Man(0, 1600), Vector(0, 1600, 40), 100), "open ground hides nobody")
		assert(not brush.Hides(viewer, { IsPlayer = function() return false end, IsNPC = function() return false end }, aim, 100), "a vehicle does not hide in reeds")
		brush.Fog = 1000
		assert(brush.Hides(viewer, Man(0, 1600), Vector(0, 1600, 40), 100), "past the fog")
		local spot = brush.Spot(Vector(1500, 100, 0), 450)
		assert(spot and math.abs(spot.x - 1600) <= 128, "the clump is found")
		brush.Reset()
		assert(not brush.Hides(viewer, hidden, aim, 100) or brush.Count > 0, "a bare map hides nobody")
	end)

	check("hit and run: shoot, break off, lie quiet, then fight again", function()
		local doctrine, of = TW.Doctrine, TW.Doctrine.Of
		local line, cont, trace = util.TraceLine, util.PointContents, nil
		util.TraceLine = function(data) local o = data.output o.Hit, o.StartSolid, o.HitPos = true, false, Vector(data.start.x, data.start.y, 0) return o end
		util.PointContents = function() return 0 end
		doctrine.Of = function() return doctrine.Profiles.guerrilla end
		brush.Reset()
		brush.Loaded = true
		local enemy = { GetPos = function() return Vector(1000, 0, 0) end, IsValid = function() return true end }
		local goals = {}
		local man = { IsValid = function() return true end, GetEnemy = function() return enemy end,
			SetLastPosition = function(_, at) goals[#goals + 1] = at end, SetSchedule = function() end }
		local squad = { Order = { Type = "raid" }, Pos = Vector(0, 0, 0), Members = { man } }
		assert(inf.HitRun(squad, squad.Members, true, 10) and #goals == 0, "first it holds and shoots")
		assert(inf.HitRun(squad, squad.Members, true, 19) and #goals == 1, "then it breaks off")
		assert(goals[1].x < -300, "away from the enemy")
		assert(inf.HitRun(squad, squad.Members, false, 22), "running")
		assert(inf.HitRun(squad, squad.Members, false, 27), "lying quiet")
		assert(not inf.HitRun(squad, squad.Members, false, 40), "back to its order")
		squad.Swarm = true
		assert(not inf.HitRun(squad, squad.Members, true, 50), "creatures do not")
		doctrine.Of, util.TraceLine, util.PointContents = of, line, cont
		brush.Reset()
	end)

	TW.Brush, TW.Infantry, TW.Doctrine, hook.Add = saved.Brush, saved.Infantry, saved.Doctrine, saved.Hook
end
