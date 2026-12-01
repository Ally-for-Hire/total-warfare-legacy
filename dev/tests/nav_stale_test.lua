-- A stale nav (sv_nav.lua Nav.Stale): live gm_desertdriving_2017, the navmesh taken at map start covered only the spawn
-- room under the map; after the map-share rule shipped, "Start war" still placed both armies there until the nav was
-- rebuilt by hand. Start war now rebuilds first.
return function(check, root)
	local nav = TW.Nav
	check(type(nav.Stale) == "function", "nav stale: Nav.Stale exists")
	if type(nav.Stale) ~= "function" then return end
	local saved = { WB = nav.WorldBox, Ready = nav.Ready, Source = nav.Source, Pos = nav.Pos, Count = nav.Count, Set = nav.SourceSetting, AB = TW.ActiveBases }
	local bases = {}
	TW.ActiveBases = function() return bases end
	nav.SourceSetting = function() return "auto" end
	nav.WorldBox = function() return Vector(-15000, -15000, -1000), Vector(15000, 15000, 1000) end
	nav.Ready, nav.Source, nav.Count = true, "navmesh", 2
	nav.Pos = { Vector(-13000, -11600, -10800), Vector(-3600, -4800, -10670) } -- 9.4k x 6.8k of a 30k x 30k world
	check(nav.Stale() == true, "nav stale: a navmesh spanning a corner of the map before any base is stale")
	bases = { {} }
	check(nav.Stale() == false, "nav stale: never once a war runs (its bases were placed on it)")
	bases = {}
	nav.Source = "grid"
	check(nav.Stale() == false, "nav stale: TW's own grid is never stale")
	nav.Source = "navmesh"
	nav.Pos = { Vector(-14000, -14000, 0), Vector(14000, 14000, 0) }
	check(nav.Stale() == false, "nav stale: a navmesh over the whole map is kept")
	local f = io.open(root .. "lua/tw/sv_war.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("TW.Nav.Build(stale)", 1, true) ~= nil, "nav stale: Start war rebuilds a stale nav before placing")
	nav.WorldBox, nav.Ready, nav.Source, nav.Pos, nav.Count, nav.SourceSetting, TW.ActiveBases = saved.WB, saved.Ready, saved.Source, saved.Pos, saved.Count, saved.Set, saved.AB
end
