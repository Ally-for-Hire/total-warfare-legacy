-- Doctrines (TOTAL_WARFARE.md section 0, stroke B): how a faction fights, as one profile every system reads, so a
-- faction's doctrine changes the whole war it makes, each difference with a tell a watcher can see:
--   General      the general's own doctrine (sv_general.lua Gen.Doctrines); nil: it draws one per match
--   Posts        forward posts it keeps at most (sv_expand.lua), PostReserve: supply it keeps back when building one
--   FortCells    frontier cells it fortifies at once, FortPerCell: cover pieces in each (sv_fort.lua); 0: it digs nothing
--   Raiders      in a war without vehicles, the share of rifle squads kept off the general's army to raid (sv_army.lua)
--   MainEvery    every MainEvery-th rifle squad stays with the general's main body, the rest raid (sv_infantry.lua)
--   PushShare, PushLead   the share of the map and the lead over its strongest enemy that launch an offensive
--   CounterFor   seconds a counter-attack for a lost post lasts; LastStand: false = it never falls back (sv_events.lua)
--   Nests        the emplacements each forward post builds once its cover is complete, in order (sv_emplace.lua;
--                dupe: a vehicle-library emplacement, when one is installed and a vehicle slot is free; a SAM site
--                is added first by itself once the side has seen hostile aircraft, so it is never listed here)
--   Mix          how much it wants each unit role when it buys (D.MixOf; below the profiles)
-- A side's doctrine also adapts to how its war goes (D.Adapt, D.Think): losing digs in, winning presses.
-- A faction file names one (Doctrine = "fortress"); an unknown name is refused when the faction is made or changed.
TW = TW or {}
local D = TW.Doctrine or {}
TW.Doctrine = D

D.List = { "standard", "guerrilla", "swarm", "fortress", "blitz", "settler" }
D.Profiles = {
	standard = { Label = "Standard: masses, keeps a reserve, assaults", General = nil, Posts = 4, PostReserve = 80, FortCells = 6, FortPerCell = 4,
		Raiders = 0.25, MainEvery = 3, PushShare = 0.25, PushLead = 0.65, CounterFor = 90, LastStand = true, Nests = { "mg", "dupe" } },
	guerrilla = { Label = "Guerrilla: raids the frontier, digs in little, slips away", General = "raider", Posts = 2, PostReserve = 40, FortCells = 2, FortPerCell = 2,
		Raiders = 0.5, MainEvery = 5, PushShare = 0.3, PushLead = 0.75, CounterFor = 45, LastStand = true, Nests = { "mortar" } },
	swarm = { Label = "Swarm: spreads everywhere, hunts the nearest, never falls back", General = "hunter", Posts = 6, PostReserve = 0, FortCells = 0, FortPerCell = 0,
		Raiders = 0, MainEvery = 2, PushShare = 0.15, PushLead = 0.55, CounterFor = 120, LastStand = false, Nests = {} },
	fortress = { Label = "Fortress: fortifies every cell it holds, pushes only when sure", General = "prober", Posts = 6, PostReserve = 150, FortCells = 12, FortPerCell = 6,
		Raiders = 0.2, MainEvery = 2, PushShare = 0.4, PushLead = 0.8, CounterFor = 150, LastStand = true, Nests = { "mg", "mortar", "mg", "dupe" } },
	blitz = { Label = "Blitz: expands fast, attacks early, builds little", General = "raider", Posts = 5, PostReserve = 0, FortCells = 1, FortPerCell = 2,
		Raiders = 0.34, MainEvery = 2, PushShare = 0.15, PushLead = 0.55, CounterFor = 60, LastStand = true, Nests = { "mg" } },
	-- settler: builds a settlement and nothing military (dev/docs/COLONY.md); a share and lead of 1 never launch an offensive
	settler = { Label = "Settler: builds a settlement, no posts, forts or nests", General = nil, Posts = 0, PostReserve = 0, FortCells = 0, FortPerCell = 0,
		Raiders = 0, MainEvery = 1, PushShare = 1, PushLead = 1, CounterFor = 30, LastStand = true, Nests = {} },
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

-- The vehicle types a faction fields now: its roster's drivable library vehicles (server only); aircraft count as Air.
local function ArsenalTypes(faction)
	local counts, providers, vehicles = {}, TW.Providers, TW.Vehicles
	local ids = providers and providers.Roster and providers.Roster(faction)
	for id in pairs(ids or {}) do
		local entry = vehicles and vehicles.Library[id]
		local kind = entry and not entry.Unsupported and (entry.Mobility == "Aircraft" and "Air" or TW.NormalizeType(entry.Type or entry.RawType))
		if kind then counts[kind] = (counts[kind] or 0) + 1 end
	end
	return counts
end
D.ArsenalTypes = ArsenalTypes

-- What kind of force a side is, read from its vehicle set and shown beside its name (HUD): its doctrine for its vehicles.
-- Logistics vehicles do not count. Shares: Air AIRBORNE_SHARE, SPG ARTILLERY_SHARE, MBT ARMOUR_SHARE, light (D.LIGHT)
-- MECH_SHARE; a mix is combined arms; no vehicles at all, light infantry.
D.AIRBORNE_SHARE, D.ARTILLERY_SHARE, D.ARMOUR_SHARE, D.MECH_SHARE = 0.4, 0.4, 0.5, 0.6
function D.ForceOf(counts)
	local total, light = 0, 0
	for kind, count in pairs(counts or {}) do
		if kind ~= "Logistics" then
			total = total + count
			if D.LIGHT[kind] then light = light + count end
		end
	end
	if total == 0 then return "Light Infantry" end
	if (counts.Air or 0) / total >= D.AIRBORNE_SHARE then return "Airborne" end
	if (counts.SPG or 0) / total >= D.ARTILLERY_SHARE then return "Artillery Group" end
	if (counts.MBT or 0) / total >= D.ARMOUR_SHARE then return "Armoured" end
	if light / total >= D.MECH_SHARE then return "Mechanized Infantry" end
	return "Combined Arms"
end

--- Labels each active base with its force (NW2 string TW_Force, the HUD shows it), every ARSENAL_EVERY s. Creatures
--- (a faction with no vehicle provider in its roster and an archetype look) carry none.
function D.LabelForces()
	local factions = TW.FactionData
	for _, base in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		local faction = factions and factions.OfBase(base)
		local creatures = faction and (faction.Look == "zombies" or faction.Look == "antlions")
		local label = (faction and not creatures) and D.ForceOf(ArsenalTypes(faction)) or ""
		if base:GetNW2String("TW_Force", "") ~= label then base:SetNW2String("TW_Force", label) end
	end
end
if SERVER and timer then timer.Create("TW_ForceLabels", D.ARSENAL_EVERY, 0, D.LabelForces) end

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

local function Fought(side)
	local live = side and D.Live and D.Live[side]
	if live and live.Name then return D.Named(live.Name) end
	local factions = TW.FactionData
	local faction = factions and side and side.GetFactionName and factions.ByName(side:GetFactionName())
	return D.Named(D.NameOf(faction))
end

--- The profile of a side (a base): the doctrine it fights by now (D.Think adapts it), else its faction's, else standard.
--- D.Overlay(side, profile), when set, has the last word (the warlord's temperament, sv_nemesis_tactics.lua).
function D.Of(side)
	local profile = Fought(side)
	return D.Overlay and D.Overlay(side, profile) or profile
end

-- Army mix (stroke B): how much each doctrine wants each role when it buys. The general's pick of a force
-- (G:PhasePurchase) and the commander's pick of a vehicle (sv_commander.lua Produce) both multiply by it, so a blitz
-- fields fast light vehicles, a fortress guns and air defence, a swarm and guerrillas infantry. A role a mix leaves out is 1.
D.Profiles.standard.Mix = {}
D.Profiles.guerrilla.Mix = { INF = 1.5, LT = 1.4, Transport = 1.2, IFV = 1, AA = 0.8, SPG = 0.6, MBT = 0.5 }
D.Profiles.swarm.Mix = { INF = 2, LT = 1.3, IFV = 1, Transport = 1, AA = 0.6, MBT = 0.6, SPG = 0.4 }
D.Profiles.fortress.Mix = { SPG = 1.8, AA = 1.5, MBT = 1.3, INF = 1, IFV = 0.9, LT = 0.5, Transport = 0.4 }
D.Profiles.settler.Mix = {}
D.Profiles.blitz.Mix = { LT = 1.6, IFV = 1.6, Transport = 1.4, MBT = 1.1, AA = 0.7, INF = 0.7, SPG = 0.4 }

-- Start supply (part of balance): what a new side of the doctrine begins the war with. A fortress starts rich and digs,
-- a swarm starts lean and spreads, a blitz starts with enough to strike early. A faction may set its own (StartSupply).
D.START_MAX = 500
D.Profiles.standard.Start, D.Profiles.guerrilla.Start, D.Profiles.swarm.Start = 60, 45, 30
D.Profiles.fortress.Start, D.Profiles.blitz.Start, D.Profiles.settler.Start = 90, 75, 60

--- The supply Side starts with: its faction's StartSupply, else its doctrine's Start; within 0..START_MAX.
function D.StartOf(side)
	local factions = TW.FactionData
	local faction = factions and side and side.GetFactionName and factions.ByName(side:GetFactionName())
	local own = faction and tonumber(faction.StartSupply)
	return math.Clamp(math.floor(own or D.Of(side).Start or 60), 0, D.START_MAX)
end

--- How much Profile's doctrine wants Role (1 when it says nothing).
function D.MixOf(profile, role)
	local mix = profile and profile.Mix
	return mix and mix[role] or 1
end

-- A doctrine that adapts over the war (stroke B). Every ADAPT_EVERY s a side reads its fortune: its territory against
-- its strongest enemy's and the exchange since the last read. The fortune feeds a mood that keeps MOOD_KEEP of the
-- old one per read, so old evidence fades. A side whose mood sinks past MOOD_SHIFT digs in (fortress); one sinking
-- past MOOD_COLLAPSE while holding under COLLAPSE_SHARE of the map scatters to raid (guerrilla); one rising past
-- MOOD_SHIFT presses (blitz). It returns to its own doctrine once the mood is back within MOOD_HOME of even. A swarm
-- never changes.
D.ADAPT_EVERY, D.MOOD_KEEP = 10, 0.9
D.MOOD_SHIFT, D.MOOD_HOME, D.MOOD_COLLAPSE, D.COLLAPSE_SHARE = 0.45, 0.15, 0.75, 0.12
D.LAND_GAIN, D.TRADE_FULL = 2.5, 400 -- a lead of 0.4 of the map reads as a full win; 400 cost units fought: a full trade
D.STANCE = { press = "blitz", dig = "fortress", scatter = "guerrilla" }
D.STANCE_TEXT = {
	press = "%s has the upper hand and presses it: expect fast attacks everywhere.",
	dig = "%s is losing ground and digs in: guns, air defence and walls.",
	scatter = "%s's front has collapsed; it scatters into raiding parties.",
	home = "%s's fortunes have evened out; it fights its own way again.",
}

--- One read of a side's fortune, -1 (losing) to 1 (winning): its map share against its strongest enemy's, and the
--- exchange of the window (Killed and Lost, cost units), weighed by how much fighting there was.
function D.Fortune(share, enemyShare, killed, lost)
	local land = math.max(-1, math.min(1, (share - enemyShare) * D.LAND_GAIN))
	local fought = killed + lost
	if fought <= 0 then return land end
	local weight = math.min(1, fought / D.TRADE_FULL)
	return land * (1 - 0.5 * weight) + (killed - lost) / fought * 0.5 * weight
end

--- Feeds one fortune into Memo ({ Mood, Stance }) and returns the doctrine the side fights by now. Home: its own.
function D.Adapt(memo, home, fortune, share)
	memo.Mood = (memo.Mood or 0) * D.MOOD_KEEP + fortune * (1 - D.MOOD_KEEP)
	if home == "swarm" then
		memo.Stance = nil
		return home
	end
	local mood, stance = memo.Mood, memo.Stance
	if mood <= -D.MOOD_COLLAPSE and share <= D.COLLAPSE_SHARE then stance = "scatter"
	elseif mood <= -D.MOOD_SHIFT and stance ~= "scatter" then stance = "dig"
	elseif mood >= D.MOOD_SHIFT then stance = "press"
	elseif math.abs(mood) <= D.MOOD_HOME then stance = nil end
	memo.Stance = stance
	return stance and D.STANCE[stance] or home
end

D.Live = D.Live or setmetatable({}, { __mode = "k" }) -- side -> { Mood, Stance, Name, Killed, Lost }

-- The general follows its side's stance: the stance's general doctrine, back to the one it started with at home.
local function RetuneGeneral(side, name)
	local general = side.TWState and side.TWState.General
	if not (general and general.SetDoctrine) then return end
	general.HomeDoctrine = general.HomeDoctrine or general.Doctrine
	general:SetDoctrine(D.Named(name).General or general.HomeDoctrine)
end

--- Reads every side's fortune and moves its doctrine (D.Adapt); a change is announced and replans the side.
function D.Think()
	local sectors, bases = TW.Sectors, TW.ActiveBases and TW.ActiveBases() or {}
	if not (sectors and sectors.Total and sectors.Total > 0) or #bases < 2 then return end
	for _, side in ipairs(bases) do
		local faction = TW.FactionData and TW.FactionData.OfBase(side)
		local home = D.Profiles[D.NameOf(faction)] and D.NameOf(faction) or "standard"
		local share, enemy = sectors.Share(side), 0
		for _, other in ipairs(bases) do
			if TW.BasesHostile(side, other) then enemy = math.max(enemy, sectors.Share(other)) end
		end
		local stats = side.TWState and side.TWState.General and side.TWState.General.Stats
		local killed, lost = stats and stats.KilledCost or 0, stats and stats.LostCost or 0
		local memo = D.Live[side] or { Name = home, Killed = killed, Lost = lost }
		D.Live[side] = memo
		local name = D.Adapt(memo, home, D.Fortune(share, enemy, killed - memo.Killed, lost - memo.Lost), share)
		memo.Killed, memo.Lost = killed, lost
		if name ~= memo.Name then
			memo.Name = name
			local text = D.STANCE_TEXT[memo.Stance or "home"]:format(side:GetFactionName())
			TW.MsgN(string.format("[TW] doctrine: %s %s -> %s (mood %.2f, share %.2f vs %.2f)", side:GetFactionName(), home, name, memo.Mood, share, enemy))
			if TW.Notify then TW.Notify(text, side.GetColorObj and side:GetColorObj() or nil) end
			RetuneGeneral(side, name)
			if TW.Commander and TW.Commander.Replan then TW.Commander.Replan(side) end
		end
	end
end
if SERVER and timer then
	timer.Create("TW_DoctrineAdapt", D.ADAPT_EVERY, 0, function() if TW.CV and TW.CV.Enabled:GetBool() then D.Think() end end)
	hook.Add("TW_BaseRemoved", "TW_Doctrine", function(side) D.Live[side] = nil end)
end
