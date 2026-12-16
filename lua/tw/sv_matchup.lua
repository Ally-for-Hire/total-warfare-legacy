-- Matchup: can my guns get through that vehicle, and its guns through mine? ACF's own numbers: each carried round's
-- MaxPen (what ACF's E2 library reports) against the armour a ray really meets on the other hull (ACF.GetConvexHits).
-- Verdicts: press (I kill it, it cannot kill me), fight (both can), flank (only its sides or rear), avoid (it kills me,
-- I cannot kill it), shrug (neither can). Unknown numbers mean "fight": the behaviour before this file.
if not SERVER then return end

TW.Matchup = TW.Matchup or {}
local M = TW.Matchup

M.MARGIN = 1.1 -- penetration to spare for range and slope
M.PEN_KEEP = 10 -- s a vehicle's best penetration is kept (crates run dry, rounds change)
M.CALL_KEEP = 45 -- s a call for help against one vehicle stands
-- Target-choice weights by verdict, and for a vehicle the side has been asked to deal with.
M.WEIGHT = { press = 1.3, fight = 1, flank = 0.8, avoid = 0.35, shrug = 0.25 }
M.CALLED = 2

function M.Judge(myPen, theirFacing, theirWeakest, theirPen, myFront)
	if not (myPen and theirFacing) then return "fight" end
	local risk = theirPen and myFront and theirPen >= myFront * M.MARGIN or false
	if myPen >= theirFacing * M.MARGIN then return risk and "fight" or "press" end
	if theirWeakest and myPen >= theirWeakest * M.MARGIN then return "flank" end
	return risk and "avoid" or "shrug"
end

--- Which face of a hull at Pos pointing Fwd a shot from From meets: "front", "side" or "rear". Flat. Pure.
function M.Face(pos, fwd, from)
	local dx, dy = from.x - pos.x, from.y - pos.y
	local len = math.sqrt(dx * dx + dy * dy) * math.sqrt(fwd.x * fwd.x + fwd.y * fwd.y)
	if len < 1e-6 then return "front" end
	local cos = (dx * fwd.x + dy * fwd.y) / len
	return cos > 0.5 and "front" or cos < -0.5 and "rear" or "side"
end

-- ACF driver ----------------------------------------------------------------------------------------------------------

local function RoundPen(bulletData)
	local classes = ACF and ACF.Classes
	if not (type(bulletData) == "table" and bulletData.AmmoType and classes and classes.GetSubtypeByName) then return nil end
	local ok, pen = pcall(function()
		local kind = classes.GetSubtypeByName("ACF.Ammunition.BaseAmmo", bulletData.AmmoType)
		local display = kind and kind:GetDisplayData(bulletData)
		return display and display.MaxPen
	end)
	return ok and tonumber(pen) or nil
end
M.RoundPen = RoundPen

--- The best penetration (mm) among the rounds a vehicle carries for its guns, or nil where ACF tells none.
function M.Pen(unit, now)
	if now < (unit.PenAt or 0) then return unit.PenMm end
	unit.PenAt = now + M.PEN_KEEP
	local best
	local function Take(bulletData)
		local pen = RoundPen(bulletData)
		if pen and (not best or pen > best) then best = pen end
	end
	for _, gun in ipairs({ unit.Gun1 or false, unit.Gun2 or false, unit.Gun3 or false }) do
		if gun and IsValid(gun) then
			Take(gun.BulletData)
			TW.ACFEach(gun, "Crates", function(crate) if (tonumber(crate.Amount) or 0) > 0 then Take(crate.BulletData) end end)
		end
	end
	unit.PenMm = best
	return best
end

-- Parts a shot is after, not armour in front of them.
local INSIDE = { acf_crew = true, acf_ammo = true, acf_engine = true, acf_gearbox = true, acf_fueltank = true }
local LAYERS, DEPTH = 3, 80 -- up to LAYERS plates within DEPTH u of the first one hit (spaced armour)

--- Armour (mm, against a kinetic round) along one ray into the parts Owns(ent) accepts, or nil when the ray meets none.
function M.RayArmour(owns, start, dir, reach)
	local passed = {}
	local function Mine(ent) return owns(ent) and not passed[ent] and not INSIDE[ent:GetClass()] end
	local total, first
	for _ = 1, LAYERS do
		local tr = util.TraceLine({ start = start, endpos = start + dir * reach, filter = Mine, ignoreworld = true })
		local ent = tr.Hit and tr.Entity
		if not (ent and IsValid(ent)) then break end
		first = first or tr.HitPos
		if tr.HitPos:Distance(first) > DEPTH then break end
		passed[ent] = true
		if ACF.Check(ent) then
			for _, hit in ipairs(ACF.GetConvexHits(ent, tr.HitPos, dir)) do
				total = (total or 0) + hit.GeoThick * (hit.ArmorType.KineticMul or 1)
			end
		end
	end
	return total
end

-- What a shot is for. Everything it has to cross to get there, engines and fuel included, is protection.
local VITAL = { acf_crew = true, acf_ammo = true }
local PARTS = 40 -- a ray stops here however the hull is stacked

--- One ray read the way a shell walks it: mm in front of the first crew or ammo (against a kinetic round, then against
--- HEAT) and whether it reaches any. A ray that reaches none sums its near half only. nil when it meets nothing.
function M.Through(owns, start, dir, reach)
	local passed, plates, vital, met = {}, {}, nil, false
	local function Mine(ent) return owns(ent) and not passed[ent] end
	for _ = 1, PARTS do
		local tr = util.TraceLine({ start = start, endpos = start + dir * reach, filter = Mine, ignoreworld = true })
		local ent = tr.Hit and tr.Entity
		if not (ent and IsValid(ent)) then break end
		passed[ent], met = true, true
		if VITAL[ent:GetClass()] then vital = (tr.HitPos - start):Dot(dir) break end
		if ACF.Check(ent) then
			for _, hit in ipairs(ACF.GetConvexHits(ent, tr.HitPos, dir)) do
				plates[#plates + 1] = { (hit.EntryPos - start):Dot(dir), hit.GeoThick * (hit.ArmorType.KineticMul or 1),
					hit.GeoThick * (hit.ArmorType.ChemicalMul or hit.ArmorType.KineticMul or 1) }
			end
		end
	end
	if not met then return nil end
	local upTo, kinetic, chemical = vital or reach / 2, 0, 0
	for _, plate in ipairs(plates) do
		if plate[1] < upTo then kinetic, chemical = kinetic + plate[2], chemical + plate[3] end
	end
	return kinetic, chemical, vital ~= nil
end

local FACE_DIR = { front = 0, side = 90, rear = 180 }

--- The armour (mm) on one face of a vehicle: the median of three rays across it, measured once per vehicle and face.
function M.Armour(unit, face)
	local cache = unit.ArmourMm
	if not cache then cache = {} unit.ArmourMm = cache end
	if cache[face] ~= nil then return cache[face] or nil end
	cache[face] = false
	local plate = unit.Baseplate
	if not (ACF and ACF.Check and ACF.GetConvexHits and IsValid(plate)) then return nil end
	local fwd = plate:GetForward()
	local ang = math.rad(math.deg(math.atan2(fwd.y, fwd.x)) + FACE_DIR[face])
	local out = Vector(math.cos(ang), math.sin(ang), 0)
	local across = Vector(-out.y, out.x, 0)
	local reach = (unit.Footprint or 150) * 2
	local pos = plate:GetPos()
	local muzzle = unit:Muzzle()
	local z = pos.z + math.max(20, (muzzle.z - pos.z) * 0.6)
	local found = {}
	local function Owns(ent) return ent.TW_Unit == unit end
	for _, share in ipairs({ -0.15, 0, 0.15 }) do
		local start = Vector(pos.x, pos.y, z) + out * reach + across * ((unit.Footprint or 150) * share)
		local ok, mm = pcall(M.RayArmour, Owns, start, -out, reach * 2)
		if ok and mm then found[#found + 1] = mm end
	end
	table.sort(found)
	cache[face] = found[math.ceil(#found / 2)] or false
	return cache[face] or nil
end

--- How Unit stands against Foe from where both are now.
function M.Verdict(unit, foe, now)
	local plate = foe.Baseplate
	if not (IsValid(plate) and foe.Pos and unit.Pos) then return "fight" end
	local facing = M.Armour(foe, M.Face(foe.Pos, plate:GetForward(), unit.Pos))
	local side, rear = M.Armour(foe, "side"), M.Armour(foe, "rear")
	local weakest = side and rear and math.min(side, rear) or side or rear
	local verdict = M.Judge(M.Pen(unit, now), facing, weakest, M.Pen(foe, now), M.Armour(unit, "front"))
	-- A player's face nobody has seen yet is worth going to look at before giving up on the vehicle.
	if foe.Player and not weakest and (verdict == "avoid" or verdict == "shrug") then return "flank" end
	return verdict
end

--- A player's war vehicle as a foe, from what the watching side has seen of it (sv_rival.lua): the faces its eyes have
--- been on, its best round, and where it was last seen. nil until one face has been.
function M.PlayerFoe(ply, now)
	local state = TW.Rival and TW.Rival.Watch and TW.Rival.Watch[ply]
	if not (state and state.SeenPos and not state.Gone and next(state.Faces) and IsValid(state.Root)) then return nil end
	local faces = state.Faces
	return { Id = "p" .. ply:UserID(), Player = ply, Baseplate = state.Root, Pos = state.SeenPos, SeenAt = state.SeenAt,
		ArmourMm = { front = faces.front or false, side = faces.side or false, rear = faces.rear or false },
		PenMm = state.Kit and state.Kit.Pen, PenAt = math.huge }
end

-- Calls for help ------------------------------------------------------------------------------------------------------

M.Calls = M.Calls or setmetatable({}, { __mode = "k" }) -- base -> { [foe id] = until }

--- A vehicle that cannot deal with Foe asks its side to: those who can then prefer it.
function M.Call(base, foe, now)
	local calls = M.Calls[base]
	if not calls then calls = {} M.Calls[base] = calls end
	calls[foe.Id] = now + M.CALL_KEEP
end

--- The target-choice weight of an enemy vehicle for this one.
function M.Weight(unit, foe, now)
	local verdict = M.Verdict(unit, foe, now)
	local weight = M.WEIGHT[verdict] or 1
	local calls = M.Calls[unit.Base]
	if calls and now < (calls[foe.Id] or 0) and (verdict == "press" or verdict == "fight") then weight = weight * M.CALLED end
	return weight
end
