-- Broad strokes: players give hard limits and broad strokes, the mod does the specifics. Each dial is one setting from
-- 0 to 100 (player_role: 0 neutral, 1 fair game, 2 hunted); moving it writes the detailed settings it stands for, each
-- kept inside its own range. 50 (and role 1) gives the shipped defaults. The detailed settings stay on the Advanced
-- pages for fine tuning, until the dial that owns them is moved again. Read once a dial changes, never per tick.
TW = TW or {}
local B = {}
TW.Broad = B

local function Lerp(t, a, b) return a + (b - a) * t end
local function Round(x, step) step = step or 1 return math.floor(x / step + 0.5) * step end
local function On(yes) return yes and 1 or 0 end

-- T is the dial's position, 0..1.
B.Dials = {
	-- Calm to relentless: how fast sides field vehicles, launch rockets and mass an event battle. Vehicle builds reach
	-- their floor (sv_governor.lua SPAWN_GAP_MIN, 12 s) at the middle; past it rockets and battles keep speeding up.
	pace = function(t)
		return { spawn_interval = Round(60 * 0.2 ^ math.min(2 * t, 1), 0.5), at_cooldown = Round(10 * 0.25 ^ t, 0.5), battle_mass = Round(Lerp(t, 1, 5), 0.5) }
	end,
	-- Forgiving to brutal: weapon damage, anti-tank aim and penetration, all together.
	lethality = function(t)
		return { infantry_damage = Round(Lerp(t, 0.5, 3.5), 0.1), soldier_vehicle_damage = Round(Lerp(t, 2, 14), 0.5),
			at_aim_error = Round(Lerp(t, 2, 0), 0.1), at_pen = Round(Lerp(t, 200, 600), 10) }
	end,
	-- Bare war to full world: memory and hulks, the director, the generals' banter, settlements, supply drops.
	living_world = function(t)
		return { memory = On(t > 0), memory_hulks = Round(20 * t), director = On(t >= 0.2),
			banter = On(t >= 0.3), colony = On(t >= 0.6), req_drop = Round(120 * t, 5) }
	end,
	-- Smoothest framerate to most spectacle: cheaper vehicle drawing and how long wrecks stay.
	spectacle = function(t) return { render_trim = 0, wreck_time = Round(2 * 9 ^ t) } end,
}
-- You in the war: neutral (left alone until you attack), fair game (shot on sight), hunted (short spawn protection).
B.ROLES = {
	[0] = { hunt_players = 0, safe_zone = 1, safe_zone_time = 30 },
	[1] = { hunt_players = 1, safe_zone = 1, safe_zone_time = 20 },
	[2] = { hunt_players = 1, safe_zone = 1, safe_zone_time = 5 },
}
B.Names = { "pace", "lethality", "player_role", "living_world", "spectacle" }

-- The Performance level (tw_performance, 1 Low .. 3 High) is the one dial players are shown for smoothness. It names how many
-- fights ("streams") the war keeps going at once, least to most, and every limit is the bare
-- minimum that keeps the least number of streams going: a stream is at most MEN_PER_STREAM soldiers, so the soldier cap
-- is that many per guaranteed stream, squads are sized
-- to hold them, vehicles and units from other mods follow the most streams, and the world's background (memory, banter,
-- settlements, wreck time) is trimmed to match. Actions and their speed never change with it.
B.STREAMS = { [1] = { 1, 2 }, [2] = { 2, 4 }, [3] = { 4, 6 } }
B.MEN_PER_STREAM = 48
B.LEVELS = { [1] = { living_world = 0, spectacle = 30 }, [2] = { living_world = 0, spectacle = 50 }, [3] = { living_world = 0, spectacle = 75 } } -- the living world is opt-in at every level (the Living world dial)

--- Every setting Level stands for ({ setting = value }), each held to its registered range; a bad level is held to 1..3.
function B.Level(level)
	local n = math.Clamp(math.floor((tonumber(level) or 2) + 0.5), 1, 3)
	local least, most = B.STREAMS[n][1], B.STREAMS[n][2]
	local npcs = least * B.MEN_PER_STREAM
	local perBase = math.ceil(npcs / 2) -- two sides
	local size = math.Clamp(math.ceil(perBase / 8), 4, 8)
	local row = B.LEVELS[n]
	local out = { living_world = row.living_world, spectacle = row.spectacle, max_npcs = npcs, squad_size = size,
		squads_per_base = math.ceil(perBase / size), max_units = most, legion_cap = 2 * most, legion_real = 2 * most * (n + 1),
		at_squads_per_base = math.ceil(least / 2) }
	for key, v in pairs(out) do
		local info = TW.CVInfo and TW.CVInfo[key]
		if info and info.Min and info.Max then out[key] = math.Clamp(v, info.Min, info.Max) end
	end
	return out
end

--- Writes the current level's settings (SERVER). Run when the level changes and once when the mod loads.
function B.Apply()
	local cv = GetConVar and GetConVar("tw_performance")
	for key, v in pairs(B.Level(cv and cv:GetInt() or 2)) do RunConsoleCommand("tw_" .. key, tostring(v)) end
end

--- The detailed settings dial Name at Value stands for ({ setting = value }), each clamped to its registered range;
--- nil for a name that is not a dial. Value is untrusted.
function B.Derive(name, value)
	value = tonumber(value) or 0
	local out
	if name == "player_role" then
		local role = B.ROLES[math.Clamp(math.floor(value + 0.5), 0, 2)]
		out = {}
		for key, v in pairs(role) do out[key] = v end
	elseif B.Dials[name] then
		out = B.Dials[name](math.Clamp(value / 100, 0, 1))
	else
		return nil
	end
	for key, v in pairs(out) do
		local info = TW.CVInfo and TW.CVInfo[key]
		if info and info.Min and info.Max then out[key] = math.Clamp(v, info.Min, info.Max) end
	end
	return out
end

if SERVER and cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("tw_performance", function(_, _, value)
		for key, v in pairs(B.Level(value)) do RunConsoleCommand("tw_" .. key, tostring(v)) end
	end, "TW_Broad")
	if timer and timer.Simple then timer.Simple(3, B.Apply) end -- the level is the limits, on every load too
	for _, name in ipairs(B.Names) do
		cvars.AddChangeCallback("tw_" .. name, function(_, _, value)
			for key, v in pairs(B.Derive(name, value) or {}) do RunConsoleCommand("tw_" .. key, tostring(v)) end
		end, "TW_Broad")
	end
end

return B
