-- Mission: the requirements language. A mission is only needs, never a shape: what it carries (gun, crew, passengers,
-- cargo), how well each side must be protected (mm), how fast it must be (hp per tonne), what it runs on, how heavy a
-- step it may take (kg per cm2), how wide it may be, and for aircraft how it flies. A pair { low, high } is drawn per
-- seed; a list of strings is a free choice the seed makes, and the search keeps the choice that serves best. The plain
-- numbers allround, ambush, shield, see, mud, march and mines say how much each reason counts (sv_score.lua): they, not
-- the kind's name, decide the layout, and a pair lets each unit's brief weigh them its own way. TW.Concept turns one of these into a vehicle. Anything can be
-- asked for: a mission is a plain table, and a caller may pass its own or override any field of these.
-- Numbers follow real vehicles of each role (sources in dev/docs/GENERATOR.md).
TW = TW or {}
local Mission = TW.Mission or {}
TW.Mission = Mission

local function P(front, side, rear, top, belly) return { front = front, side = side, rear = rear, top = top, belly = belly } end

Mission.ORDER = { "mbt", "light_tank", "tank_destroyer", "ifv", "apc", "recon", "spg", "mortar_carrier", "spaag", "truck",
	"armoured_car", "attack_helicopter", "transport_helicopter", "fighter", "attack_aircraft", "transport_aircraft", "patrol_boat" }

Mission.LIST = {
	mbt = { engineAt = { "rear", "front" }, allround = { 1.5, 4 }, ambush = { 0, 1.5 }, shield = { 0.3, 3 }, see = { 0.3, 3 }, mud = 1, march = 0.3, limit = 70, trench = { 2.6, 3 }, tonnes = 52, medium = "land", drive = { "tracks" }, crew = { "Driver", "Gunner", "Commander" }, loader = { "human", "auto" },
		threat = { 400, 500 }, gun = { id = "Cannon", caliber = { 100, 125 }, rounds = { 32, 44 } }, mount = { "turret", "turret", "unmanned", "casemate" },
		protect = { front = { 300, 550 }, side = { 50, 80 }, rear = { 35, 45 }, top = { 25, 40 }, belly = { 20, 35 } },
		power = { 20, 28 }, pressure = { 0.8, 0.95 }, width = 146 },
	light_tank = { engineAt = { "rear", "front" }, allround = { 1.5, 4 }, ambush = { 0, 1.5 }, shield = { 0, 2 }, see = { 0.3, 3 }, mud = 2, march = 0.5, limit = 42, trench = { 2.1, 2.5 }, tonnes = 20, medium = "land", drive = { "tracks" }, crew = { "Driver", "Gunner", "Commander" }, loader = { "human", "auto" },
		threat = { 240, 320 }, gun = { id = "Cannon", caliber = { 75, 105 }, rounds = { 30, 45 } }, mount = { "turret", "unmanned" },
		protect = { front = { 60, 150 }, side = { 20, 40 }, rear = { 15, 25 }, top = { 12, 20 }, belly = { 10, 16 } },
		power = { 22, 30 }, pressure = { 0.5, 0.75 }, width = 128 },
	tank_destroyer = { engineAt = { "rear", "front" }, allround = { 0, 2.5 }, ambush = { 1, 4 }, shield = { 0.3, 2.5 }, see = { 0, 1 }, mud = 1, march = 0.3, limit = 45, trench = { 2.1, 2.6 }, tonnes = 26, medium = "land", drive = { "tracks" }, crew = { "Driver", "Gunner", "Commander" }, loader = { "human", "auto" },
		threat = { 420, 520 }, gun = { id = "Cannon", caliber = { 90, 125 }, rounds = { 30, 40 } }, mount = { "casemate", "turret", "unmanned" },
		protect = { front = { 150, 300 }, side = { 30, 50 }, rear = { 20, 30 }, top = { 15, 25 }, belly = { 12, 20 } },
		power = { 16, 22 }, pressure = { 0.7, 0.9 }, width = 130 },
	ifv = { allround = { 1, 3 }, shield = { 0.3, 2.5 }, see = { 0.3, 2.5 }, mud = { 0.3, 2 }, march = { 0.3, 2 }, limit = 43, trench = { 2.2, 2.8 }, tonnes = 24, medium = "land", drive = { "tracks", "tracks", "wheels" }, crew = { "Driver", "Gunner", "Commander" }, passengers = { 6, 9 },
		threat = { 60, 100 }, gun = { id = "Autocannon", caliber = { 25, 40 }, rounds = { 200, 500 } }, mount = { "turret", "unmanned" },
		protect = { front = { 50, 140 }, side = { 20, 45 }, rear = { 15, 25 }, top = { 12, 20 }, belly = { 12, 25 } },
		power = { 18, 28 }, pressure = { 0.65, 0.85 }, width = 134 },
	apc = { floor = { "flat", "v" }, mines = { 0.3, 3 }, allround = 1, mud = { 0, 1.5 }, march = { 1, 3 }, limit = 36, trench = { 2, 2.6 }, tonnes = 14, medium = "land", drive = { "wheels", "wheels", "tracks" }, crew = { "Driver", "Commander", "Gunner" }, passengers = { 8, 11 },
		threat = { 12, 20 }, gun = { id = "Machinegun", caliber = { 12, 15 }, rounds = { 600, 1200 } }, mount = { "remote" },
		protect = { front = { 20, 50 }, side = { 12, 20 }, rear = { 10, 15 }, top = { 8, 12 }, belly = { 10, 25 } },
		power = { 18, 25 }, pressure = { 0.6, 0.8 }, width = 120 },
	recon = { floor = { "flat", "v" }, mines = { 0, 2 }, ambush = { 0.5, 2.5 }, see = { 0.5, 3 }, shield = { 0, 1.5 }, mud = { 0.3, 2 }, march = { 0.5, 2.5 }, trench = { 1.8, 2.2 }, tonnes = 8, medium = "land", drive = { "wheels" }, crew = { "Driver", "Commander", "Gunner" },
		threat = { 40, 65 }, gun = { id = "Autocannon", caliber = { 20, 30 }, rounds = { 150, 300 } }, mount = { "turret", "unmanned", "remote" },
		protect = { front = { 20, 45 }, side = { 10, 18 }, rear = { 8, 12 }, top = { 6, 10 }, belly = { 8, 15 } },
		power = { 25, 35 }, pressure = { 0.5, 0.8 }, width = 106 },
	spg = { engineAt = { "front" }, allround = 1, mud = 1, march = 1, limit = 55, trench = { 2.4, 2.9 }, tonnes = 24, medium = "land", drive = { "tracks", "tracks", "wheels" }, crew = { "Driver", "Gunner", "Commander" }, loader = { "human", "auto" },
		gun = { id = "Howitzer", caliber = { 122, 155 }, rounds = { 30, 48 } }, mount = { "turret" }, mountAt = 0.15,
		protect = { front = { 20, 40 }, side = { 12, 20 }, rear = { 10, 15 }, top = { 10, 15 }, belly = { 8, 12 } },
		power = { 15, 22 }, pressure = { 0.7, 0.9 }, width = 132 },
	mortar_carrier = { mud = 1, march = 1, trench = { 1.9, 2.4 }, tonnes = 12, medium = "land", drive = { "tracks", "wheels" }, crew = { "Driver", "Gunner", "Loader" },
		gun = { id = "Mortar", caliber = { 81, 120 }, rounds = { 40, 80 } }, mount = { "casemate" },
		protect = { front = { 20, 40 }, side = { 12, 16 }, rear = { 10, 12 }, top = { 8, 10 }, belly = { 8, 12 } },
		power = { 18, 24 }, pressure = { 0.6, 0.8 }, width = 114 },
	spaag = { engineAt = { "rear", "front" }, allround = 3, mud = 1, march = 0.7, limit = 47, trench = { 2.4, 2.8 }, tonnes = 22, medium = "land", drive = { "tracks", "tracks", "wheels" }, crew = { "Driver", "Gunner", "Commander" },
		threat = { 30, 45 }, gun = { id = "Autocannon", caliber = { 30, 40 }, rounds = { 600, 1200 }, count = 2 }, mount = { "turret", "unmanned" }, radar = true,
		protect = { front = { 20, 50 }, side = { 12, 25 }, rear = { 10, 15 }, top = { 8, 15 }, belly = { 8, 15 } },
		power = { 18, 26 }, pressure = { 0.65, 0.85 }, width = 132 },
	truck = { tonnes = 16, medium = "land", drive = { "wheels" }, crew = { "Driver", "Commander" }, cargo = { 12, 20 }, cargoKg = { 4000, 12000 },
		soft = { "bed", "tank", "box" }, protect = { front = { 4, 10 }, side = { 3, 8 }, rear = { 3, 4 }, top = { 3, 4 }, belly = { 3, 10 } },
		power = { 14, 20 }, pressure = { 1.5, 3 }, width = 106 },
	armoured_car = { floor = { "flat", "v" }, mines = 1, ambush = 0.5, mud = 0.5, march = 2, trench = { 1.7, 2.1 }, tonnes = 6, medium = "land", drive = { "wheels" }, crew = { "Driver", "Commander" }, passengers = { 2, 4 },
		threat = { 8, 20 }, gun = { id = "Machinegun", caliber = { 7.62, 12.7 }, rounds = { 400, 800 } }, mount = { "remote", "turret" },
		protect = { front = { 10, 25 }, side = { 8, 14 }, rear = { 6, 10 }, top = { 5, 8 }, belly = { 8, 20 } },
		power = { 25, 35 }, pressure = { 1.2, 2.5 }, width = 96 },
	attack_helicopter = { length = { 11.5, 15 }, tonnes = 7, medium = "air", flight = "rotor", crew = { "Gunner", "Pilot" }, seating = "tandem",
		threat = { 45, 75 }, gun = { id = "Autocannon", caliber = { 20, 30 }, rounds = { 300, 1200 } }, mount = { "chin" }, stores = { 4, 8 },
		protect = P(12, 8, 4, 3, 10), power = { 180, 260 }, discLoading = { 35, 50 } },
	transport_helicopter = { tonnes = 9, medium = "air", flight = "rotor", crew = { "Pilot", "Pilot" }, passengers = { 8, 24 },
		protect = P(4, 3, 3, 3, 6), power = { 150, 220 }, discLoading = { 30, 45 } },
	fighter = { length = { 14, 17.5 }, tonnes = 18, medium = "air", flight = "wing", crew = { "Pilot" }, stores = { 4, 8 },
		threat = { 30, 55 }, gun = { id = "RotaryAutocannon", caliber = { 20, 30 }, rounds = { 300, 600 } }, mount = { "nose" },
		protect = P(6, 3, 3, 3, 3), power = { 220, 350 }, wingLoading = { 330, 450 }, aspect = { 2.6, 3.4 }, sweep = { 30, 48 },
		taper = { 0.2, 0.4 }, wing = { "mid", "low" }, tails = { 1, 2 } },
	attack_aircraft = { length = { 13.5, 17 }, tonnes = 14, medium = "air", flight = "wing", crew = { "Pilot" }, stores = { 6, 11 },
		threat = { 55, 80 }, gun = { id = "RotaryAutocannon", caliber = { 23, 30 }, rounds = { 500, 1200 } }, mount = { "nose" },
		protect = P(20, 12, 8, 4, 20), power = { 120, 180 }, wingLoading = { 320, 450 }, aspect = { 5, 6.5 }, sweep = { 0, 15 },
		taper = { 0.4, 0.7 }, wing = { "low", "mid" }, tails = { 1, 2 } },
	transport_aircraft = { tonnes = 40, medium = "air", flight = "wing", crew = { "Pilot", "Pilot" }, passengers = { 20, 60 }, cargo = { 20, 60 }, cargoKg = { 6000, 20000 },
		protect = P(3, 3, 3, 3, 3), power = { 120, 180 }, wingLoading = { 280, 420 }, aspect = { 8, 11 }, sweep = { 0, 28 },
		taper = { 0.3, 0.5 }, wing = { "high" }, tails = { 1 } },
	patrol_boat = { length = { 10, 20 }, tonnes = 12, medium = "water", crew = { "Driver", "Gunner", "Commander" }, passengers = { 4, 10 },
		threat = { 40, 80 }, gun = { id = "Autocannon", caliber = { 25, 40 }, rounds = { 200, 400 } }, mount = { "remote", "turret", "unmanned" },
		protect = P(12, 8, 6, 4, 4), power = { 30, 60 }, width = 150 },
}

local function Pick(rand, list) return list[math.floor(rand() * #list) % #list + 1] end

--- A mission with every range and choice settled by `rand`. name is a Mission.LIST key or a mission table; over
--- replaces fields of it. Returns the settled table (its `name` set), or nil and why.
function Mission.Draw(name, rand, over)
	local source = type(name) == "table" and name or Mission.LIST[name]
	if not source then return nil, "unknown mission " .. tostring(name) end
	local merged = {}
	for k, v in pairs(source) do merged[k] = v end
	for k, v in pairs(over or {}) do merged[k] = v end
	local out, keys = { name = type(name) == "string" and name or merged.name or "custom" }, {}
	for k in pairs(merged) do keys[#keys + 1] = k end
	table.sort(keys) -- a fixed order, so a seed always draws the same
	local function Range(v)
		if type(v) == "table" and #v == 2 and type(v[1]) == "number" then return v[1] + rand() * (v[2] - v[1]) end
		return v
	end
	for _, key in ipairs(keys) do
		local v = merged[key]
		if key == "crew" or key == "radar" then out[key] = v
		elseif key == "protect" then
			local p = {}
			for _, face in ipairs({ "front", "side", "rear", "top", "belly" }) do p[face] = Range(v[face] or 0) end
			out[key] = p
		elseif key == "gun" then
			out[key] = { id = v.id, caliber = Range(v.caliber), rounds = math.floor(Range(v.rounds)), count = v.count or 1 }
		elseif type(v) == "table" and type(v[1]) == "string" then out[key] = Pick(rand, v)
		elseif key == "tails" and type(v) == "table" then out[key] = Pick(rand, v)
		else out[key] = Range(v) end
	end
	-- The round comes first: the target picks it, and the gun is the smallest that fires one that gets through.
	local gun, rounds = out.gun, TW.Rounds
	if gun and out.threat and rounds then
		local range = merged.gun.caliber
		if type(range) == "table" then gun.caliber = rounds.Caliber(gun.id, out.threat, range[1], range[2]) end
		gun.threat, gun.round = out.threat, rounds.Pick(gun.id, gun.caliber, out.threat)
	end
	for _, key in ipairs({ "passengers", "stores" }) do
		if out[key] then out[key] = math.floor(out[key]) end
	end
	return out
end
