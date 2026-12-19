-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Tank designer, part choice (dev/docs/VEHICLE_GEN_2.md 5.2): the decision chain from a brief to the parts a tank is built
-- from. Requirement, gun, loading, ammunition, crew, power target, engine, gearbox scale, fuel and the budget cuts, as data
-- rows (schools and levels) read by one function each. Pure Lua with no engine calls, so dev/tests/run_tests.lua covers it.
-- The decisions and constants are those of dev/tools/vehicle_model/designer.js (Designer.prototype.design); the fixture
-- dev/tests/designer_fixture.lua (written by dev/tools/designer_fixture.js, which runs that script) holds its output and
-- dev/tests/designer_test.lua compares against it. Geometry (turret ring, hull packing, armour arrays, mass roll-up) is not
-- part of this module.
--
-- A brief may state requirements (need, effect, dismounts, power, mount, drive, width, tonnes; Designer.FromMission takes
-- them from a TW.Mission row). Each one replaces what the school would have chosen, and the school fills the rest.
--
-- Units: inches and kilograms, millimetres for calibre and armour requirement, hp per tonne for the power target.

TW = TW or {}
local Designer = TW.Designer or {}
TW.Designer = Designer

local floor, ceil, max, min, sqrt, log, cos = math.floor, math.ceil, math.max, math.min, math.sqrt, math.log, math.cos

-- Requirement and gun ---------------------------------------------------------------------------------------------------
local PEN_PER_CAL = 4.6 -- rough kinetic penetration in mm of RHA per mm of calibre
local CAL_STEP = 5 -- calibres come in multiples of this many mm
local GUN_MARGIN = 1.15 -- the gun is sized to beat a same-level front with this much to spare
local HEAT_OVER_KINETIC = 1.2 -- the shaped-charge requirement is this times the kinetic one
local POWER_BY_LEVEL = { [0] = 0.85, [1] = 1, [2] = 1.1 } -- factor on a school's hp/t target for each level
local ROOM_BUDGET = 0.25 -- budget grows by this fraction at room 1
local POWER_JITTER, CAL_JITTER, AMMO_JITTER = 0.08, 0.8, 0.12 -- spread of the power target, calibre steps and ammunition count
local JITTER_LIMIT = 2.2 -- normal draws are clamped to this many standard deviations
local CAL_STEP_LIMIT = 2 -- calibre moves at most this many steps from its centre
local BIG_CAL = 125 -- above this calibre fewer rounds fit
local BIG_CAL_AMMO = 0.85 -- ammunition share kept above BIG_CAL
local READY_MAX = 22 -- most rounds in a split layout's ready crate
local ROUND_LEN_PER_CAL, ROUND_LEN_MIN, ROUND_LEN_MAX = 0.0083, 0.55, 1.25 -- round length in metres per mm of calibre, and its limits
local ROUND_KG_REF_CAL, ROUND_KG_AT_REF = 120, 20 -- a round of this calibre weighs this many kg; mass grows with the cube
local LOADER_COST_PER_MM = 0.16 -- autoloader points per mm of calibre
local LOADER_BOX = 0.35 * 0.35 * 250 -- autoloader mass is round length times this (kg per metre of round)
local CREW_AUTO, CREW_LOADER = 3, 4 -- crew with an autoloader, with a human loader
local DRIVER_LOW, DRIVER_UPRIGHT = 0.88, 1.02 -- driver sitting height in metres, reclined and upright
local PLAN_SPLIT = "split" -- ammunition layout with a ready crate; the ready count is capped

-- Engine choice ---------------------------------------------------------------------------------------------------------
local METRES_PER_INCH = 0.0254
local FIRST_PASS_TONNES = 40 -- the vehicle mass the first powerpack pass sizes for, before any mass is known
local PASSES = 5 -- powerpack passes: engine, then mass, then engine again
local POWER_MARGIN = 0.97 -- an engine may fall this short of the needed power
local MAX_MULTI = 3 -- engines side by side for schools that allow it
local DECK_ALLOW, DECK_ALLOW_UNMANNED = 0.17, 0.12 -- metres an engine may stand above the driver's sitting height (unmanned adds)
local HULL_WIDTH, SIDE_WALL, WIDTH_SLACK = 3.9, 0.55, 0.2 -- hull width, wall thickness each side and clearance, metres
local SCORE_COST_DIV = 30 -- engine cost points divided by this in the score
local SCORE_VOL_LOW, SCORE_VOL = 3, 1.5 -- weight of engine volume, for low schools and others
local SCORE_HEIGHT_CLEAR, SCORE_HEIGHT_W = 0.04, 3 -- an engine over driver height plus this is penalised by this weight per metre
local SCORE_MASS_DIV = 1500 -- engine mass in kg divided by this
local SCORE_MULTI = 0.15 -- extra score for more than one engine
local SCORE_EXCESS_W = 0.8 -- weight of power beyond what is needed, as a fraction of it
local PICK_OPTIONS, PICK_WEIGHT = 4, 0.4 -- the best this many options are drawn from, each later one this much less likely
local PICK_VARY_MIN = 0.2 -- variation is not allowed to flatten the pick weights below this
local ENGINE_FALLBACK_SCORE = 9
local TURBINE_TYPE = "Turbine"

-- Fuel ------------------------------------------------------------------------------------------------------------------
local FUEL_THROTTLE = 0.4 -- throttle the fuel load is sized for
local FUEL_HOURS = 15 / 60 -- minutes of running the fuel load covers, as hours
local FUEL_STEP = 10 -- litres are rounded to this
local FUEL_DEFAULT = "Diesel" -- fuel whose density is used when an engine names none

-- Budget cuts -----------------------------------------------------------------------------------------------------------
local CUT_SIDE_ROOF = 0.8 -- side and roof requirement kept after a cut
local CUT_FRONT = 0.92 -- front requirement kept after a cut
local CUT_MOBILITY = 0.92 -- power target kept after a cut
local CUT_MOBILITY_FLOOR = 0.82 -- power is not cut once it is below this fraction of the uncut target
local CUTS_PER_KIND = 2 -- each kind in a school's cut order is used this many steps in a row
Designer.CUTS_MAX = 8

Designer.FIRST_PASS_TONNES = FIRST_PASS_TONNES
Designer.PASSES = PASSES

-- Schools: the six design philosophies of designer.js (PHIL), only what the chain reads. gunMargin is the share of the
-- level's front the gun must beat (the prototype's fast school accepts less), turbinePenalty is the engine score added for
-- a turbine.
Designer.SCHOOLS = {
	protected = { name = "Protected crew", loading = "loader", ammo = "bustle", engine = "rear", orient = "long", turret = "manned",
		hpt = 22, front = 1.1, side = 1.0, low = false, budget = 1.15, ammoN = 40, obj = { mass = 0.4, cost = 0.4, thick = 0.2 },
		cut = { "roof", "side", "mobility", "front" }, fuel = { "GenericDiesel", "Turbine" }, multi = false,
		gunMargin = 1.05, turbinePenalty = 0.1,
		why = "Crew survival first: four crew, ammunition walled off in the bustle, heavy frontal arc, accepts mass." },
	compact = { name = "Low and compact", loading = "auto", ammo = "split", engine = "rear", orient = "trans", turret = "manned",
		hpt = 20, front = 1.0, side = 0.8, low = true, budget = 0.85, ammoN = 40, obj = { mass = 0.3, cost = 0.4, thick = 0.3 },
		cut = { "mobility", "side", "roof", "front" }, fuel = { "GenericDiesel" }, multi = false,
		gunMargin = 1.05, turbinePenalty = 0.1,
		why = "Smallest target and lowest mass for the gun: three crew, autoloader, transverse engine, everything kept low." },
	frontengine = { name = "Engine as armour", loading = "loader", ammo = "rear", engine = "front", orient = "long", turret = "manned",
		hpt = 18, front = 1.0, side = 1.2, low = false, budget = 1.1, ammoN = 46, obj = { mass = 0.3, cost = 0.4, thick = 0.3 },
		cut = { "mobility", "roof", "side", "front" }, fuel = { "GenericDiesel" }, multi = false,
		gunMargin = 1.05, turbinePenalty = 0.1,
		why = "Puts the engine in front of the crew so a frontal penetration hits machinery first; crew and ammunition sit at the rear." },
	fast = { name = "Fast, bustle autoloader", loading = "auto", ammo = "bustle", engine = "rear", orient = "trans", turret = "manned",
		hpt = 28, front = 0.9, side = 0.8, low = false, budget = 1.0, ammoN = 32, obj = { mass = 0.6, cost = 0.25, thick = 0.15 },
		cut = { "front", "side", "roof", "mobility" }, fuel = { "GenericDiesel", "Turbine" }, multi = false,
		gunMargin = 0.95, turbinePenalty = 0,
		why = "Mobility and rate of fire: three crew, autoloader in an armoured bustle, compact hull, high power." },
	unmanned = { name = "Crew capsule, unmanned turret", loading = "auto", ammo = "bustle", engine = "rear", orient = "trans", turret = "unmanned",
		hpt = 24, front = 1.1, side = 0.9, low = false, budget = 1.1, ammoN = 32, obj = { mass = 0.4, cost = 0.4, thick = 0.2 },
		cut = { "roof", "side", "mobility", "front" }, fuel = { "GenericDiesel" }, multi = false,
		gunMargin = 1.05, turbinePenalty = 0.1,
		why = "All crew in an armoured box at the hull front; the turret holds only the gun and its ammunition." },
	acf = { name = "ACF competitive", loading = "auto", ammo = "bustle", engine = "rear", orient = "trans", turret = "unmanned",
		hpt = 35, front = 1.15, side = 0.7, low = true, budget = 1.0, ammoN = 24, obj = { mass = 0.7, cost = 0.25, thick = 0.05 },
		cut = { "roof", "side", "front", "mobility" }, fuel = { "GenericDiesel", "Turbine", "GenericPetrol" }, multi = true,
		gunMargin = 1.05, turbinePenalty = 0.1,
		why = "What wins ACF fights: mobility first, the main gun second, crew in a small armoured front capsule, unmanned autoloaded turret, mass-efficient frontal armour." },
}

-- The gun's elevation and depression a school requires, in degrees, after the tank it follows: a manual loader the M1
-- Abrams (+20/-10) or, front engined, the Leopard 2 (+20/-9); a split autoloader the T-72 (+14/-6); a bustle autoloader
-- the Leclerc (+15/-8). A brief may ask for its own (brief.elevation, brief.depression).
local ARCS = {
	protected = { up = 20, down = 10 }, frontengine = { up = 20, down = 9 }, compact = { up = 14, down = 6 },
	fast = { up = 15, down = 8 }, unmanned = { up = 15, down = 8 }, acf = { up = 15, down = 8 },
}
for name, arc in pairs(ARCS) do Designer.SCHOOLS[name].arc = arc end
local ARC_LEAST, ARC_MOST = 3, 45 -- the angles a brief may ask for: at least the depression any tank needs, at most 45

local function Asked(value, default)
	if type(value) ~= "number" or value ~= value then return default end
	return max(ARC_LEAST, min(ARC_MOST, value))
end

-- Requirements a brief states -------------------------------------------------------------------------------------------

-- The guns ACF feeds from a belt: CLASS.IsBelted in ACF-3's acf/entities/guns/*.lua. Such a gun links to no loader and no
-- autoloader and fires from any linked crate. A catalogue entry's own `belted` field wins over this list.
local BELTED = { Autocannon = true, GrenadeLauncher = true, LightAutocannon = true, Machinegun = true, RotaryAutocannon = true }
function Designer.Belted(entry)
	if entry.belted ~= nil then return entry.belted == true end
	return BELTED[entry.id] == true
end

-- The bounds a brief's numbers must lie in: wide enough for every TW.Mission row, narrow enough to keep the search finite.
local MM_MOST, ROUNDS_MOST, PASSENGERS_MOST = 2000, 5000, 64
local POWER_MOST, WIDTH_LEAST, WIDTH_MOST, TONNES_MOST = 100, 60, 250, 200
local MOUNTS = { turret = false, unmanned = true } -- mount -> the crew ride in the hull

local function Within(value, low, high)
	return type(value) == "number" and value == value and value >= low and value <= high
end

--- The brief for a settled mission (TW.Mission.Draw's result) on top of base ({ school, level, seed, vary }).
function Designer.FromMission(mission, base)
	if type(mission) ~= "table" or type(base) ~= "table" then return nil, "mission or brief is not a table" end
	local out = {}
	for key, value in pairs(base) do out[key] = value end
	local gun, protect = mission.gun, mission.protect
	if protect then out.need = { front = protect.front, side = protect.side, rear = protect.rear, top = protect.top, belly = protect.belly } end
	if gun then out.effect = { id = gun.id, penetrate = mission.threat, caliber = gun.caliber, rounds = gun.rounds } end
	out.dismounts, out.power, out.mount, out.drive = mission.passengers, mission.power, mission.mount, mission.drive
	out.width, out.tonnes = mission.width, mission.tonnes
	return out
end

-- The stated protection as a need, in mm: kinetic and shaped charge at the front, side, roof, and rear and belly when given.
local function StatedNeed(need)
	if type(need) ~= "table" or not (Within(need.front, 0, MM_MOST) and Within(need.side, 0, MM_MOST) and Within(need.top, 0, MM_MOST)) then
		return nil
	end
	for _, key in ipairs({ "rear", "belly" }) do
		if need[key] ~= nil and not Within(need[key], 0, MM_MOST) then return nil end
	end
	local ke = floor(need.front + 0.5)
	return { ke = ke, ce = floor(ke * HEAT_OVER_KINETIC + 0.5), side = floor(need.side + 0.5), roof = need.top, rear = need.rear, belly = need.belly }
end

-- The catalogue gun, calibre and round count of a stated effect. A calibre left open is the smallest of the gun's whose
-- round gets through `penetrate` mm (TW.Rounds).
local function StatedGun(effect)
	if type(effect) ~= "table" then return nil, "effect is not a table" end
	local entry
	for _, gun in ipairs(TW.Toolkit.guns) do if gun.id == effect.id and gun.round then entry = gun break end end
	if not entry then return nil, "no such gun in the catalogue" end
	local caliber = effect.caliber
	if caliber ~= nil and type(caliber) ~= "number" then
		local legal = type(caliber) == "table" and Within(caliber[1], entry.cal.Min, entry.cal.Max) and Within(caliber[2], caliber[1], entry.cal.Max)
		if not legal then return nil, "calibre range out of the gun's limits" end
	end
	if type(caliber) ~= "number" then
		if not (TW.Rounds and Within(effect.penetrate, 0, MM_MOST)) then return nil, "no calibre and nothing to choose one from" end
		caliber = TW.Rounds.Caliber(entry.id, effect.penetrate, caliber and caliber[1] or entry.cal.Min, caliber and caliber[2] or entry.cal.Max)
	end
	if not Within(caliber, entry.cal.Min, entry.cal.Max) then return nil, "calibre out of the gun's limits" end
	if not Within(effect.rounds, 1, ROUNDS_MOST) then return nil, "round count out of range" end
	return entry, caliber, floor(effect.rounds)
end

-- Every stated number is in range, or which one is not.
local function CheckStated(brief)
	if brief.dismounts ~= nil and not (Within(brief.dismounts, 0, PASSENGERS_MOST) and brief.dismounts == floor(brief.dismounts)) then return "dismounts out of range" end
	if brief.power ~= nil and not Within(brief.power, 1, POWER_MOST) then return "power out of range" end
	if brief.width ~= nil and not Within(brief.width, WIDTH_LEAST, WIDTH_MOST) then return "width out of range" end
	if brief.tonnes ~= nil and not Within(brief.tonnes, 1, TONNES_MOST) then return "tonnes out of range" end
	if brief.mount == "remote" then return "a remote weapon mount cannot be built yet" end
	if brief.mount ~= nil and MOUNTS[brief.mount] == nil then return "unknown mount" end
	if brief.drive == "wheels" then return "there is no wheeled chassis yet" end
	if brief.drive ~= nil and brief.drive ~= "tracks" then return "unknown drive" end
	return nil
end

-- Levels: designer.js TIER rows. front, side and roof are the threat to survive in mm of RHA, budget in points.
Designer.LEVELS = {
	[0] = { mats = { "RHA" }, calMin = 90, calMax = 105, front = 220, side = 35, roof = 20, budget = 200 },
	[1] = { mats = { "RHA", "HHRHA", "NERA", "Textolite", "Aramid", "LightERA" }, calMin = 105, calMax = 125, front = 400, side = 55, roof = 25, budget = 330 },
	[2] = { mats = { "RHA", "HHRHA", "NERA", "Textolite", "Aramid", "LightERA", "SiliconCarbide", "DU", "HeavyERA" },
		calMin = 115, calMax = 140, front = 550, side = 80, roof = 35, budget = 450 },
}

-- Helpers ---------------------------------------------------------------------------------------------------------------

local function Round(value) return floor(value + 0.5) end -- JavaScript Math.round
local function Round1(value) return Round(value * 10) / 10 end
local function Clamp(value, low, high) return max(low, min(high, value)) end

-- Draws a standard normal from two uniforms of the seeded generator (Box-Muller, cosine branch). 1 - u keeps the log finite.
local function Normal(rand)
	local first, second = rand(), rand()
	return sqrt(-2 * log(1 - first)) * cos(2 * math.pi * second)
end

-- A seeded draw source for one choice: the uniform generator and the normal built on it.
local function Source(seed)
	return TW.Style.Rng(seed)
end

local function Toolkit()
	return TW.Toolkit
end

-- The prototype's seed mix for the gun and ammunition draws (kept apart from the engine pick's draw).
local function ChoiceSeed(seed, level, schoolKey)
	return seed * 977 + level * 31 + #schoolKey * 7
end
local function EngineSeed(seed, level)
	return seed * 131 + level
end

-- Whole-number test that also rejects nan and inf.
local function IsInteger(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge and value == floor(value)
end

local function CopyNeed(need)
	return { ke = need.ke, ce = need.ce, side = need.side, roof = need.roof, rear = need.rear, belly = need.belly }
end

-- Brief to choice ---------------------------------------------------------------------------------------------------------

function Designer.Choose(brief)
	if type(brief) ~= "table" then return nil, "brief is not a table" end
	local school = Designer.SCHOOLS[brief.school]
	if not school then return nil, "unknown school" end
	if not IsInteger(brief.level) or not Designer.LEVELS[brief.level] then return nil, "level out of range" end
	if type(brief.seed) ~= "number" or brief.seed ~= brief.seed or brief.seed == math.huge or brief.seed == -math.huge then
		return nil, "seed is not a number"
	end
	local wrong = CheckStated(brief)
	if wrong then return nil, wrong end
	local kit = Toolkit()
	local gunEntry, stated, rounds
	if brief.effect ~= nil then
		gunEntry, stated, rounds = StatedGun(brief.effect)
		if not gunEntry then return nil, stated end
	else
		for _, gun in ipairs(kit.guns) do if gun.id == "Cannon" then gunEntry = gun break end end
		if not gunEntry then return nil, "no cannon in the catalogue" end
	end

	local level = brief.level
	local row = Designer.LEVELS[level]
	local vary = brief.vary or 0
	local room = brief.room or 0
	local rand = Source(ChoiceSeed(brief.seed, level, brief.school))
	local function jit(spread) return 1 + Clamp(Normal(rand), -JITTER_LIMIT, JITTER_LIMIT) * spread * vary end

	local power = school.hpt * POWER_BY_LEVEL[level] * jit(POWER_JITTER)
	power = brief.power or power
	local front = (brief.front and brief.front > 0) and brief.front or row.front
	local side = (brief.side and brief.side > 0) and brief.side or row.side
	local ke = Round(front * school.front)
	local need = { ke = ke, ce = Round(ke * HEAT_OVER_KINETIC), side = Round(side * school.side), roof = row.roof }
	if brief.need ~= nil then
		need = StatedNeed(brief.need)
		if not need then return nil, "protection out of range" end
	end
	local budget = Round((brief.budget and brief.budget > 0) and brief.budget or row.budget * school.budget * (1 + ROOM_BUDGET * room))

	-- The gun: the stated effect's, else a cannon sized to the front, moved in calibre steps by the variation, kept inside
	-- the level's range.
	local caliber, roundLength = stated, nil
	if stated then
		roundLength = gunEntry.round.MaxLength * stated / gunEntry.cal.Base / 100 -- the catalogue's centimetres, in metres
	else
		local want = front * school.gunMargin * GUN_MARGIN
		caliber = Clamp(ceil(want / PEN_PER_CAL / CAL_STEP) * CAL_STEP, row.calMin, row.calMax)
		caliber = Clamp(caliber + CAL_STEP * Round(Clamp(Normal(rand) * vary * CAL_JITTER, -CAL_STEP_LIMIT, CAL_STEP_LIMIT)), row.calMin, row.calMax)
		roundLength = Clamp(ROUND_LEN_PER_CAL * caliber, ROUND_LEN_MIN, ROUND_LEN_MAX)
	end
	local ratio = caliber / gunEntry.cal.Base
	local gun = { id = gunEntry.id, caliber = caliber, mass = Round(gunEntry.mass * ratio ^ 3), cost = Round1(gunEntry.cost_scalar * caliber) }
	local roundMass = ROUND_KG_AT_REF * (caliber / ROUND_KG_REF_CAL) ^ 3

	local unmanned = school.turret == "unmanned"
	if brief.mount ~= nil then unmanned = MOUNTS[brief.mount] end
	-- loading follows the gun: a belt needs neither a loader nor an autoloader
	local loading = Designer.Belted(gunEntry) and "belt" or school.loading
	local auto = loading == "auto"
	local loader
	if auto then loader = { mass = Round(roundLength * LOADER_BOX), cost = Round1(caliber * LOADER_COST_PER_MM) } end

	local count = rounds or Round(school.ammoN * (caliber > BIG_CAL and BIG_CAL_AMMO or 1) * jit(AMMO_JITTER))
	-- a belt's rounds cannot be restocked from the hull: they all ride with the gun
	local plan = loading == "belt" and "bustle" or school.ammo
	local dismounts = brief.dismounts or 0
	local driverMetres = school.low and DRIVER_LOW or DRIVER_UPRIGHT

	return {
		school = brief.school, level = level, seed = brief.seed, vary = vary, room = room,
		arc = { up = Asked(brief.elevation, school.arc.up), down = Asked(brief.depression, school.arc.down) },
		need = need, budget = budget, power = power, powerUncut = power,
		gun = gun,
		round = { length = roundLength / METRES_PER_INCH, mass = roundMass, estimate = true, lengthMetres = roundLength },
		loading = loading, crew = loading == "loader" and CREW_LOADER or CREW_AUTO, unmanned = unmanned, loader = loader,
		-- passengers leave by the rear wall, so a vehicle that carries them has its engine in front
		dismounts = dismounts, engineAt = dismounts > 0 and "front" or school.engine, width = brief.width, tonnes = brief.tonnes,
		ammo = { count = count, plan = plan, ready = plan == PLAN_SPLIT and min(READY_MAX, count) or count, mass = Round(count * roundMass) },
		driver = driverMetres / METRES_PER_INCH, driverMetres = driverMetres,
	}
end

-- Engine ------------------------------------------------------------------------------------------------------------------

local function Candidate(entry, count)
	local sizeIn = entry.size_in
	return {
		id = entry.id, count = count, entry = entry,
		length = sizeIn[1], width = sizeIn[2], height = sizeIn[3],
		mass = entry.mass * count, cost = entry.cost * count, kw = entry.peak_kw * count,
	}
end

-- Weighted draw of one option: option i weighs PICK_WEIGHT^(i / max(vary, PICK_VARY_MIN)), earlier options are likelier.
-- With no variation the first option is taken and no draw is made.
local function PickIndex(options, weight, vary, rand)
	if vary == 0 or #options <= 1 then return 1 end
	local weights, sum = {}, 0
	for index = 1, #options do
		weights[index] = weight ^ ((index - 1) * (1 / max(vary, PICK_VARY_MIN)))
		sum = sum + weights[index]
	end
	local draw = rand() * sum
	for index = 1, #options do
		draw = draw - weights[index]
		if draw <= 0 then return index end
	end
	return 1
end

function Designer.Engine(choice, tonnes, allowed)
	local kit = Toolkit()
	local school = Designer.SCHOOLS[choice.school]
	local kinds = {}
	for _, kind in ipairs(school.fuel) do kinds[kind] = true end
	local engines = {}
	for _, entry in ipairs(kit.engines) do
		if kinds[entry.type] and entry.size_in and (not allowed or allowed(entry, 1)) then engines[#engines + 1] = entry end
	end
	if #engines == 0 then return nil, "no engine is allowed" end

	local needKw = choice.power * tonnes / kit.globals.KwToHp / kit.torque_mult
	local maxHeight = choice.driverMetres + DECK_ALLOW + (choice.unmanned and DECK_ALLOW_UNMANNED or 0)
	local hullWidth = choice.width and choice.width * METRES_PER_INCH or HULL_WIDTH
	local widthLimit = hullWidth - 2 * SIDE_WALL - WIDTH_SLACK
	local engineAt = choice.engineAt or school.engine
	local options = {}
	for _, entry in ipairs(engines) do
		for count = 1, (school.multi and MAX_MULTI or 1) do
			if entry.peak_kw * count >= needKw * POWER_MARGIN and (not allowed or allowed(entry, count)) then
				local length, width, height = entry.size_in[1] * METRES_PER_INCH, entry.size_in[2] * METRES_PER_INCH, entry.size_in[3] * METRES_PER_INCH
				local fits = not (engineAt == "rear" and height > maxHeight) and not (min(length, width) > widthLimit)
				if fits then
					local volume = length * width * height * count
					local cost = entry.cost * count
					local score = cost / SCORE_COST_DIV + volume * (school.low and SCORE_VOL_LOW or SCORE_VOL)
						+ max(0, height - choice.driverMetres - SCORE_HEIGHT_CLEAR) * SCORE_HEIGHT_W + entry.mass * count / SCORE_MASS_DIV
						+ (count > 1 and SCORE_MULTI or 0) + (entry.type == TURBINE_TYPE and school.turbinePenalty or 0)
						+ max(0, (entry.peak_kw * count - needKw) / needKw) * SCORE_EXCESS_W
					local option = Candidate(entry, count)
					option.score, option.order = score, #options + 1
					options[#options + 1] = option
				end
			end
		end
	end
	-- table.sort is not stable: ties keep the order the options were generated in, as the prototype's sort does.
	table.sort(options, function(a, b)
		if a.score ~= b.score then return a.score < b.score end
		return a.order < b.order
	end)
	if #options == 0 then
		local big
		for _, entry in ipairs(engines) do
			if not big or entry.peak_kw > big.peak_kw then big = entry end
		end
		options[1] = Candidate(big, 1)
		options[1].score = ENGINE_FALLBACK_SCORE
	end

	local top = {}
	for index = 1, min(PICK_OPTIONS, #options) do top[index] = options[index] end
	local chosen = PickIndex(top, PICK_WEIGHT, choice.vary, Source(EngineSeed(choice.seed, choice.level)))
	local pick = options[chosen]
	local others = {}
	for _, option in ipairs(options) do
		if option ~= pick and #others < 3 then others[#others + 1] = option end
	end
	return pick, others
end

-- Fuel --------------------------------------------------------------------------------------------------------------------

-- Fuel for about FUEL_HOURS at FUEL_THROTTLE: returns litres (rounded to FUEL_STEP) and kilograms (unrounded). ACF burns
-- FuelRate x efficiency x peak kW per unit of time, as a mass; litres are that mass over the density of the engine's own fuel
-- (acf/menu/items/engines_cl.lua: FuelRate * Efficiency * PeakkW / (60 * Density)).
function Designer.Fuel(pick)
	local kit = Toolkit()
	local fuelId = pick.entry.fuel and pick.entry.fuel[1] or FUEL_DEFAULT
	local density
	for _, fuel in ipairs(kit.fuel) do
		if fuel.id == fuelId then density = fuel.density end
	end
	if not density then
		for _, fuel in ipairs(kit.fuel) do
			if fuel.id == FUEL_DEFAULT then density = fuel.density end
		end
	end
	local kilograms = pick.entry.eff * pick.kw * kit.torque_mult * kit.globals.FuelRate * FUEL_THROTTLE * FUEL_HOURS
	return Round(kilograms / density / FUEL_STEP) * FUEL_STEP, kilograms
end

-- Budget cuts -------------------------------------------------------------------------------------------------------------

function Designer.Cut(choice, step)
	local school = Designer.SCHOOLS[choice.school]
	local what = school.cut[floor(step / CUTS_PER_KIND) % #school.cut + 1]
	local out = {}
	for key, value in pairs(choice) do out[key] = value end
	out.need = CopyNeed(choice.need)
	if what == "mobility" and choice.power < choice.powerUncut * CUT_MOBILITY_FLOOR then return out, "none" end
	if what == "side" then
		out.need.side = Round(choice.need.side * CUT_SIDE_ROOF)
		out.need.rear = choice.need.rear and Round(choice.need.rear * CUT_SIDE_ROOF)
	elseif what == "roof" then
		out.need.roof = Round(choice.need.roof * CUT_SIDE_ROOF)
		out.need.belly = choice.need.belly and Round(choice.need.belly * CUT_SIDE_ROOF)
	elseif what == "front" then
		out.need.ke = Round(choice.need.ke * CUT_FRONT)
		out.need.ce = Round(choice.need.ce * CUT_FRONT)
	elseif what == "mobility" then
		out.power = choice.power * CUT_MOBILITY
	end
	return out, what
end
