-- The threat brief: a player's own vehicle, measured the way TW measures its own (sv_matchup.lua), so the sides can
-- flank it, call for help against it and buy what gets through it. Nothing here is written onto the player's entities.
if not SERVER then return end

TW.Brief = TW.Brief or {}
local B = TW.Brief
B.KEEP = 60 -- s a measurement stands (plates get shot off, crates run dry)
B.LEVEL_MAX = 4
B.KILLS_PER_LEVEL = 2
local MARGIN = 1.1
local MAX_PARTS = 600

--- How hard a side leans on its answers: 0 for a stranger, up to LEVEL_MAX as the player kills its things. Pure.
function B.Level(kills)
	return math.min(B.LEVEL_MAX, math.floor(((kills or 0) + B.KILLS_PER_LEVEL - 1) / B.KILLS_PER_LEVEL))
end

--- What a candidate vehicle's score is multiplied by against a briefed hull: Pen (mm, nil unknown) of its best round and
--- its missile Racks, against the brief { front_mm, side_mm }. Pure.
function B.Score(pen, racks, brief, level)
	if not (brief and brief.front_mm) then return 1 end
	level = level or 0
	if not pen then return (racks or 0) > 0 and 1.5 + 0.25 * level or 1 end
	if pen >= brief.front_mm * MARGIN then return 2 + level end
	if brief.side_mm and pen >= brief.side_mm * MARGIN then return 1 end
	return 1 / (2 + level)
end

-- Driver --------------------------------------------------------------------------------------------------------------

B.Known = B.Known or setmetatable({}, { __mode = "k" }) -- contraption -> foe table (a pseudo unit sv_matchup can read)

local function Contraption(ent)
	local con = IsValid(ent) and ent.CFW_GetContraption and ent:CFW_GetContraption()
	return con and con.ents and con or nil
end

-- The up to three biggest weapons, guns before racks.
local function Weapons(con)
	local out = {}
	for _, class in ipairs({ "acf_gun", "acf_rack" }) do
		local found = {}
		for gun in pairs(con.entsbyclass and con.entsbyclass[class] or {}) do
			if IsValid(gun) then found[#found + 1] = gun end
		end
		table.sort(found, function(a, b) return (tonumber(a.Caliber) or 0) > (tonumber(b.Caliber) or 0) end)
		for _, gun in ipairs(found) do
			if #out < 3 then out[#out + 1] = gun end
		end
	end
	return out
end

local function Muzzle(self)
	local gun = self.Gun1
	if gun and IsValid(gun) then return gun:GetPos() end
	return self.Baseplate:GetPos() + Vector(0, 0, 60)
end

local function Measure(foe, con, now)
	foe.At = now + B.KEEP
	foe.ArmourMm, foe.PenAt = nil, nil
	local plate = foe.Seat
	for base in pairs(con.entsbyclass and con.entsbyclass.acf_baseplate or {}) do
		if IsValid(base) then plate = base break end
	end
	foe.Baseplate = plate
	local guns = Weapons(con)
	foe.Gun1, foe.Gun2, foe.Gun3 = guns[1], guns[2], guns[3]
	local mass, reach, n, at = 0, 60, 0, plate:GetPos()
	for ent in pairs(con.ents) do
		n = n + 1
		if n > MAX_PARTS then break end
		if IsValid(ent) then
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then mass = mass + phys:GetMass() end
			local offset = ent:GetPos() - at
			reach = math.max(reach, math.min(600, math.sqrt(offset.x * offset.x + offset.y * offset.y)))
		end
	end
	foe.Footprint, foe.Mass = reach, mass
	local m = TW.Matchup
	foe.Pos = at
	foe.front_mm, foe.side_mm = m.Armour(foe, "front"), m.Armour(foe, "side")
	foe.pen_mm = m.Pen(foe, now)
	foe.gun_mm = foe.Gun1 and tonumber(foe.Gun1.Caliber) or nil
	foe.mass_t = mass / 1000
end

--- The foe table for the vehicle `ent` belongs to (a player's seat or part), measured at most every KEEP s, or nil.
function B.Of(ent, ply, now)
	local con = Contraption(ent)
	if not (con and TW.Matchup and TW.ACFEach) then return nil end
	local foe = B.Known[con]
	if not foe then
		foe = { Id = "p" .. (IsValid(ply) and ply:UserID() or ent:EntIndex()), Seat = ent, Muzzle = Muzzle, speed = 0 }
		foe.Owns = function(part) return Contraption(part) == con end
		B.Known[con] = foe
	end
	if not IsValid(foe.Seat) then foe.Seat = ent end
	if now >= (foe.At or 0) or not IsValid(foe.Baseplate) then Measure(foe, con, now) end
	foe.Ply = IsValid(ply) and ply or foe.Ply
	foe.Pos = foe.Baseplate:GetPos()
	foe.speed = math.max(foe.speed, foe.Baseplate:GetVelocity():Length() * 0.06858) -- km/h
	return foe
end

--- The foe table of a target a TW vehicle holds (sv_unit_sense.lua candidates), or nil when it is no player vehicle.
function B.Target(target, now)
	local ply = target.Ply
	if IsValid(ply) and ply:InVehicle() then return B.Of(ply:GetVehicle(), ply, now) end
	if target.Con and IsValid(target.Ent) then return B.Of(target.Ent, ply, now) end
end

--- The multiplier for buying `entry` at `base`: the worst threat among player vehicles hostile to it.
function B.Fit(base, entry, now)
	if not (TW.PlayerHostileTo and TW.Matchup) then return 1 end
	local brief, kills = nil, 0
	for _, ply in ipairs(player.GetHumans()) do
		if ply:InVehicle() and TW.PlayerHostileTo(ply, base) then
			local foe = B.Of(ply:GetVehicle(), ply, now)
			if foe and foe.front_mm and (not brief or foe.front_mm > brief.front_mm) then brief, kills = foe, ply.TW_Kills or 0 end
		end
	end
	local profile = entry.Profile
	return B.Score(profile and profile.Pen, profile and profile.Racks, brief, B.Level(kills))
end

--- What each side knows of a player's vehicle, for the test bench: { front_mm, side_mm, mass_t, gun_mm, pen_mm, speed }.
function B.Report(ply, now)
	if not (IsValid(ply) and ply:InVehicle()) then return nil end
	return B.Of(ply:GetVehicle(), ply, now)
end
