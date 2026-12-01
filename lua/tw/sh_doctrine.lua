-- Doctrines (TOTAL_WARFARE.md section 0, stroke B): how a faction fights, as one profile every system reads, so a
-- faction's doctrine changes the whole war it makes, each difference with a tell a watcher can see:
--   General      the general's own doctrine (sv_general.lua Gen.Doctrines); nil: it draws one per match
--   Posts        forward posts it keeps at most (sv_expand.lua), PostReserve: supply it keeps back when building one
--   FortCells    frontier cells it fortifies at once, FortPerCell: cover pieces in each (sv_fort.lua); 0: it digs nothing
--   MainEvery    every MainEvery-th rifle squad stays with the general's main body, the rest raid (sv_infantry.lua)
--   PushShare, PushLead   the share of the map and the lead over its strongest enemy that launch an offensive
--   CounterFor   seconds a counter-attack for a lost post lasts; LastStand: false = it never falls back (sv_events.lua)
--   Nests        the emplacements each forward post builds once its cover is complete, in order (sv_emplace.lua;
--                dupe: a vehicle-library emplacement, when one is installed and a vehicle slot is free; a SAM site
--                is added first by itself once the side has seen hostile aircraft, so it is never listed here)
-- A faction file names one (Doctrine = "fortress"); an unknown name is refused when the faction is made or changed.
TW = TW or {}
local D = TW.Doctrine or {}
TW.Doctrine = D

D.List = { "standard", "guerrilla", "swarm", "fortress", "blitz" }
D.Profiles = {
	standard = { Label = "Standard: masses, keeps a reserve, assaults", General = nil, Posts = 4, PostReserve = 80, FortCells = 6, FortPerCell = 4,
		MainEvery = 3, PushShare = 0.25, PushLead = 0.65, CounterFor = 90, LastStand = true, Nests = { "mg", "dupe" } },
	guerrilla = { Label = "Guerrilla: raids the frontier, digs in little, slips away", General = "raider", Posts = 2, PostReserve = 40, FortCells = 2, FortPerCell = 2,
		MainEvery = 5, PushShare = 0.3, PushLead = 0.75, CounterFor = 45, LastStand = true, Nests = { "mortar" } },
	swarm = { Label = "Swarm: spreads everywhere, hunts the nearest, never falls back", General = "hunter", Posts = 6, PostReserve = 0, FortCells = 0, FortPerCell = 0,
		MainEvery = 2, PushShare = 0.15, PushLead = 0.55, CounterFor = 120, LastStand = false, Nests = {} },
	fortress = { Label = "Fortress: fortifies every cell it holds, pushes only when sure", General = "prober", Posts = 6, PostReserve = 150, FortCells = 12, FortPerCell = 6,
		MainEvery = 2, PushShare = 0.4, PushLead = 0.8, CounterFor = 150, LastStand = true, Nests = { "mg", "mortar", "mg", "dupe" } },
	blitz = { Label = "Blitz: expands fast, attacks early, builds little", General = "raider", Posts = 5, PostReserve = 0, FortCells = 1, FortPerCell = 2,
		MainEvery = 2, PushShare = 0.15, PushLead = 0.55, CounterFor = 60, LastStand = true, Nests = { "mg" } },
}

--- The profile named Name, or the standard one.
function D.Named(name) return D.Profiles[name] or D.Profiles.standard end

-- "arsenal": a faction whose doctrine is read from the vehicles it fields (D.FromTypes), so a side armed from fast
-- light packs fights as a blitz and one heavy with guns digs in. Read again every ARSENAL_EVERY s (a pack can grow).
D.ARSENAL, D.ARSENAL_LABEL, D.ARSENAL_EVERY = "arsenal", "Arsenal: read from the vehicles it fields", 30
D.LIGHT = { LT = true, IFV = true, Transport = true }
D.BLITZ_SHARE, D.FORTRESS_SHARE = 0.6, 0.4

--- The doctrine a vehicle arsenal suggests. Counts: { [type] = vehicles } (TW.Types names). Light (LT, IFV,
--- Transport) at BLITZ_SHARE or more: blitz; SPGs at FORTRESS_SHARE or more: fortress; else (none too) standard.
function D.FromTypes(counts)
	local total, light = 0, 0
	for kind, count in pairs(counts or {}) do
		total = total + count
		if D.LIGHT[kind] then light = light + count end
	end
	if total == 0 then return "standard" end
	if light / total >= D.BLITZ_SHARE then return "blitz" end
	if (counts.SPG or 0) / total >= D.FORTRESS_SHARE then return "fortress" end
	return "standard"
end

-- The vehicle types a faction fields now: its roster's drivable library vehicles (server only).
local function ArsenalTypes(faction)
	local counts, providers, vehicles = {}, TW.Providers, TW.Vehicles
	local ids = providers and providers.Roster and providers.Roster(faction)
	for id in pairs(ids or {}) do
		local entry = vehicles and vehicles.Library[id]
		local kind = entry and not entry.Unsupported and TW.NormalizeType(entry.Type or entry.RawType)
		if kind then counts[kind] = (counts[kind] or 0) + 1 end
	end
	return counts
end

local Read = setmetatable({}, { __mode = "k" }) -- faction -> { Name, At }
--- The doctrine name a faction fights by: its own, or for "arsenal" the one its vehicles suggest.
function D.NameOf(faction)
	local name = faction and faction.Doctrine
	if name ~= D.ARSENAL then return name end
	local now = CurTime and CurTime() or 0
	local read = Read[faction]
	if not read or now - read.At > D.ARSENAL_EVERY then
		read = { Name = D.FromTypes(ArsenalTypes(faction)), At = now }
		Read[faction] = read
	end
	return read.Name
end

--- True when Name is a doctrine a faction may name (a profile, or "arsenal").
function D.Valid(name) return D.Profiles[name] ~= nil or name == D.ARSENAL end

--- The profile of a side (a base): its faction's doctrine, else standard.
function D.Of(side)
	local factions = TW.FactionData
	local faction = factions and side and side.GetFactionName and factions.ByName(side:GetFactionName())
	return D.Named(D.NameOf(faction))
end
