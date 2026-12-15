-- Rounds: the first choice in an armament. What the gun must defeat (a thickness of rolled steel) picks the round;
-- penetration comes from TW.RoundTable, ACF's own numbers. Pure Lua.
TW = TW or {}
local Rounds = TW.Rounds or {}
TW.Rounds = Rounds

-- Simplest first: a full-bore shot carries the most mass into whatever it gets through, so a harder-hitting core or
-- rod is used only where the plain shot would not get through.
Rounds.ORDER = { "AP", "APCR", "APDS", "APFSDS" }
Rounds.MARGIN = 1.15 -- penetration to spare, for slope and range (rule, unverified)
local SCALE_FIELD = { APCR = "CoreScale", APDS = "CoreScale", APFSDS = "RodScale" }

-- What each war class's main gun must get through at tiers 0 to 3, in mm: the front of the vehicle it is built to
-- kill. nil is a gun that kills by blast (rule; real-world bands, unverified against play).
Rounds.THREATS = {
	tank = { what = "tank front", 200, 300, 400, 480 },
	ifv = { what = "carrier front", 25, 40, 60, 90 },
	apc = { what = "trucks and light plate", 8, 8, 15, 15 },
	supply = { what = "trucks and light plate", 8, 8, 15, 15 },
	aa = { what = "aircraft and light plate", 20, 25, 30, 35 },
}

-- A table row's value at caliber, between the sampled calibres (clamped to the ends).
local function At(rows, caliber)
	local below, above
	for _, row in ipairs(rows) do
		if row[1] <= caliber then below = row end
		if row[1] >= caliber and not above then above = row end
	end
	below, above = below or above, above or below
	if not below then return nil end
	local t = above[1] > below[1] and (caliber - below[1]) / (above[1] - below[1]) or 0
	local near = t < 0.5 and below or above
	return { pen = below[2] + (above[2] - below[2]) * t, vel = below[3] + (above[3] - below[3]) * t, prop = near[4], scale = near[5] }
end

local NO_HE = { Machinegun = true, MG = true, HMG = true, RotaryAutocannon = true, RAC = true }
--- The round for weapon ("Cannon" or "ACF.Guns.Cannon") of caliber mm that must defeat threat mm:
--- { ammo, type, data (the ACF round fields), pen, vel, threat, defeats }. The first of ORDER that gets through with
--- MARGIN to spare, else the one that penetrates most. A howitzer takes HE; threat "blast" asks for HE, nil where ACF
--- refuses it (machine guns, rotary autocannons). Nil without a table row.
function Rounds.Pick(weapon, caliber, threat)
	weapon = tostring(weapon):match("([%w_]+)$")
	if threat == "blast" and NO_HE[weapon] then return nil end
	if weapon == "Howitzer" or weapon == "Mortar" or threat == "blast" then
		return { ammo = "HE", type = "ACF.Ammunition.HE", data = { PropellantScale = 1 } }
	end
	local table_ = TW.RoundTable and TW.RoundTable[weapon]
	if not table_ then return nil end
	local best, chosen
	for _, ammo in ipairs(Rounds.ORDER) do
		local row = table_[ammo] and At(table_[ammo], caliber)
		if row then
			row.ammo = ammo
			if not best or row.pen > best.pen then best = row end
			if not chosen and threat and row.pen >= threat * Rounds.MARGIN then chosen = row end
		end
	end
	local row = chosen or best
	if not row then return nil end
	local data = { PropellantScale = row.prop }
	if row.scale then data[SCALE_FIELD[row.ammo]] = row.scale end
	return { ammo = row.ammo, type = "ACF.Ammunition." .. row.ammo, data = data, pen = row.pen, vel = row.vel,
		threat = threat, defeats = threat ~= nil and row.pen >= threat }
end

--- The smallest calibre (whole mm, lo to hi) whose best round for threat gets through with MARGIN to spare, else hi.
function Rounds.Caliber(weapon, threat, lo, hi)
	for caliber = math.ceil(lo), math.floor(hi) do
		local pick = Rounds.Pick(weapon, caliber, threat)
		if pick and pick.pen and pick.pen >= threat * Rounds.MARGIN then return caliber end
	end
	return hi
end

--- The threat of a war class at a tier (mm, and what it is), or nil for a blast gun.
function Rounds.Threat(class, tier)
	local list = Rounds.THREATS[class]
	if not list then return nil end
	return list[(tier or 0) + 1] or list[#list], list.what
end

--- One line for a blueprint: "105 mm APDS: 480 mm penetration against 400 mm (tank front)".
function Rounds.Line(caliber, pick, what)
	if not pick then return nil end
	local gun = string.format("%g mm %s", math.floor(caliber * 10 + 0.5) / 10, pick.ammo)
	if not pick.pen then return gun .. ": kills by blast, not by penetration" end
	if not pick.threat then return string.format("%s: %d mm penetration", gun, pick.pen) end
	return string.format("%s: %d mm penetration against %d mm%s, %s", gun, pick.pen, pick.threat,
		what and (" (" .. what .. ")") or "", pick.defeats and "gets through" or "does NOT get through")
end

return Rounds
