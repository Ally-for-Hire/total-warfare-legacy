-- ACF switches off parts that reach into each other. Every vehicle the war or the designer builds is checked with the
-- parts' own collision meshes before it is pasted (sv_fit.lua), and nothing ACF would switch off may be left in it.
return function(check)
	if not bit then bit = require("bit") end
	local saved = { TW = TW, Vector = Vector, Angle = Angle, Color = Color, util = util, file = file, count = table.Count, print = print }
	local v = {}
	v.__index = v
	function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, v) end
	function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
	function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	v.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
	v.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
	v.__mul = function(a, b) if type(a) == "number" then a, b = b, a end return Vector(a.x * b, a.y * b, a.z * b) end
	v.__unm = function(a) return Vector(-a.x, -a.y, -a.z) end
	util = { CRC = function(t) return tostring(#t) end, Compress = function(t) return t end, TableToJSON = function() return "x" end }
	file = { Read = function() return nil end }
	table.Count = table.Count or function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
	TW = { Print = function() end }
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_rounds_table", "sv_rounds",
		"sv_fit_table", "sv_fit", "sv_chassis", "sv_foundry", "sv_dress", "sv_dress_skin", "sv_dress_form", "sv_dress_wear", "sv_form", "sv_toolkit",
		"sv_designer", "sv_pack", "sv_loft", "sv_views", "sv_arrange", "sv_mission", "sv_support", "sv_support_air", "sv_concept_parts",
		"sv_concept_form", "sv_concept", "sv_detail", "sv_detail_kinds", "sv_detail_air", "sv_concept_vehicle" }) do
		dofile("lua/tw/" .. name .. ".lua")
	end
	local function Part(class, model, x, userData)
		return { Class = class, Model = model, PhysicsObjects = { [0] = { Pos = Vector(x, 0, 0), Angle = Angle(0, 0, 0) } }, ACF_UserData = userData }
	end
	local seated = TW.Chassis.SEATED[2]
	local motor = "models/acf/core/t_drive_e.mdl"
	local made = { Entities = { Part("acf_crew", seated.model, 0, { CrewTypeID = "Gunner" }),
		Part("acf_turret_motor", motor, 6, { CompSize = 1 }) } }
	made.Entities[2].PhysicsObjects[0].Pos.z = 20
	check(#TW.Fit.Overlaps(made) == 1, "fit: a motor inside a gunner is seen")
	check(#TW.Fit.Settle(made) == 0, "fit: it is moved clear")
	made.Entities[2].PhysicsObjects[0].Pos = Vector(40, 0, 20)
	check(#TW.Fit.Overlaps(made) == 0, "fit: parts that stand apart are left alone")

	local function Left(dupe, name, bad)
		for _, o in ipairs(TW.Fit.Overlaps(dupe)) do bad[#bad + 1] = name .. " " .. o.a .. "/" .. o.b end
	end
	local bad, war = {}, 0
	for _, class in ipairs({ "tank", "ifv", "apc", "spg", "aa", "supply" }) do
		for tier = 0, 3 do
			for seed = 1, 3 do
				local dupe = TW.Foundry.Dupe({ Class = class, Seed = seed * 977 + tier, Tier = tier, Livery = "woodland" })
				if dupe then war = war + 1 Left(dupe, class .. " t" .. tier .. " s" .. seed, bad) end
			end
		end
	end
	check(war == 72 and #bad == 0, "fit: no war vehicle has parts ACF would switch off (" .. war .. " built, " .. #bad .. ": " .. tostring(bad[1]) .. ")")
	local hunter, propelled, clash = TW.Foundry.Dupe({ Class = "ifv", Seed = 4242, Tier = 2, Livery = "woodland", Missile = "hellfire" }), 0, {}
	for _, e in pairs(hunter and hunter.Entities or {}) do
		local data = e.Class == "acf_ammo" and e.ACF_UserData
		if data and data.Weapon.Type == TW.Chassis.MISSILES.hellfire.id and data.AmmoType.Data.PropellantScale == 1 and data.AmmoType.Data.RoundLength == 86 then propelled = propelled + 1 end
	end
	check(propelled == 1, "fit: a missile carrier's crate asks for a whole round with its propellant, so its missiles leave the rail (" .. propelled .. ")")
	if hunter then Left(hunter, "missile carrier", clash) end
	check(hunter ~= nil and #clash == 0, "fit: its launcher, crate and computer touch nothing ACF would switch off (" .. tostring(clash[1]) .. ")")
	-- every vital part sits inside armour: the reload crate (64 long, 40 wide, 10 high) lies wholly within its own bin
	local crate, rack, bin
	for _, e in pairs(hunter and hunter.Entities or {}) do
		local data = e.Class == "acf_ammo" and e.ACF_UserData
		if data and data.Weapon.Type == TW.Chassis.MISSILES.hellfire.id then crate = e end
		if e.Class == "acf_rack" then rack = e end
	end
	for _, e in pairs(hunter and hunter.Entities or {}) do
		if crate and e.Class == "starfall_prop" and e.BuildDupeInfo.DupeParentID == crate.BuildDupeInfo.DupeParentID and #e.sfmeshdata == 6 then
			local c, o, lo, hi = crate.PhysicsObjects[0].Pos, e.PhysicsObjects[0].Pos, {}, {}
			for _, convex in ipairs(e.sfmeshdata) do
				for _, q in ipairs(convex) do
					for _, k in ipairs({ "x", "y", "z" }) do
						local v = o[k] + q[k]
						lo[k], hi[k] = math.min(lo[k] or v, v), math.max(hi[k] or v, v)
					end
				end
			end
			if lo.x < c.x - 20 and hi.x > c.x + 20 and lo.y < c.y - 32 and hi.y > c.y + 32 and lo.z < c.z - 5 and hi.z > c.z + 5 then bin = e end
		end
	end
	check(bin ~= nil and rack ~= nil and crate.BuildDupeInfo.DupeParentID ~= rack.BuildDupeInfo.DupeParentID,
		"fit: the reload crate sits in an armoured bin on the turret, which it turns with (the rack elevates outside it)")

	local designed, left = 0, {}
	for _, name in ipairs({ "mbt", "light_tank", "tank_destroyer" }) do
		for seed = 1, 6 do
			local built = TW.Concept.Chassis(name, seed)
			if built then
				designed = designed + 1
				Left(TW.Concept.Dupe(built, { Livery = "woodland", Tier = 3, Seed = seed }), name .. " " .. seed, left)
			end
		end
	end
	check(designed >= 16 and #left == 0, "fit: no designed vehicle has parts ACF would switch off (" .. designed .. " built, " .. #left .. ": " .. tostring(left[1]) .. ")")

	TW, Vector, Angle, Color, util, file, table.Count, print = saved.TW, saved.Vector, saved.Angle, saved.Color, saved.util, saved.file, saved.count, saved.print
end
