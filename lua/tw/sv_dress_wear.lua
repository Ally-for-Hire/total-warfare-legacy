-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- The dress worn over a vehicle's armour: the outer form (Dress.Form), its paint, the fittings (TW.Kit) placed on the
-- drawn shells and raised panels. One path for both generators: version 2 tanks (Foundry.DupeV2) and every
-- version 1 class (Foundry.Dupe), so nothing on the field keeps the plain box look.
TW = TW or {}
local Dress = TW.Dress or {}
TW.Dress = Dress

-- Calls fn(x, y, z) along every edge of a body.
local function AlongEdges(body, fn)
	for _, face in ipairs(body.faces) do
		for i, p in ipairs(face.corners) do
			local q = face.corners[i % #face.corners + 1]
			for k = 0, 7 do
				local t = k / 8
				fn(p.x + (q.x - p.x) * t, p.y + (q.y - p.y) * t, p.z + (q.z - p.z) * t)
			end
		end
	end
end

--- The hull fittings the turret would strike as it turns about ringZ: { [body] = true } for every body of `fittings`
--- not on the turret or gun that reaches inside the turret's radius at its own height.
function Dress.Struck(fittings, turning, ringZ)
	local reach = {} -- whole inch of height -> the turret's greatest radius there
	for _, body in ipairs(turning) do
		if body.part == "turret" then
			AlongEdges(body, function(x, y, z)
				local h = math.floor(y)
				reach[h] = math.max(reach[h] or 0, math.sqrt(x * x + (z - ringZ) ^ 2))
			end)
		end
	end
	local struck = {}
	for _, body in ipairs(fittings) do
		if body.part ~= "turret" and body.part ~= "gun" then
			AlongEdges(body, function(x, y, z)
				local r = reach[math.floor(y)]
				if r and math.sqrt(x * x + (z - ringZ) ^ 2) < r - 1 then struck[body] = true end
			end)
		end
	end
	return struck
end

--- w: { hull, turret = the armour bodies (moved frame); seed, tier, class; trackOut = the track's outer half-width;
--- wheelTop = the road wheels' top y; ringZ, ringSize; at, sign, reach, half = the gun's origin, direction, muzzle
--- distance and half thickness; driver, ammoPlan, skirtPlates, era (Dress.KitShape); paints = the livery's paints;
--- formTurret = false keeps the turret's own shell (a remote weapon station is no tank turret); extras = bodies drawn
--- as they are (a cargo box, gun pods, a radar); base = the vehicle's own design, filling the kit design's gaps (troops,
--- cargo, twin guns); yield = a job step }. Returns looks, paints, collected ({ skin, kit }), or nil and why.
function Dress.Wear(w)
	local look, chassis = TW.Look, TW.Chassis
	if not (look and chassis) then return nil, "the look is not loaded" end
	local yield = w.yield or function() end
	local drawnHull, drawnTurret, collar, _
	if Dress.Form then
		local guard, trackIn = Dress.TrackClearance(w.wheelTop, w.trackOut)
		drawnHull, drawnTurret, _, collar = Dress.Form({ hull = w.hull, turret = w.turret, seed = w.seed, trackOut = w.trackOut,
			guard = guard, trackIn = trackIn, ringZ = w.ringZ, ringSize = w.ringSize })
		if not drawnHull then TW.Print(string.format("[TW] dress form did not form for seed %d; the plain shell is drawn", w.seed)) end
	end
	if not drawnHull then drawnHull, drawnTurret = Dress.Shell(w.hull, "hull"), Dress.Shell(w.turret, "turret") end
	if w.formTurret == false then drawnTurret = Dress.Shell(w.turret, "turret") end
	if not (drawnHull and drawnTurret) then return nil, "a drawn shell did not form" end
	yield()
	if w.formTurret == false then collar = nil end
	Dress.Paint({ drawnHull, drawnTurret, collar }, w.tier, w.seed)
	-- The fittings on the drawn shells, through a shape derived from them; the kit draws the gun too. Without the kit, or
	-- when the gun cannot take the kit's (it faces back), the dress's own barrel stands in.
	local kitBodies = Dress.Barrel(w.at, w.sign, w.reach, w.half)
	local kitShape, kitDesign = Dress.KitShape({ drawnHull = drawnHull, drawnTurret = drawnTurret, at = w.at, sign = w.sign,
		reach = w.reach, ringZ = w.ringZ, ringSize = w.ringSize, class = w.class, driver = w.driver, trackOut = w.trackOut,
		wheelTop = w.wheelTop, ammoPlan = w.ammoPlan, skirtPlates = w.skirtPlates, era = w.era, remote = w.base and w.base.remote, barrel = w.barrel })
	if kitShape and TW.Kit then
		for key, value in pairs(w.base or {}) do
			if kitDesign[key] == nil or key == "kit" or key == "deckFront" or key == "unmanned" then kitDesign[key] = value end
		end
		local surfaces = Dress.KitSurfaces(kitShape, drawnHull, drawnTurret)
		local bodies, placed, dropped = TW.Kit.Bodies(kitDesign, kitShape, w.tier, surfaces)
		kitBodies = bodies
		for i = 3, #surfaces do kitBodies[#kitBodies + 1] = surfaces[i] end -- the fenders
		TW.Print(string.format("[TW] dress kit: %d fittings placed, %d dropped", placed, #dropped))
		yield()
	end
	local skin = { drawnHull, drawnTurret } -- flat paint: the shells, then raised panels
	for _, body in ipairs(w.extras or {}) do skin[#skin + 1] = body end
	if Dress.Panels then
		for _, panel in ipairs(Dress.Panels(skin, w.tier)) do skin[#skin + 1] = panel end
		yield()
	end
	skin[#skin + 1] = collar -- after the panels: the ring carries none
	local turning = {}
	for _, body in ipairs(skin) do turning[#turning + 1] = body end
	for _, body in ipairs(kitBodies) do turning[#turning + 1] = body end
	local struck = Dress.Struck(kitBodies, turning, w.ringZ)
	local clear = {}
	for _, body in ipairs(kitBodies) do
		if not struck[body] then clear[#clear + 1] = body end
	end
	kitBodies = clear
	return look.Parts(skin, kitBodies), Dress.Paints(w.paints), { skin = skin, kit = kitBodies }
end

return Dress
