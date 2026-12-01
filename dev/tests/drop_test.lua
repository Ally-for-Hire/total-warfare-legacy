-- Supply drops (sv_drop.lua): each new hot zone gets a crate; a side with a contender near it and no hostile one
-- there claims it.
return function(check, root)
	local savedCreate = timer.Create
	timer.Create = function() end
	dofile(root .. "lua/pb/sv_drop.lua")
	timer.Create = savedCreate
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
	-- Prisoners walk with their captor's base (Inf.Surrender) but claim nothing for it.
	do
		local sU, sI, sGH = PB.Units, PB.Infantry, player.GetHumans
		local function Squad(captive) return { Pos = Vector(10, 0, 0), Base = { Valid = true }, Captive = captive, Bailed = captive } end
		PB.Units, PB.Infantry, player.GetHumans = { All = function() return {} end }, { Squads = { Squad(true), Squad(nil) } }, function() return {} end
		local list = d.Gather and d.Gather(false) or {}
		check(#list == 1, "drop: a captured squad claims no crate for its captor (" .. #list .. " contenders)")
		PB.Units, PB.Infantry, player.GetHumans = sU, sI, sGH
	end
	check(d.Spread(2000) <= d.CLAIM_R * 0.7 and d.Spread(300) <= 120, "drop: the crate lands where a unit taking the zone reaches it")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/pb/sv_drop.lua"):find('hook.Add("PB_AssaultLaunched"', 1, true) and Src("lua/pb/cl_hud.lua"):find('GetGlobal2Vector("PB_Drop"', 1, true)
		and Src("lua/pb/cl_warmap.lua"):find('GetGlobal2Vector("PB_Drop"', 1, true), "drop: every assault drops one, marked on the HUD and the war map")
	-- BF12 follow-up: each side sends its nearest free vehicle for the crate, a cache on the ground (nothing off-map).
	if not (PB.Escort and PB.Escort.WingPick) then dofile(root .. "lua/pb/sv_escort.lua") end
	local near, far = { Alive = true, Activated = true, Pos = Vector(100, 0, 0), Base = a, Errand = true }, { Alive = true, Activated = true, Pos = Vector(2000, 0, 0), Base = a }
	check(PB.Escort.WingPick(Vector(0, 0, 0), { near, far }, a, Hostile) == far, "drop: a vehicle already on an errand is not picked again")
	check(Src("lua/pb/sv_drop.lua"):find("u:SetOrder", 1, true) and Src("lua/pb/sv_drop.lua"):find("Errand", 1, true), "drop: each side sends a vehicle for the crate")
	check(Src("lua/pb/sv_commander.lua"):find("Commandable", 1, true) and Src("lua/pb/sv_general.lua"):find("Commandable", 1, true) and Src("lua/pb/sv_intel.lua"):find("u.Errand", 1, true), "drop: generals leave a crate runner to its errand")
	check(not Src("lua/pb/sv_drop.lua"):find("PB_DropAt", 1, true) and not Src("lua/pb/cl_hud.lua"):find("ClientsideModel(HELI", 1, true), "drop: no drawn-only helicopter; the crate is a real prop on the ground")
	-- Salvage: infantry or a player on foot strip a wreck for a share of its price; vehicles do not, rivals block it.
	local s1, s2 = {}, {}
	local function H(x, y) return x ~= y end
	local wrecks = { { Pos = Vector(0, 0, 0), Price = 200, Until = 100 }, { Pos = Vector(5000, 0, 0), Price = 100, Until = 100 }, { Pos = Vector(9000, 0, 0), Price = 100, Until = 5 } }
	local got = PB.Drop.Salvage(wrecks, { { Pos = Vector(100, 0, 0), Side = s1 }, { Pos = Vector(5100, 0, 0), Side = s1 }, { Pos = Vector(5050, 0, 0), Side = s2 } }, 10, H)
	check(#got == 1 and got[1].Side == s1 and got[1].Supply == math.floor(200 * PB.Drop.SALVAGE_SHARE), "salvage: a side alone at a wreck strips it for a share of its price")
	check(#wrecks == 1 and wrecks[1].Pos.x == 5000, "salvage: stripped and cleared-away wrecks leave the list; a contested one stays")
	check(PB.Drop.NearWreck(wrecks, Vector(4000, 0, 0), 1500) == wrecks[1] and PB.Drop.NearWreck(wrecks, Vector(0, 0, 0), 1500) == nil, "salvage: a spare squad finds a wreck close by, not a far one")
	local inf = Src("lua/pb/sv_infantry.lua")
	check(inf:find("NearWreck", 1, true) and inf:find("elseif s.Bailed then", 1, true), "salvage: spare squads walk to a near wreck; a bailed crew keeps running home")
	-- A war that ends with a crate unclaimed takes the crate (and its HUD mark) with it.
	do
		local sAB, removed = PB.ActiveBases, 0
		PB.ActiveBases = function() return {} end
		d.Crate, d.Ground = { Valid = true, Remove = function() removed = removed + 1 end }, Vector(0, 0, 0)
		if d.Claim then d.Claim() end
		check(removed == 1 and d.Crate == nil, "drop: with no war on, an unclaimed crate is cleared")
		PB.ActiveBases = sAB
	end
end
