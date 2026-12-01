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

--- The profile of a side (a base): its faction's doctrine, else standard.
function D.Of(side)
	local factions = TW.FactionData
	local faction = factions and side and side.GetFactionName and factions.ByName(side:GetFactionName())
	return D.Named(faction and faction.Doctrine)
end
