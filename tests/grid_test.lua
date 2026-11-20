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
	G.Invalidate()
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
	PB.Units.List, PB.Infantry, player.GetAll, PB.CV.EngageRange = SavedList, SavedInf, SavedAll, SavedCV
	for I, U in ipairs(SavedList or {}) do PB.Units.List[I] = U end
end
