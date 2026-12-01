-- The legion (sv_legion.lua): a base buys units of third-party providers from its faction's roster, orders them toward the
-- general's objective by whatever the unit offers, and makes them hostile to the other sides' legion units.
return function(check, root)
	local saved = { P = TW.Providers, F = TW.FactionData, Caps = TW.Caps, CV = TW.CV, BH = TW.BasesHostile, IsValid = IsValid, CurTime = CurTime, hook = hook, Vector = Vector }
	IsValid = function(e) return e ~= nil and e.Valid ~= false end
	local now = 100
	CurTime = function() return now end
	hook = hook or { Add = function() end }
	Vector = Vector or function(x, y, z) return { x = x, y = y, z = z } end
	TW.Providers = nil
	dofile(root .. "lua/tw/sv_providers.lua")
	TW.FactionData = nil
	dofile(root .. "lua/tw/sh_factions.lua")
	TW.Caps = {
		MoveTo = function(unit, pos) unit.Went = pos return true end,
		SetHostile = function(a, b) a.Foe = b b.Foe = a return true end,
		Of = function(unit) return { Moves = not unit.Stuck } end,
	}
	TW.CV = { LegionCap = { GetInt = function() return 2 end } }
	TW.BasesHostile = function(a, b) return a ~= b end
	local made = {}
	TW.Providers.Register("spawnmenu", { Available = function() return true end, Has = function() return true end,
		Spawn = function(entry) local u = { Valid = true, Entry = entry, Remove = function(self) self.Valid = false end } made[#made + 1] = u return u end })
	TW.FactionData.Register({ Id = "zeds", Name = "Zeds", Color = { r = 1, g = 2, b = 3 }, Roster = { { Provider = "spawnmenu", Entry = "npc_zed" }, { Provider = "soldier", Entry = "combine" } } })
	TW.FactionData.Register({ Id = "bots", Name = "Bots", Color = { r = 1, g = 2, b = 3 }, Roster = { { Provider = "spawnmenu", Entry = "npc_bot" } } })
	local function Base(name, points)
		return { Valid = true, TWState = {}, Points = points, GetFactionName = function() return name end, GetPos = function() return Vector(0, 0, 0) end,
			GetPoints = function(self) return self.Points end, SetPoints = function(self, v) self.Points = v end }
	end
	dofile(root .. "lua/tw/sv_legion.lua")
	local legion = TW.Legion
	local zeds, bots = Base("Zeds", 500), Base("Bots", 500)
	local rows = legion.Rows(zeds)
	check(#rows == 1 and rows[1].Entry == "npc_zed", "legion: only roster rows of third-party providers are the legion's (our own soldiers are fielded by their engine)")
	check(#legion.Rows(Base("Nobody", 500)) == 0, "legion: a base that is no faction fields nothing")

	local focus = { GetPos = function() return "OBJ" end }
	legion.Plan(zeds, focus, nil)
	local list = legion.Of(zeds)
	check(#list == 1 and list[1].Entry == "npc_zed" and list[1].TW_Base == zeds and zeds.Points == 460, "legion: a base buys one unit, tags it and pays its price")
	check(list[1].Went == "OBJ", "legion: the unit is ordered toward the general's objective")
	legion.Plan(zeds, focus, nil)
	check(#legion.Of(zeds) == 1, "legion: one purchase per spawn interval")
	now = 120
	legion.Plan(zeds, focus, nil)
	now = 140
	legion.Plan(zeds, focus, nil)
	check(#legion.Of(zeds) == 2, "legion: the cap holds the legion at two")

	legion.Plan(bots, nil, "HUNT")
	local foe = legion.Of(bots)[1]
	check(foe and foe.Foe ~= nil and foe.Went == "HUNT", "legion: a new unit is made hostile to the other sides' units and follows a hunt position when there is no objective")
	local poor = Base("Zeds", 50)
	legion.Plan(poor, focus, nil)
	check(#legion.Of(poor) == 0, "legion: a base short of points buys nothing")
	list[1].Valid = false
	check(#legion.Of(zeds) == 1, "legion: dead units are dropped from the list")
	legion.Clear(zeds)
	check(legion.Units[zeds] == nil and made[1].Valid == false, "legion: a removed base's units are removed with it")

	-- a unit that cannot move is removed and waits for a carrier; once known, later ones never spawn at the base
	local loaded, learned = {}, {}
	TW.Carrier = { Learn = function(key, moves) learned[key] = moves end, Immobile = function(key) return learned[key] == false end,
		Load = function(b, provider, entry) loaded[#loaded + 1] = provider .. ":" .. entry end, Ready = function() return false end }
	TW.Providers.Register("stuck", { Available = function() return true end, Has = function() return true end,
		Spawn = function(entry) local u = { Valid = true, Stuck = true, Remove = function(self) self.Valid = false end } made[#made + 1] = u return u end })
	TW.FactionData.Register({ Id = "rocks", Name = "Rocks", Color = { r = 1, g = 2, b = 3 }, Roster = { { Provider = "stuck", Entry = "rock" } } })
	local rocks = Base("Rocks", 500)
	now = 400
	legion.Plan(rocks, nil, nil)
	check(#legion.Of(rocks) == 0 and made[#made].Valid == false and loaded[1] == "stuck:rock" and learned["stuck:rock"] == false and rocks.Points == 460,
		"legion: a unit that proves unable to move is removed from the base and waits for a carrier, its price paid")
	local before = #made
	now = 420
	legion.Plan(rocks, nil, nil)
	check(#made == before and #loaded == 2, "legion: once known immobile, an entry is never spawned at the base again; it goes straight onto the carrier's load")
	TW.Carrier = nil

	TW.Providers, TW.FactionData, TW.Caps, TW.CV, TW.BasesHostile, IsValid, CurTime, hook, Vector = saved.P, saved.F, saved.Caps, saved.CV, saved.BH, saved.IsValid, saved.CurTime, saved.hook, saved.Vector
end
