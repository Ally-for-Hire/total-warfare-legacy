-- The Rival, the deciding half (sv_rival.lua watches and builds): from what a side has seen of a player's vehicle, where it
-- is weakest and what really beats it. Every millimetre is ACF's (the faces measured on the vehicle, the guns from
-- TW.RoundTable). Pure Lua.
TW = TW or {}
local Rival = TW.Rival or {}
TW.Rival = Rival

Rival.MARGIN = 1.15 -- penetration to spare, as TW.Rounds keeps (slope and range)
Rival.HEAT_MARGIN = 1.05 -- a shaped charge loses nothing with range: less to spare
Rival.TEAM_PEN = 400 -- mm an anti-tank team's guided missile defeats (sv_infantry_missile.lua, TargetPen)
-- Cheapest first: a light autocannon carrier before a tank, a small gun before a big one.
Rival.BUILDS = { { "ifv", 0 }, { "ifv", 1 }, { "ifv", 2 }, { "ifv", 3 }, { "tank", 0 }, { "tank", 1 }, { "tank", 2 }, { "tank", 3 } }
local FACES = { "rear", "side", "front" } -- a tie goes to the face it is nicest to be shot at from

--- The thinnest face seen: its name and mm, or nil when none has been.
function Rival.Weakest(faces)
	local name, mm
	for _, face in ipairs(FACES) do
		local v = faces[face]
		if v and (not mm or v < mm) then name, mm = face, v end
	end
	return name, mm
end

-- The guided-missile carrier, when the front is past every gun and its warhead still gets through: a copy of opts.Carrier
-- ({ Class, Tier, Pen (HEAT mm), Caliber, Ammo, Missile }), else nil.
local function Carrier(read, opts)
	local carrier, front = opts.Carrier, read.Faces.front
	local heat = front and (read.Heat and read.Heat.front or front)
	if not (opts.Vehicles and carrier and front) or carrier.Pen < heat * Rival.HEAT_MARGIN then return nil end
	if Rival.Build(front * Rival.MARGIN, opts.BestPen) then return nil end -- a gun does it cheaper
	return { Class = carrier.Class, Tier = carrier.Tier, Pen = carrier.Pen, Caliber = carrier.Caliber, Ammo = carrier.Ammo, Missile = carrier.Missile }
end

--- The cheapest build whose best round gets through need mm: { Class, Tier, Pen, Caliber, Ammo } or nil. bestPen(class, tier)
--- returns pen, caliber, ammo.
function Rival.Build(need, bestPen, skip)
	for _, build in ipairs(Rival.BUILDS) do
		local pen, caliber, ammo = bestPen(build[1], build[2])
		if pen and pen >= need then
			if not skip or skip <= 0 then return { Class = build[1], Tier = build[2], Pen = pen, Caliber = caliber, Ammo = ammo } end
			skip = skip - 1
		end
	end
end

--- What to send. read: { Faces = { front, side, rear } (mm against shells, only the seen ones), Heat = the same against
--- HEAT, which is what a missile meets (optional), AntiInfantry = bool }. opts: { Level (1 and
--- up, raised each time the player beats the answer), BestPen, Vehicles = bool, Team = bool, Loads (optional: the round the foundry really loads, the simplest that gets through) }. Returns { Face, Armour, Need,
--- Team = bool, Vehicle = build or nil, Why = { lines } }, or nil while nothing has been seen.
function Rival.Plan(read, opts)
	local face, mm = Rival.Weakest(read.Faces)
	if not face then return nil end
	local level = math.max(1, opts.Level or 1)
	local plan = { Face = face, Armour = mm, Need = mm * Rival.MARGIN, Team = false, Level = level, Why = {} }
	local teamCan = opts.Team and (read.Heat and read.Heat[face] or mm) * Rival.MARGIN <= Rival.TEAM_PEN
	-- after a first defeat the answer no longer needs the weak side: it beats the front, when something can
	local front = read.Faces.front
	local vehicle
	vehicle = Carrier(read, opts)
	if vehicle then plan.Head = true end
	if opts.Vehicles and not vehicle then
		if level >= 2 and front then
			vehicle = Rival.Build(front * Rival.MARGIN, opts.BestPen, level - 2)
			if vehicle then plan.Head = true end
		end
		vehicle = vehicle or Rival.Build(plan.Need, opts.BestPen, level - 1) or Rival.Build(plan.Need, opts.BestPen)
	end
	if vehicle and opts.Loads and not vehicle.Missile then
		local pen, caliber, ammo = opts.Loads(vehicle.Class, vehicle.Tier, plan.Head and front or mm)
		if pen then vehicle.Pen, vehicle.Caliber, vehicle.Ammo = pen, caliber, ammo end
	end
	local why = plan.Why
	why[#why + 1] = string.format("Weakest seen: %s, %.0f mm", face, mm)
	if level == 1 and teamCan and not read.AntiInfantry and not (vehicle and vehicle.Missile) then
		plan.Team = true
		why[#why + 1] = "No machine gun or HE to stop men: a missile team will do"
	elseif vehicle then
		plan.Vehicle = vehicle
		plan.Team = level >= 3 and teamCan or false
		why[#why + 1] = string.format("%.0f mm %s gets through %.0f mm", vehicle.Caliber, vehicle.Ammo, vehicle.Pen)
		if plan.Head then why[#why + 1] = "It will beat your front armour head on" end
		if plan.Team then why[#why + 1] = "A missile team goes with it" end
	elseif teamCan then
		plan.Team = true
		why[#why + 1] = "No gun we can build beats it: missile team"
	else
		plan.None = true
		why[#why + 1] = "Nothing we have gets through yet"
	end
	return plan
end

return Rival
