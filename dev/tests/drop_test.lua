-- Supply drops (sv_drop.lua): each new hot zone gets a crate; a side with a contender near it and no hostile one
-- there claims it.
return function(check, root)
	local savedEvery = PB.Sched.Every
	PB.Sched.Every = function() end
	dofile(root .. "lua/pb/sv_drop.lua")
	PB.Sched.Every = savedEvery
	local d = PB.Drop
	local a, b, c = { Name = "A" }, { Name = "B" }, { Name = "C" }
	local function Hostile(x, y) return not ((x == a and y == c) or (x == c and y == a)) and x ~= y end
	local at = { x = 0, y = 0, z = 0 }
	local function P(x, side, ply) return { Pos = { x = x, y = 0, z = 0 }, Side = side, Ply = ply } end
	check(d.Claimer(at, 300, {}, Hostile) == nil and d.Claimer(at, 300, { P(400, a) }, Hostile) == nil, "drop: nobody near claims nothing")
	check(d.Claimer(at, 300, { P(100, a), P(900, b) }, Hostile) == a, "drop: the only side near the crate claims it")
	check(d.Claimer(at, 300, { P(100, a), P(200, b) }, Hostile) == nil, "drop: a contested crate stays")
	local ply = {}
	local side, who = d.Claimer(at, 300, { P(100, a), P(150, c, ply) }, Hostile)
	check(side == a and who == ply, "drop: allies share a claim, and a player among them is named")
	check(d.Spread(2000) <= d.CLAIM_R * 0.7 and d.Spread(300) <= 120, "drop: the crate lands where a unit taking the zone reaches it")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/pb/sv_war.lua"):find('hook.Run("PB_HotZone"', 1, true) and Src("lua/pb/cl_hud.lua"):find('GetGlobal2Vector("PB_Drop"', 1, true)
		and Src("lua/pb/cl_warmap.lua"):find('GetGlobal2Vector("PB_Drop"', 1, true), "drop: every hot zone drops one, marked on the HUD and the war map")
	-- BF12 follow-up: each side sends its nearest free vehicle for the crate, which a helicopter brings in first.
	if not (PB.Escort and PB.Escort.WingPick) then dofile(root .. "lua/pb/sv_escort.lua") end
	local near, far = { Alive = true, Activated = true, Pos = Vector(100, 0, 0), Base = a, Errand = true }, { Alive = true, Activated = true, Pos = Vector(2000, 0, 0), Base = a }
	check(PB.Escort.WingPick(Vector(0, 0, 0), { near, far }, a, Hostile) == far, "drop: a vehicle already on an errand is not picked again")
	check(d.LEAD > 0 and Src("lua/pb/sv_drop.lua"):find("u:SetOrder", 1, true) and Src("lua/pb/sv_drop.lua"):find("Errand", 1, true), "drop: each side sends a vehicle for the crate")
	check(Src("lua/pb/sv_commander.lua"):find("u.Errand", 1, true) and Src("lua/pb/sv_intel.lua"):find("u.Errand", 1, true), "drop: generals leave a crate runner to its errand")
	check(Src("lua/pb/sv_drop.lua"):find('SetGlobal2Float("PB_DropAt"', 1, true) and Src("lua/pb/cl_hud.lua"):find('GetGlobal2Float("PB_DropAt"', 1, true), "drop: every client sees the helicopter bring the crate in")
end
