-- Spatial grid (sv_grid.lua, dev/docs/MODEL.md G3): every query returns a superset of the brute-force answer, also after
-- entities moved up to the margin since the build; and a query touches far fewer entries than there are.
return function(check, root)
	local g = PB.Grid
	local savedList, savedInf, savedAll, savedCV = PB.Units.List, PB.Infantry, player.GetAll, PB.CV.EngageRange
	PB.CV.EngageRange = { GetFloat = function() return 9000 end }
	math.randomseed(7)
	local items = {}
	for i = 1, 300 do
		items[i] = { Alive = true, Pos = Vector(math.random(-60000, 60000), math.random(-60000, 60000), 0) }
	end
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end
	for i, u in ipairs(items) do PB.Units.List[i] = u end
	PB.Infantry = { Squads = {} }
	player.GetAll = function() return {} end
	-- A unit whose position went NaN or infinite (a part ACF broke; the chaos gate injects them) is left out of the build
	-- instead of throwing out of it ("table index is NaN" killed the whole build for everyone).
	local nan = 0 / 0
	PB.Units.List[#PB.Units.List + 1] = { Alive = true, Pos = Vector(nan, 5, 0) }
	PB.Units.List[#PB.Units.List + 1] = { Alive = true, Pos = Vector(math.huge, 5, 0) }
	check(pcall(g.Build, 999, true), "grid: a NaN or infinite position does not break the build")
	PB.Units.List[#PB.Units.List] = nil
	PB.Units.List[#PB.Units.List] = nil
	g.Build(1000, true)
	-- Move everything by up to 600 u (the margin) after the build: the superset must still hold.
	for _, u in ipairs(items) do
		local a = math.random() * math.pi * 2
		local d = math.random() * 600
		u.Pos = Vector(u.Pos.x + math.cos(a) * d, u.Pos.y + math.sin(a) * d, 0)
	end
	local out, missed, touched, queries = {}, 0, 0, 500
	for _ = 1, queries do
		local px, py, r = math.random(-60000, 60000), math.random(-60000, 60000), math.random(300, 9000)
		local n = g.Near(px, py, r, out)
		touched = touched + n
		local got = {}
		for i = 1, n do got[g.Ref[out[i]]] = true end
		for _, u in ipairs(items) do
			local dx, dy = u.Pos.x - px, u.Pos.y - py
			if dx * dx + dy * dy <= r * r and not got[u] then missed = missed + 1 end
		end
	end
	check(missed == 0, "grid: every entity within range is returned, even after moving up to the margin (missed " .. missed .. ")")
	check(touched / queries < 0.25 * #items, "grid: a query returns a small part of the map (" .. math.floor(touched / queries) .. " of " .. #items .. ")")
	-- Radii beyond the engage range (unlimited-range vehicles) visit more rings of cells: still a superset.
	local farMissed = 0
	for _ = 1, 50 do
		local px, py, r = math.random(-60000, 60000), math.random(-60000, 60000), math.random(9000, 90000)
		local n = g.Near(px, py, r, out)
		local got = {}
		for i = 1, n do got[g.Ref[out[i]]] = true end
		for _, u in ipairs(items) do
			local dx, dy = u.Pos.x - px, u.Pos.y - py
			if dx * dx + dy * dy <= r * r and not got[u] then farMissed = farMissed + 1 end
		end
	end
	check(farMissed == 0, "grid: a radius beyond the engage range still returns every entity within it (missed " .. farMissed .. ")")
	g.Build(1000.1)
	check(g.BuiltAt == 1000, "grid: no rebuild inside its period")
	-- Zone capture through the grid: a vehicle in the zone captures it, one outside does not count.
	local task = PB.Sched.Tasks.zones_capture
	if task and PB.Zones and PB.Zones.Set then
		local savedSet, savedHostile, savedPB = PB.Zones.Set, PB.BasesHostile, PB.PlayerBase
		local owner, cap, prog = NULL, NULL, 0
		local zn = { GetPos = function() return Vector(0, 0, 0) end, GetRadius = function() return 600 end, GetProgress = function() return prog end,
			SetProgress = function(_, v) prog = v end, GetOwnerBase = function() return owner end, SetOwnerBase = function(_, b) owner = b end,
			GetCapBase = function() return cap end, SetCapBase = function(_, b) cap = b end, SetContested = function() end, GetManual = function() return true end,
			GetZoneName = function() return "G" end }
		PB.Zones.Set = { [zn] = true }
		local ba = { GetAlliance = function() return 0 end, SetZonesHeld = function() end, GetFactionName = function() return "A" end }
		PB.BasesHostile = function(a, b) return a ~= b end
		PB.PlayerBase = function() end
		for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end
		PB.Units.List[1] = { Alive = true, Pos = Vector(100, 0, 0), Base = ba }
		PB.Units.List[2] = { Alive = true, Pos = Vector(5000, 0, 0), Base = { GetAlliance = function() return 0 end, SetZonesHeld = function() end } }
		for t = 1, 12 do g.Invalidate() task.Fn(2000 + t) end
		check(owner == ba, "grid: zone capture finds the vehicle inside the zone and ignores the one outside")
		PB.Zones.Set, PB.BasesHostile, PB.PlayerBase = savedSet, savedHostile, savedPB
	end
	g.Invalidate()
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end
	PB.Units.List, PB.Infantry, player.GetAll, PB.CV.EngageRange = savedList, savedInf, savedAll, savedCV
	for i, u in ipairs(savedList or {}) do PB.Units.List[i] = u end
end
