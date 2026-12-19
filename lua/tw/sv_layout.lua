-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Components-first fit (dev/docs/VEHICLE_GEN.md, task G5): the parts a tank is built around (crew, gun breech and its
-- recoil path, powerpack, ammunition) are placed by layout rules, and the genome grows until every part sits inside the
-- armour with clearance and no two parts touch. So a design cannot draw a turret its breech does not fit in.
-- Pure Lua with no engine calls; needs sv_style.lua. Axes as in sv_style.lua: x across, y up, z forward.

TW = TW or {}
TW.Layout = TW.Layout or {}
local Layout = TW.Layout

local abs, huge, max, min = math.abs, math.huge, math.max, math.min

local CLEAR = 2             -- gap kept between a part and the armour
local STEP = 2              -- how far one growth step moves a gene
local MAX_STEPS = 80        -- growth steps before a design is given up as not fitting
local JUMPS = { 1, 4 }      -- step sizes tried for each gene
local SEAT_W, SEAT_H, SEAT_D = 22, 30, 22   -- a seated crewman
-- A seated model reaches further than its seat box: this far behind its origin, this far ahead, half as wide (Chassis.SEATED).
local BODY_BACK, BODY_FRONT, BODY_HALF = 27.5, 18.2, 11.6 -- the tallest model behind, the medium one ahead
local RING_CLEAR = 9 -- the traverse motor's radius under the ring's axis, which every seat stays off
local ENGINE_W, ENGINE_H, ENGINE_D = 64, 38, 62  -- rear powerpack: engine and transmission in one block
local NOSE_W, NOSE_D = 48, 80              -- a front powerpack is narrower and longer (the driver sits beside it)
local BREECH_W, BREECH_H = 16, 14
local BREECH_OF_GUN, RECOIL_OF_GUN = 0.16, 0.06 -- breech length and recoil travel as shares of the gun's length
-- the room behind the breech a round is rammed through (half a round) beyond the breech and recoil allowance, as a
-- share of the gun's length: a tank gun's long round needs it, a howitzer's breech and recoil allowance already covers it
local RAM_OF_GUN = { tank = 0.1 }
local RACK_H, RACK_D = 12, 20               -- bustle ammunition rack
local CAROUSEL_R, CAROUSEL_H = 22, 12       -- autoloader carousel on the hull floor under the turret
-- Interior volumes: a part may sit in the ring, the raised deck or the bustle box. Cheek blocks are solid armour.
local INTERIOR = { collar = true, deck = true, bustle = true }

local function Box(name, x0, x1, y0, y1, z0, z1, grow)
	return { name = name, min = { x = x0, y = y0, z = z0 }, max = { x = x1, y = y1, z = z1 }, grow = grow }
end
local function Mirror(name, w, y0, y1, z0, z1, grow) return Box(name, -w / 2, w / 2, y0, y1, z0, z1, grow) end

-- Growth hints: the genes that make room for a part, with the direction that does (z0 grows backward).
local TURRET_GROW = { { "tR", 1 }, { "tH", 1 }, { "tW", 1 } }
-- crew may grow the turret tall too; Style.Squat caps the height at half the width, so no towers
local CREW_GROW = { { "tW", 1 }, { "tH", 1 }, { "tF", 1 }, { "tR", 1 }, { "Hy", 1 } }
local FRONT_GROW = { { "Hy", 1 }, { "z1", 1 }, { "hW", 1 } }
local FLOOR = 3 -- the inner floor above the lowest belly plate
local REAR_GROW = { { "z0", -1 }, { "Hy", 1 }, { "hW", 1 } }

--- The parts of a design, placed by the layout rules for its shape. Each is a box with growth hints.
function Layout.Parts(genome, shape)
	local parts = {}
	local turretDims, belly = shape.T, shape.hull[1][2]
	for _, section in ipairs(shape.hull) do belly = math.min(belly, section[2]) end
	belly = belly + FLOOR -- parts stand on the inner floor, whatever shape the stern and nose plates take
	local hullY, lowW = shape.Hy, shape.lowW
	local gunY = shape.TurY + turretDims.h * 0.46
	local breechLen, recoil = shape.barrel * BREECH_OF_GUN, shape.barrel * RECOIL_OF_GUN
	-- the breech starts where the turret is still full width: a pointed front is armour around the gun slot
	-- (a two-section box turret has no such section: its front face, less the clearance)
	local tur = shape.tur
	local bz1 = min(#tur > 2 and tur[#tur - 1][1] or turretDims.zf, turretDims.zf - CLEAR - 1)
	local bz0 = bz1 - breechLen
	-- the breech's section follows the calibre (an autocannon's is small), up to a tank gun's
	local breechW = max(6, min(BREECH_W, shape.barrel * 0.085))
	local breechH = max(6, min(BREECH_H, shape.barrel * 0.075))
	parts[#parts + 1] = Mirror("breech", breechW, gunY - breechH / 2, gunY + breechH / 2, bz0, bz1, TURRET_GROW)
	parts[#parts + 1] = Mirror("recoil", breechW, gunY - breechH / 2, gunY + breechH / 2, bz0 - recoil, bz0, TURRET_GROW)
	-- the round goes in from behind: the breech needs half a round's clear line back (a gun cannot load without it)
	local ram = shape.barrel * (RAM_OF_GUN[genome.class] or 0)
	if ram > 0 then parts[#parts + 1] = Mirror("ram", breechW, gunY - breechH / 2, gunY + breechH / 2, bz0 - recoil - ram, bz0 - recoil, TURRET_GROW) end

	local auto = genome.autoload == true -- loaded by machine: no loader seat, a carousel for the rounds
	local side = max(breechW / 2 + CLEAR, RING_CLEAR + BODY_HALF - SEAT_W / 2) -- turret crew sit beside the breech and the ring's motor
	local seatY0 = hullY - 18
	local remote = genome.remote == true -- a weapon station: nobody rides in it, so no basket
	local basket = remote and 0 or turretDims.rw * 0.8 -- the turret basket's reach
	if not genome.unmanned and not remote then
		local crewZ = turretDims.zc
		parts[#parts + 1] = Box("gunner", side, side + SEAT_W, seatY0, seatY0 + SEAT_H, crewZ + 6 - SEAT_D / 2, crewZ + 6 + SEAT_D / 2, CREW_GROW)
		if auto then
			parts[#parts + 1] = Box("commander", -side - SEAT_W, -side, seatY0, seatY0 + SEAT_H, crewZ - SEAT_D / 2, crewZ + SEAT_D / 2, CREW_GROW)
		else
			parts[#parts + 1] = Box("commander", side, side + SEAT_W, seatY0, seatY0 + SEAT_H, crewZ - 20 - SEAT_D / 2, crewZ - 20 + SEAT_D / 2, CREW_GROW)
			parts[#parts + 1] = Box("loader", -side - SEAT_W, -side, seatY0, seatY0 + SEAT_H, crewZ - 6 - SEAT_D / 2, crewZ - 6 + SEAT_D / 2, CREW_GROW)
		end
		for _, part in ipairs(parts) do part.inTurret = part.grow == CREW_GROW end -- these crew turn with the turret
	end

	-- The hull front: the driver ahead of the basket (the unmanned school puts all three crew abreast there).
	-- the hull crew sit beyond every turret seat's circle: the turret turns them past at any bearing
	local sweep = 0
	for _, part in ipairs(parts) do
		if part.inTurret then
			local x = max(abs(part.min.x + part.max.x) / 2 + BODY_HALF, 0)
			local mid = (part.min.z + part.max.z) / 2 - turretDims.zc
			local z = max(abs(mid - BODY_BACK), abs(mid + BODY_FRONT))
			sweep = max(sweep, math.sqrt(x * x + z * z))
		end
	end
	local bay = turretDims.zc + max(basket, (auto and not remote) and CAROUSEL_R or 0) + CLEAR -- where a nose powerpack starts
	local ahead = max(sweep, RING_CLEAR + 2) + BODY_BACK - SEAT_D / 2
	local dz0 = turretDims.zc + max(basket, (auto and not remote) and CAROUSEL_R or 0, ahead) + CLEAR
	-- a narrow hull puts the seat behind the driver under the ring: it sits wholly ahead of the motor there
	if (remote or genome.unmanned) and lowW - CLEAR - SEAT_W / 2 - BODY_HALF < RING_CLEAR then dz0 = max(dz0, turretDims.zc + RING_CLEAR + BODY_BACK + BODY_FRONT + CLEAR) end
	local dy0 = belly + 4
	if genome.deckFront then
		-- engine in the nose: the driver at the left wall, the powerpack beside him
		local dx0 = -lowW + CLEAR
		parts[#parts + 1] = Box("driver", dx0, dx0 + SEAT_W, dy0, dy0 + SEAT_H, dz0, dz0 + SEAT_D, FRONT_GROW)
		local ex0 = dx0 + SEAT_W + CLEAR
		parts[#parts + 1] = Box("powerpack", ex0, ex0 + NOSE_W, belly + 3, belly + 3 + ENGINE_H, bay, bay + NOSE_D, FRONT_GROW)
	elseif genome.unmanned then
		for i, name in ipairs({ "gunner", "driver", "commander" }) do
			local cx = (i - 2) * (SEAT_W + CLEAR)
			parts[#parts + 1] = Box(name, cx - SEAT_W / 2, cx + SEAT_W / 2, dy0, dy0 + SEAT_H, dz0, dz0 + SEAT_D, FRONT_GROW)
		end
	else
		parts[#parts + 1] = Mirror("driver", SEAT_W, dy0, dy0 + SEAT_H, dz0, dz0 + SEAT_D, FRONT_GROW)
	end
	-- the station's gunner rides in the hull behind the driver; an unmanned turret over a front engine seats its gunner
	-- and commander there too, one at each wall (the nose has no room for three abreast, the carousel fills the middle)
	local behindDriver = remote and { "gunner" } or (genome.unmanned and genome.deckFront) and { "gunner", "commander" } or {}
	for i, name in ipairs(behindDriver) do
		local cx0 = i == 1 and -lowW + CLEAR or lowW - CLEAR - SEAT_W
		local back = dz0 - CLEAR - (BODY_BACK + BODY_FRONT - SEAT_D) -- room for the driver's back and this one's knees
		parts[#parts + 1] = Box(name, cx0, cx0 + SEAT_W, dy0, dy0 + SEAT_H, back - SEAT_D, back, FRONT_GROW)
	end
	if genome.troops then -- the troop compartment at the rear, two rows facing out, the ramp in the rear plate
		local rows = math.ceil(genome.troops / 2)
		local tz0 = shape.z0 + 8
		parts[#parts + 1] = Mirror("troops", 2 * SEAT_W + CLEAR, dy0, dy0 + SEAT_H, tz0, tz0 + rows * (SEAT_D + CLEAR), REAR_GROW)
	end
	if not genome.deckFront then
		-- set in from the rear plate and lifted off the floor, clear of the plate's slope
		local ez0, ey0 = shape.z0 + 10, belly + 5
		parts[#parts + 1] = Mirror("powerpack", ENGINE_W, ey0, ey0 + ENGINE_H, ez0, ez0 + ENGINE_D, REAR_GROW)
	end

	-- Ammunition: a carousel under the turret for an autoloader, else a rack in the turret bustle.
	if remote then
		-- the station carries its own rounds
	elseif auto then
		parts[#parts + 1] = Mirror("carousel", CAROUSEL_R * 2, belly + 2, belly + 2 + CAROUSEL_H, turretDims.zc - CAROUSEL_R, turretDims.zc + CAROUSEL_R,
			{ { "hW", 1 }, { "Hy", 1 } })
	else
		local rz0, ry0 = turretDims.zr + CLEAR, shape.tur[1][4] + CLEAR + 1 -- on the bustle floor, which may be raised
		parts[#parts + 1] = Mirror("ammo", max(8, turretDims.rearW * 2 - 12), ry0, ry0 + RACK_H, rz0, rz0 + RACK_D, TURRET_GROW)
	end
	return parts
end

-- Whether a point is inside the armour: in the hull or turret loft, or in one of the interior volumes.
local function Inside(shape, x, y, z)
	local style = TW.Style
	local hullSec = style.SectionAt(shape.hull, z)
	if hullSec then
		local hullHalf = style.HullHalf(hullSec, y, shape.lowW, shape.guard)
		if hullHalf and abs(x) <= hullHalf then return true end
	end
	local turSec = style.SectionAt(shape.tur, z)
	if turSec then
		local turHalf = style.TurretHalf(turSec, y)
		if turHalf and abs(x) <= turHalf then return true end
	end
	for _, vol in ipairs(shape.vols) do
		if INTERIOR[vol.name] and z >= vol.z0 and z <= vol.z1 and y >= vol.y0 and y <= vol.y1 and abs(x) >= vol.xIn and abs(x) <= vol.xOut then
			return true
		end
	end
	return false
end

-- How far a point is from the armour: 0 inside, else the distance (summed over the axes) to the part's own loft (hull
-- or turret; nil: whichever is nearer). A smooth measure, so one growth step that brings a part closer counts even before
-- it fits. A hull part is measured to the hull only: a low bustle over the deck is near it but is not where it belongs, and
-- raising the hull lifts the bustle away.
local LOFTS = { "hull", "tur" }
local function Excess(shape, x, y, z, within)
	if Inside(shape, x, y, z) then return 0 end
	local style = TW.Style
	local best = huge
	for _, which in ipairs(within and { within } or LOFTS) do
		local secs = shape[which]
		local zClamped = min(max(z, secs[1][1]), secs[#secs][1])
		local sec = style.SectionAt(secs, zClamped)
		if sec then
			local lo, hi = which == "hull" and sec[2] or sec[4], which == "hull" and sec[3] or sec[5]
			local yClamped = min(max(y, lo), hi)
			local half = which == "hull" and (style.HullHalf(sec, yClamped, shape.lowW, shape.guard) or shape.lowW) or style.TurretHalf(sec, yClamped) or 0
			best = min(best, abs(z - zClamped) + abs(y - yClamped) + max(0, abs(x) - half))
		end
	end
	return best
end

-- The sample points of a part: a 3x3x3 grid over its box grown by the clearance.
local function Samples(part, fn)
	for _, fx in ipairs({ 0, 0.5, 1 }) do
		for _, fy in ipairs({ 0, 0.5, 1 }) do
			for _, fz in ipairs({ 0, 0.5, 1 }) do
				fn(part.min.x - CLEAR + (part.max.x - part.min.x + 2 * CLEAR) * fx,
					part.min.y - CLEAR + (part.max.y - part.min.y + 2 * CLEAR) * fy,
					part.min.z - CLEAR + (part.max.z - part.min.z + 2 * CLEAR) * fz)
			end
		end
	end
end

--- How many of a part's sample points are outside the armour (0 when the part fits with clearance).
function Layout.Outside(shape, part)
	local outsideCount = 0
	Samples(part, function(x, y, z) if not Inside(shape, x, y, z) then outsideCount = outsideCount + 1 end end)
	return outsideCount
end

--- How deep two parts overlap: the least overlap over the axes, 0 when they do not (touching faces do not).
function Layout.Clash(a, b)
	local depth = huge
	for _, axis in ipairs({ "x", "y", "z" }) do
		local overlap = min(a.max[axis], b.max[axis]) - max(a.min[axis], b.min[axis])
		if overlap <= 1e-9 then return 0 end
		depth = min(depth, overlap)
	end
	return depth
end

-- The design's misfit: how far the parts' sample points are outside the armour, plus how deep parts overlap. Also the
-- growth hints of every part that does not fit yet (the next step tries each), and the part that contributes most.
local function Misfit(genome, tier)
	local shape = TW.Style.Shape(genome, tier)
	local parts = Layout.Parts(genome, shape)
	local share = {}
	local bad = 0
	for i, part in ipairs(parts) do
		local excess = 0
		local within = part.grow == TURRET_GROW and "tur" or part.grow ~= CREW_GROW and "hull" or nil
		Samples(part, function(x, y, z) excess = excess + Excess(shape, x, y, z, within) end)
		share[i] = (share[i] or 0) + excess
		for j = i + 1, #parts do
			local clash = Layout.Clash(part, parts[j]) * 27 -- a clash counts like every sample point that far outside
			if clash > 0 then
				-- the part that moves with a hull end gives way: the rear powerpack backward, else the driver forward
				local owner = (part.grow == REAR_GROW or part.grow == FRONT_GROW) and i or j
				share[owner] = (share[owner] or 0) + clash
			end
		end
	end
	local worst, worstE, hints, seen = nil, 0, {}, {}
	for i, part in ipairs(parts) do
		bad = bad + share[i]
		if share[i] > worstE then worst, worstE = part, share[i] end
		if share[i] > 0 then
			for _, hint in ipairs(part.grow) do
				local id = hint[1] .. hint[2]
				if not seen[id] then seen[id], hints[#hints + 1] = true, hint end
			end
		end
	end
	return bad, worst, shape, parts, hints
end

-- How far behind the turret centre the parts above the hull roof reach (with clearance): the length a tier 0 box turret
-- needs to cover them.
local function TurretReach(shape, parts)
	local reach = 0
	for _, part in ipairs(parts) do
		if part.max.y > shape.Hy then reach = max(reach, shape.T.zc - part.min.z + CLEAR + 1) end
	end
	return reach
end

-- The misfit over every tier: the design tier first, its turret reach sets tier 0's box turret (tRmin), then the other
-- tiers (tier 1's plainer shape, tier 0's boxes, tier 3's longer upgrade gun), summed with all their hints.
local function MisfitAll(genome, tier)
	local bad, worst, shape, parts, hints = Misfit(genome, tier)
	local withReach = {}
	for key, value in pairs(genome) do withReach[key] = value end
	withReach.tRmin = TurretReach(shape, parts)
	local seen = {}
	for _, hint in ipairs(hints) do seen[hint[1] .. hint[2]] = true end
	local worstBad = bad
	for other = 0, 3 do
		if other ~= tier then
			local otherBad, otherWorst, _, _, otherHints = Misfit(withReach, other)
			if otherBad > 0 then
				bad = bad + otherBad
				for _, hint in ipairs(otherHints) do
					local id = hint[1] .. hint[2]
					if not seen[id] then seen[id], hints[#hints + 1] = true, hint end
				end
				if otherBad > worstBad then worst, worstBad = otherWorst, otherBad end
			end
		end
	end
	return bad, worst, shape, parts, hints, withReach.tRmin
end

-- A dome keeps its plan when one of its lengths moves: round, or an egg's front to rear.
local function KeepPlan(trial, key)
	if trial.tt ~= "dome" then return end
	local front = trial.eggTurret and TW.Style.EGG_FRONT or 1
	if key == "tR" then trial.tF = trial.tR * front end
	if key == "tF" then trial.tR = trial.tF / front end
end

-- Grow cur until the measure is 0 or no gene helps: each step grows the one gene, among the hints, that most reduces it.
-- Records in moved the genes grown and which way.
local function Grow(cur, tier, measure, moved)
	local bad, worst, shape, parts, hints = measure(cur, tier)
	for _ = 1, MAX_STEPS do
		if bad == 0 then break end
		local best, bestBad, bestHint
		for _, hint in ipairs(hints) do
			-- one step, or a long one: a gene can have to move past a worse spot (raising the hull first uncovers what a
			-- low bustle covered) before it helps
			for _, steps in ipairs(JUMPS) do
				local key, dir = hint[1], hint[2]
				local trial = {}
				for k, v in pairs(cur) do trial[k] = v end
				trial[key] = (trial[key] or TW.Style.BODY[key] or 0) + dir * STEP * steps
				KeepPlan(trial, key)
				TW.Style.Squat(trial, true)
				local trialBad = measure(trial, tier)
				if not bestBad or trialBad < bestBad then best, bestBad, bestHint = trial, trialBad, hint end
			end
		end
		if bestBad >= bad then break end -- no gene makes room: give up rather than grow without end
		cur = best
		moved[bestHint[1]] = bestHint[2]
		bad, worst, shape, parts, hints = measure(cur, tier)
	end
	return cur, bad, worst, shape, parts
end

--- Fit a design around its parts (tier: the design tier, 2 by default). It is fitted at that tier first, then grown
--- further if any other tier does not hold the parts; tier 0's box turret is sized to cover them (tRmin). Returns the
--- grown genome (a copy), its shape and placed parts at the design tier, and on failure a reason. A settle pass walks
--- grown genes back while every tier still fits, so the armour is snug.
function Layout.Fit(genome, tier)
	tier = tier or 2
	local cur = {}
	for key, value in pairs(genome) do cur[key] = value end
	local moved = {}
	local bad, worst, shape, parts
	cur, bad, worst, shape, parts = Grow(cur, tier, Misfit, moved)
	if bad == 0 then cur, bad, worst, shape, parts = Grow(cur, tier, MisfitAll, moved) end
	if bad > 0 then return cur, shape, parts, "did not fit: " .. (worst and worst.name or "?") end
	local movedKeys = {} -- in a fixed order: pairs() order differs between runs, and the settle depends on it
	for key in pairs(moved) do movedKeys[#movedKeys + 1] = key end
	table.sort(movedKeys)
	for _, key in ipairs(movedKeys) do
		local dir = moved[key]
		while true do
			local trial = {}
			for k, v in pairs(cur) do trial[k] = v end
			trial[key] = trial[key] - dir * STEP
			KeepPlan(trial, key)
			TW.Style.Squat(trial, true)
			if trial[key] * dir >= cur[key] * dir then break end -- the turret's proportions hold this gene where it is
			local trialBad, _, trialShape, trialParts = MisfitAll(trial, tier)
			if trialBad > 0 or (genome[key] or TW.Style.BODY[key]) * dir > trial[key] * dir then break end
			cur, shape, parts = trial, trialShape, trialParts
		end
	end
	local _, _, _, _, _, reach = MisfitAll(cur, tier)
	cur.tRmin = reach
	return cur, shape, parts
end
