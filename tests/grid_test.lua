-- Spatial grid (sv_grid.lua, docs/MODEL.md G3): every query returns a superset of the brute-force answer, also after
-- entities moved up to the margin since the build; and a query touches far fewer entries than there are.
return function(Check, Root)
	local G = PB.Grid
	local SavedList, SavedInf, SavedAll, SavedCV = PB.Units.List, PB.Infantry, player.GetAll, PB.CV.EngageRange
	PB.CV.EngageRange = { GetFloat = function() return 9000 end }
	math.randomseed(7)
	local List = {}
	for I = 1, 300 do
		List[I] = { Alive = true, Pos = Vector(math.random(-60000, 60000), math.random(-60000, 60000), 0) }
	end
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
	for I, U in ipairs(List) do PB.Units.List[I] = U end
	PB.Infantry = { Squads = {} }
	player.GetAll = function() return {} end
	G.Build(1000, true)
	-- Move everything by up to 600 u (the margin) after the build: the superset must still hold.
	for _, U in ipairs(List) do
		local A = math.random() * math.pi * 2
		local D = math.random() * 600
		U.Pos = Vector(U.Pos.x + math.cos(A) * D, U.Pos.y + math.sin(A) * D, 0)
	end
	local Out, Missed, Touched, Queries = {}, 0, 0, 500
	for _ = 1, Queries do
		local Px, Py, R = math.random(-60000, 60000), math.random(-60000, 60000), math.random(300, 9000)
		local N = G.Near(Px, Py, R, Out)
		Touched = Touched + N
		local Got = {}
		for I = 1, N do Got[G.Ref[Out[I]]] = true end
		for _, U in ipairs(List) do
			local Dx, Dy = U.Pos.x - Px, U.Pos.y - Py
			if Dx * Dx + Dy * Dy <= R * R and not Got[U] then Missed = Missed + 1 end
		end
	end
	Check(Missed == 0, "grid: every entity within range is returned, even after moving up to the margin (missed " .. Missed .. ")")
	Check(Touched / Queries < 0.25 * #List, "grid: a query returns a small part of the map (" .. math.floor(Touched / Queries) .. " of " .. #List .. ")")
	G.Build(1000.1)
	Check(G.BuiltAt == 1000, "grid: no rebuild inside its period")
	-- Zone capture through the grid: a vehicle in the zone captures it, one outside does not count.
	local Task = PB.Sched.Tasks.zones_capture
	if Task and PB.Zones and PB.Zones.Set then
		local SavedSet, SavedHostile, SavedPB = PB.Zones.Set, PB.BasesHostile, PB.PlayerBase
		local Owner, Cap, Prog = NULL, NULL, 0
		local Zn = { GetPos = function() return Vector(0, 0, 0) end, GetRadius = function() return 600 end, GetProgress = function() return Prog end,
			SetProgress = function(_, V) Prog = V end, GetOwnerBase = function() return Owner end, SetOwnerBase = function(_, B) Owner = B end,
			GetCapBase = function() return Cap end, SetCapBase = function(_, B) Cap = B end, SetContested = function() end, GetManual = function() return true end,
			GetZoneName = function() return "G" end }
		PB.Zones.Set = { [Zn] = true }
		local BA = { GetAlliance = function() return 0 end, SetZonesHeld = function() end, GetFactionName = function() return "A" end }
		PB.BasesHostile = function(A, B) return A ~= B end
		PB.PlayerBase = function() end
		for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
		PB.Units.List[1] = { Alive = true, Pos = Vector(100, 0, 0), Base = BA }
		PB.Units.List[2] = { Alive = true, Pos = Vector(5000, 0, 0), Base = { GetAlliance = function() return 0 end, SetZonesHeld = function() end } }
		for T = 1, 12 do G.Invalidate() Task.Fn(2000 + T) end
		Check(Owner == BA, "grid: zone capture finds the vehicle inside the zone and ignores the one outside")
		PB.Zones.Set, PB.BasesHostile, PB.PlayerBase = SavedSet, SavedHostile, SavedPB
	end
	G.Invalidate()
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
	PB.Units.List, PB.Infantry, player.GetAll, PB.CV.EngageRange = SavedList, SavedInf, SavedAll, SavedCV
	for I, U in ipairs(SavedList or {}) do PB.Units.List[I] = U end
end
