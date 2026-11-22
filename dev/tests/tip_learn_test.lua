-- A hull that rolls over on its wheels in a turn learns a tip speed (ws78 data: WTV-12 made 20 of 31 flip deaths in
-- 318 spawns, most within 100 u of the height it drove at and at 30-79 km/h); its turns are then capped below it.
return function(check, root)
	local units, meta = PB.Units, PB.Units.Meta
	check(type(meta.LearnTip) == "function" and type(meta.TurnCap) == "function", "tip: Unit:LearnTip and Unit:TurnCap exist")
	if type(meta.LearnTip) ~= "function" or type(meta.TurnCap) ~= "function" then return end
	local KMH = 0.09144 -- u/s to km/h (sv_unit.lua)
	local function U(id, kmh, dz, hitAgo)
		units.Hull[id] = nil
		return setmetatable({ Entry = { ID = id }, Wheeled = true, PreFlipV = kmh / KMH, PreFlipZ = 100 + dz, Pos = Vector(0, 0, 100),
			LastHit = hitAgo and (50 - hitAgo) or 0 }, { __index = meta })
	end
	local u = U("tip-a", 48, 20)
	u:LearnTip(50)
	local h = units.Hull["tip-a"]
	check(h and h.TipKmh and math.abs(h.TipKmh - 36) < 1, "tip: a rollover at 48 km/h on the level teaches 36 km/h (" .. tostring(h and h.TipKmh) .. ")")
	check(u:TurnCap(false) == 25, "tip: a car's turn cap stays 25 km/h above its tip speed")
	u = U("tip-a2", 24, 0) units.Hull["tip-a2"] = { TipKmh = 16 }
	check(u:TurnCap(false) == 16 and u:TurnCap(true) == 6, "tip: a learned tip speed lowers the turn cap; precision stays slower")
	u:LearnTip(50)
	check(units.Hull["tip-a2"].TipKmh == 16, "tip: a later flip never raises it (24 km/h * 0.75 = 18 > 16)")
	u = U("tip-fall", 60, 300) u:LearnTip(50)
	check(not (units.Hull["tip-fall"] and units.Hull["tip-fall"].TipKmh), "tip: a fall off a ledge is not a rollover")
	u = U("tip-hit", 60, 0, 1) u:LearnTip(50)
	check(not (units.Hull["tip-hit"] and units.Hull["tip-hit"].TipKmh), "tip: a flip a second after a hit is the shell's doing")
	u = U("tip-slow", 15, 0) u:LearnTip(50)
	check(not (units.Hull["tip-slow"] and units.Hull["tip-slow"].TipKmh), "tip: a flip at walking pace teaches nothing")
	u = U("tip-low", 16, 0) units.Hull["tip-low"] = nil u.PreFlipV = 21 / KMH u:LearnTip(50)
	check(units.Hull["tip-low"].TipKmh >= 12, "tip: never below 12 km/h (" .. tostring(units.Hull["tip-low"].TipKmh) .. ")")
	local saved = units.ExportHull()
	units.Hull["tip-a"] = nil
	units.ImportHull(saved)
	check(units.Hull["tip-a"] and units.Hull["tip-a"].TipKmh and math.abs(units.Hull["tip-a"].TipKmh - 36) < 1, "tip: kept with the map's learned data")
	for _, id in ipairs({ "tip-a", "tip-a2", "tip-fall", "tip-hit", "tip-slow", "tip-low" }) do units.Hull[id] = nil end
	-- A flip marks the spot for every route (ws81 fuel: two WTV-12s flipped four times each on one side slope at 3-16
	-- km/h, righted and routed back over it each time). Graph routes avoid it (Nav.MarkBad); lane routes trust its edge less.
	local marks, wedges = {}, {}
	local savedNav, savedVN = PB.Nav, PB.VNav
	PB.Nav = { MarkBad = function(p, w, r) marks[#marks + 1] = { p, w, r } end }
	PB.VNav = { Ready = true, Wedged = function(p, f) wedges[#wedges + 1] = p end }
	local fu = setmetatable({ Entry = { ID = "tip-mark" }, FlipTime = 0, Pos = Vector(10, 20, 0), Vel = Vector(0, 0, 0), PreFlipZ = 0, PreFlipV = 0,
		Fwd = Vector(1, 0, 0), Baseplate = { GetUp = function() return Vector(0, 0, -1) end } }, { __index = meta })
	fu.Unobserved = function() return false end
	fu:FlipStep(1)
	fu:FlipStep(1.5)
	check(#marks == 1 and marks[1][1].x == 10 and #wedges == 1, "tip: a flip marks its spot once, for graph and lane routes (" .. #marks .. ", " .. #wedges .. ")")
	PB.Nav, PB.VNav = savedNav, savedVN
	units.Hull["tip-mark"] = nil
end
