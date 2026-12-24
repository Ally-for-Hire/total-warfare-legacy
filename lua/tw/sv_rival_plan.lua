-- The Rival, the deciding half (sv_rival.lua watches and sends): from what a side has seen of a player's vehicle, where it
-- is weakest and which of the side's own vehicles beats it there. Every millimetre is ACF's (the faces measured on the
-- vehicle, a vehicle's best round measured the first time it was fielded: sv_vehicles.lua V.Profile). Pure Lua.
TW = TW or {}
local Rival = TW.Rival or {}
TW.Rival = Rival

Rival.MARGIN = 1.15 -- penetration to spare (slope and range)
Rival.TEAM_PEN = 400 -- mm an anti-tank team's guided missile defeats (sv_infantry_missile.lua, TargetPen)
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

--- The Skip-th next (default the first) of Vehicles ({ Pen, Price, ... }, cheapest first) whose best round beats Need mm, or nil.
function Rival.Choose(need, vehicles, skip)
	for _, vehicle in ipairs(vehicles) do
		if vehicle.Pen >= need then
			if not skip or skip <= 0 then return vehicle end
			skip = skip - 1
		end
	end
end

--- What to send. read: { Faces = { front, side, rear } (mm against shells, only the seen ones), Heat = the same against
--- HEAT, which is what a missile meets (optional), AntiInfantry = bool }. opts: { Level (1 and up, raised each time the
--- player beats the answer), Vehicles (cheapest first), Team = bool }. Returns { Face, Armour, Level, Head (it goes for
--- the front), Team = bool, Vehicle or nil, None = true when nothing gets through }, or nil while nothing has been seen.
function Rival.Plan(read, opts)
	local face, mm = Rival.Weakest(read.Faces)
	if not face then return nil end
	local level, vehicles = math.max(1, opts.Level or 1), opts.Vehicles or {}
	local plan = { Face = face, Armour = mm, Team = false, Level = level }
	local need, front = mm * Rival.MARGIN, read.Faces.front
	local teamCan = opts.Team and (read.Heat and read.Heat[face] or mm) * Rival.MARGIN <= Rival.TEAM_PEN or false
	-- after a first defeat the answer no longer needs the weak side: it beats the front, when something can
	local vehicle = level >= 2 and front and Rival.Choose(front * Rival.MARGIN, vehicles, level - 2) or nil
	plan.Head = vehicle ~= nil
	vehicle = vehicle or Rival.Choose(need, vehicles, level - 1) or Rival.Choose(need, vehicles)
	if level == 1 and teamCan and not read.AntiInfantry then plan.Team = true -- no machine gun or HE to stop men
	elseif vehicle then plan.Vehicle, plan.Team = vehicle, level >= 3 and teamCan
	elseif teamCan then plan.Team = true
	else plan.None = true end
	return plan
end

return Rival
