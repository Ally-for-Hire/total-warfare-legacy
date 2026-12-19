-- Commanders in the world (rules and words: sh_nemesis.lua). Keeps each side's roster across maps
-- (data/tw_bases/nemesis.json), puts officers at the head of squads, listens to what the war already reports (deaths,
-- assaults, posts), and lets the warlord's temperament change how the side fights. Event driven plus one 5 s pass.
local N = TW.Nemesis
local FILE = "tw_bases/nemesis.json"
local THINK, SAVE_EVERY = 5, 30
local FIELD_MAX, AWAY_MIN, AWAY_MAX, HEADLESS_FOR = 3, 90, 240, 90
local SAY_GAP, SEE_PLAYER, SEE_RIVAL = 150, 1400 ^ 2, 2000 ^ 2

local Enabled = CreateConVar("tw_nemesis", "0", FCVAR_ARCHIVE, "1 = each side is led by remembered commanders whose temperament changes how it fights.", 0, 1)

if not N.State then
	local raw = file.Read(FILE, "DATA")
	N.State = N.Clean(raw and util.JSONToTable(raw) or nil)
end
N.Field = N.Field or {}       -- officer id -> the soldier carrying them
N.Away = N.Away or {}         -- officer id -> CurTime they are back from their wounds
N.Headless = N.Headless or {} -- side name -> CurTime the side finds its feet again
N.Said = N.Said or {}

N.Enabled = Enabled

local function Changed() N.Dirty, N.Unsaved = true, true end

function N.Save()
	if not N.Unsaved then return end
	N.Unsaved = nil
	file.CreateDir("tw_bases")
	file.Write(FILE, util.TableToJSON(N.State, true))
end

local function Story(side, text)
	side.Story[#side.Story + 1] = text
	while #side.Story > N.MAX_STORY do table.remove(side.Story, 1) end
	Changed()
end

local function NextId()
	local id = "n" .. N.State.Next
	N.State.Next = N.State.Next + 1
	return id
end

local function Taken(side)
	local taken = {}
	for _, o in ipairs(side.Officers) do taken[o.Name], taken[o.Origin] = true, true end
	return taken
end

-- A side's roster, made whole: new sides get a warlord and officers under them, gaps are filled by newcomers.
local function Roster(base)
	local name = base:GetFactionName()
	local side = N.State.Sides[name]
	local atlas = TW.Atlas
	if (not side or #side.Officers == 0) and atlas and atlas.Pending and atlas.Pending() then return end -- its past first
	if not side then
		if table.Count(N.State.Sides) >= N.MAX_FACTIONS then return end
		side = { Chief = "", Officers = {}, Fallen = {}, Story = {} }
		N.State.Sides[name] = side
	end
	local school = N.School(TW.FactionData and TW.FactionData.OfBase(base) or name)
	if TW.Atlas and TW.Atlas.Inherit and TW.Atlas.Inherit(name, side, NextId) then Changed() end -- this map's past
	local fresh = #side.Officers == 0
	while #side.Officers < N.OFFICERS do
		local seat = #side.Officers + 1
		local o = N.NewOfficer(NextId(), school, math.random, fresh and ({ 90, 40, 14, 0 })[seat] or 0, Taken(side))
		side.Officers[seat] = o
		if not fresh then Story(side, N.Title(o) .. " steps up from the ranks.") end
		Changed()
	end
	return side, name
end

--- The officer with this id: officer, side record, side name.
function N.Find(id)
	for name, side in pairs(N.State.Sides) do
		for i, o in ipairs(side.Officers) do
			if o.Id == id then return o, side, name, i end
		end
	end
end

local function Chief(side)
	for _, o in ipairs(side.Officers) do if o.Id == side.Chief then return o end end
end

N.ChiefOf = Chief

local function BaseNamed(name)
	for _, base in ipairs(TW.ActiveBases()) do if base:GetFactionName() == name then return base end end
end

-- A commander on the radio (the HUD's radio feed, as the generals' banter uses it).
local function Radio(base, o, text)
	if not (IsValid(base) and text ~= "" and TW.Net.Say) then return end
	net.Start(TW.Net.Say)
	net.WriteUInt(base:EntIndex(), MAX_EDICT_BITS)
	net.WriteString((N.RankName(o) .. " " .. o.Name):sub(1, 60))
	net.WriteString(text:sub(1, 160))
	net.Broadcast()
end

local function Speak(base, o, kind, subject, gap)
	local key = o.Id .. kind .. tostring(subject or "")
	if (N.Said[key] or 0) > CurTime() then return end
	N.Said[key] = CurTime() + (gap or SAY_GAP)
	Radio(base, o, N.Line(o, kind, subject, math.random))
end

local function Deed(side, o, kind)
	if N.Deed(o, kind) then Story(side, o.Name .. " is raised to " .. N.RankName(o) .. ".") end
	Changed()
end

-- Puts an officer at the head of Squad, when the side has one at home and room on the field.
local function TakeField(base, side, squad)
	if squad.NemId or squad.Captive or #squad.Members == 0 then return end
	local out, free = 0, {}
	for _, o in ipairs(side.Officers) do
		if IsValid(N.Field[o.Id]) then out = out + 1
		elseif (N.Away[o.Id] or 0) <= CurTime() then free[#free + 1] = o end
	end
	if out >= FIELD_MAX or #free == 0 then return end
	local at = math.random(#free)
	if free[at].Id == side.Chief and #free > 1 and math.random() > 0.35 then at = at % #free + 1 end -- the warlord goes out less
	local pick = free[at]
	local npc = IsValid(squad.Officer) and squad.Officer or squad.Members[1]
	if not IsValid(npc) or npc.TW_Nem then return end
	squad.NemId, npc.TW_Nem, N.Field[pick.Id] = pick.Id, pick.Id, npc
	local health = math.floor(npc:GetMaxHealth() * (1.6 + 0.25 * N.Rank(pick)))
	npc:SetMaxHealth(health)
	npc:SetHealth(health)
	npc:SetNW2String("TW_Nem", pick.Id)
	if pick.School == "combine" and npc:SkinCount() > 1 then npc:SetSkin(1) end
	if pick.Falls > 0 then Speak(base, pick, "returned") elseif pick.Id == side.Chief then Speak(base, pick, "arrive") end
	Changed()
end

local function KillerId(attacker)
	if not IsValid(attacker) then return nil end
	return attacker.TW_Nem or attacker.TW_Squad and attacker.TW_Squad.NemId
end

local function CauseOf(npc, attacker)
	if npc.WaterLevel and npc:WaterLevel() >= 1 then return "water" end
	if IsValid(attacker) then
		if attacker.TW_Squad and attacker.TW_Squad.Swarm then return "claws" end
		if not attacker:IsPlayer() and not attacker.TW_Squad then return "blast" end
	end
	return "bullet"
end

-- An officer cut down: wounded and carried off, or dead; the killer is remembered either way.
local function Fall(npc, attacker)
	local o, side, name, seat = N.Find(npc.TW_Nem)
	npc.TW_Nem = nil
	if not o then return end
	N.Field[o.Id] = nil
	local base = IsValid(npc.TW_Base) and npc.TW_Base or BaseNamed(name)
	local wasChief = side.Chief == o.Id
	local fate, scar = N.Fate(o, CauseOf(npc, attacker), math.random)
	local by, killer, killerSide = "unknown hands", nil, nil
	local killerBase = TW.TWOwner and IsValid(attacker) and TW.TWOwner(attacker) or nil
	if IsValid(attacker) and attacker:IsPlayer() then
		by = attacker:Nick()
		N.Grudge(o, "player:" .. by, 3)
	elseif IsValid(killerBase) then
		by = killerBase:GetFactionName()
		N.Grudge(o, by, 2)
		local id = KillerId(attacker)
		if id then killer, killerSide = N.Find(id) end
	end
	if killer then
		by = N.Title(killer)
		killer.Rival, o.Rival = o.Id, killer.Id
		Deed(killerSide, killer, "slew")
		if #killer.Trophies >= N.MAX_TROPHIES then table.remove(killer.Trophies, 1) end
		killer.Trophies[#killer.Trophies + 1] = o.Name
		Story(killerSide, killer.Name .. (fate == "dead" and " killed " or " cut down ") .. o.Name .. " of " .. name .. ".")
	end
	if wasChief then
		for _, other in ipairs(side.Officers) do if other ~= o and IsValid(killerBase) then N.Grudge(other, killerBase:GetFactionName(), 2) end end
		N.Headless[name] = CurTime() + (fate == "dead" and HEADLESS_FOR or HEADLESS_FOR / 2)
	end
	if fate == "dead" then
		table.remove(side.Officers, seat)
		side.Fallen[#side.Fallen + 1] = N.Title(o) .. ". Killed by " .. by .. "."
		while #side.Fallen > N.MAX_FALLEN do table.remove(side.Fallen, 1) end
		if wasChief then side.Chief = "" end
		Story(side, N.Title(o) .. " is dead, killed by " .. by .. ".")
		if TW.Notify then TW.Notify(N.Title(o) .. " of " .. name .. " has been killed by " .. by .. ".", Color(220, 180, 120)) end
	else
		N.Away[o.Id] = CurTime() + math.random(AWAY_MIN, AWAY_MAX)
		Deed(side, o, "wounded")
		Story(side, o.Name .. " was carried off after " .. by .. ". " .. scar)
	end
	Changed()
	if IsValid(base) and N.Apply then N.Apply(base) end
end

hook.Add("TW_NPCKilled", "TW_Nemesis", function(npc, attacker)
	if not Enabled:GetBool() or not IsValid(npc) then return end
	if npc.TW_Nem then return Fall(npc, attacker) end
	local id = KillerId(attacker)
	if not id then return end
	local o, side = N.Find(id)
	if o then Deed(side, o, attacker.TW_Nem and "own_kill" or "kill") end
end)

local function ChiefDeed(base, kind, text)
	if not (Enabled:GetBool() and IsValid(base)) then return end
	local side = N.State.Sides[base:GetFactionName()]
	local chief = side and Chief(side)
	if not chief then return end
	Deed(side, chief, kind)
	if text then Story(side, text) end
	return chief, side
end

local function PlaceName(thing)
	if not IsValid(thing) then return "the line" end
	local old = thing.GetPos and TW.Atlas and TW.Atlas.NameOf and TW.Atlas.NameOf(thing:GetPos())
	return old or thing.GetName and thing:GetName() or "the line"
end

hook.Add("TW_AssaultEnded", "TW_Nemesis", function(base, region, taken)
	if not IsValid(base) then return end
	local owner = IsValid(region) and region.GetOwnerBase and region:GetOwnerBase()
	if taken then
		ChiefDeed(base, "assault", base:GetFactionName() .. " took " .. PlaceName(region) .. ".")
	elseif IsValid(owner) and owner ~= base then
		ChiefDeed(owner, "repulsed", "Held " .. PlaceName(region) .. " against " .. base:GetFactionName() .. ".")
		local side = N.State.Sides[base:GetFactionName()]
		local chief = side and Chief(side)
		if chief then N.Grudge(chief, owner:GetFactionName(), 1) Changed() end
	end
end)

hook.Add("TW_PostFell", "TW_Nemesis", function(post, taker)
	if not (IsValid(taker) and post and IsValid(post.Owner)) then return end
	ChiefDeed(taker, "post", "Overran a " .. post.Owner:GetFactionName() .. " post.")
	local side = N.State.Sides[post.Owner:GetFactionName()]
	local chief = side and Chief(side)
	if chief then
		N.Grudge(chief, taker:GetFactionName(), 1)
		Story(side, "Lost a post to " .. taker:GetFactionName() .. ". " .. chief.Name .. " will not forget it.")
	end
end)

hook.Add("TW_UnitDied", "TW_Nemesis", function(_, killer)
	if killer and IsValid(killer.Base) then ChiefDeed(killer.Base, "wreck") end
end)

hook.Add("TW_ATKill", "TW_Nemesis", function(unit)
	local squads = TW.Infantry and TW.Infantry.Squads
	if not (Enabled:GetBool() and unit and unit.InfHitBy and squads) then return end
	for _, squad in ipairs(squads) do
		if squad.NemId and "s" .. tostring(squad.Id) == unit.InfHitBy then
			local o, side = N.Find(squad.NemId)
			if o then Deed(side, o, "wreck") Story(side, o.Name .. "'s squad burned out a vehicle.") end
			return
		end
	end
end)

hook.Add("TW_Told", "TW_Nemesis", function(kind, facts)
	if kind ~= "last_stand" or not facts then return end
	local chief = ChiefDeed(facts.Side, "stand")
	if chief then Speak(facts.Side, chief, "arrive") end
end)

hook.Add("TW_DayEnded", "TW_Nemesis", function(winner)
	local base = type(winner) == "string" and BaseNamed(winner) or winner
	if IsValid(base) then ChiefDeed(base, "day", base:GetFactionName() .. " won the day.") end
end)

hook.Add("TW_SquadSpawned", "TW_Nemesis", function(squad)
	if not (Enabled:GetBool() and IsValid(squad.Base)) or math.random() > 0.5 then return end
	local side = Roster(squad.Base)
	if side then TakeField(squad.Base, side, squad) end
end)

-- The pass ------------------------------------------------------------------------------------------------------------

local function Succession(base, side, name)
	if (N.Headless[name] or 0) > CurTime() and side.Chief == "" then return end -- nobody has taken the seat yet
	local chief, usurped = N.Chief(side.Officers, side.Chief)
	if not chief or chief.Id == side.Chief then return end
	local old = Chief(side)
	local first = #side.Story == 0
	side.Chief = chief.Id
	if usurped and old then
		old.Rival = chief.Id
		N.Grudge(old, name, 2)
		Story(side, chief.Name .. " has taken command from " .. old.Name .. ".")
	elseif first then
		Story(side, N.Title(chief) .. " holds command.")
	else
		Story(side, N.Title(chief) .. " takes command.")
	end
	if not first then
		Speak(base, chief, "rise")
		if TW.Notify then TW.Notify(N.Title(chief) .. " now commands " .. name .. ".", Color(220, 200, 150)) end
	end
end

local function Encounters(base, side)
	local humans = player.GetHumans()
	for _, o in ipairs(side.Officers) do
		local npc = N.Field[o.Id]
		if IsValid(npc) then
			local pos = npc:GetPos()
			for _, ply in ipairs(humans) do
				if o.Grudges["player:" .. ply:Nick()] and ply:Alive() and pos:DistToSqr(ply:GetPos()) < SEE_PLAYER then Speak(base, o, "player", ply:Nick()) end
			end
			local rival = o.Rival and N.Field[o.Rival]
			if IsValid(rival) and pos:DistToSqr(rival:GetPos()) < SEE_RIVAL then
				local other = N.Find(o.Rival)
				if other then Speak(base, o, "rival", other.Name, 300) end
			end
		end
	end
end

--- A declared offensive goes into the side's story and out over the radio.
function N.Marched(base, chief, foe)
	local side = N.State.Sides[base:GetFactionName()]
	if side then Story(side, N.Title(chief) .. " marched on " .. foe .. ".") end
	Speak(base, chief, "march", foe)
end

function N.Think()
	local bases = TW.ActiveBases()
	for id, npc in pairs(N.Field) do
		if not IsValid(npc) then N.Field[id] = nil Changed() end
	end
	local count = #bases
	if N.Bases ~= count then N.Bases, N.Dirty = count, true end
	for _, base in ipairs(bases) do
		if Enabled:GetBool() then
			local side, name = Roster(base)
			if side then
				Succession(base, side, name)
				for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
					if squad.Base == base then
						local before = squad.NemId
						if before and not IsValid(N.Field[before]) then squad.NemId = nil end
						TakeField(base, side, squad)
						if squad.NemId and squad.NemId ~= before then break end
					end
				end
				Encounters(base, side)
			end
		end
		if N.Apply then N.Apply(base) end
	end
	if N.Dirty then N.Dirty = nil if N.Send then N.Send() end end
	if CurTime() >= (N.NextSave or 0) then N.NextSave = CurTime() + SAVE_EVERY N.Save() end
end

timer.Create("TW_Nemesis", THINK, 0, function() if TW.CV.Enabled:GetBool() then N.Think() end end)
hook.Add("ShutDown", "TW_Nemesis", function() N.Save() end)
cvars.AddChangeCallback("tw_nemesis", function() N.Dirty = true end, "tw_nemesis")
