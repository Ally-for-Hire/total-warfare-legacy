-- The player-facing war flow: one-click "start a war" (the ground is sv_war_place.lua; names and colours), a war asked
-- for before navigation is ready, ending it, the auto-difficulty director and the welcome notice. The problem list with
-- its fix buttons is sv_problems.lua. Pure decisions live in sv_netcheck.lua (tested);
-- this file does the GMod calls. Every function is safe to call with a bad argument and never throws into the game.

PB.War = PB.War or {}
local War = PB.War
local NC = PB.NetCheck

local Pending = {}   -- [player] = { Args, Until }: a war requested before navigation finished
local PENDING_TIMEOUT = 90

local function Say(ply, text, bad)
	if IsValid(ply) and PB.NotifyPlayer then PB.NotifyPlayer(ply, text, bad and Color(255, 110, 90) or Color(130, 230, 140)) end
end
War.Say = Say

local function Names(items)
	local names = {}
	for _, base in ipairs(items) do names[#names + 1] = base:GetFactionName() end
	return table.concat(names, " vs ")
end

--- Why a war cannot be fought on this server at all, in the problem list's own words (War.Facts, NC.Diagnose), or nil:
--- no ACF-3, or one without the All-In-One controller. Bases could still be placed, and no vehicle would ever come.
local BLOCKING = { no_acf = true, old_acf = true }
function War.Blocked(facts)
	for _, p in ipairs(PB.NetCheck.Diagnose(facts)) do
		if BLOCKING[p.Id] then return p.Text end
	end
end

--- Start (or extend) a war around Ply. Safe to call repeatedly; the caller has already checked permission and rate.
War.BATTLE_CHEST = 2500 -- a full treasury (sv_commander.lua MAX_POINTS)
-- An event battle: both armies in mass (Gov.Mass) and paid for up front, so they deploy at once instead of trickling
-- in on income.
local function BeginBattle(ply)
	PB.Battle = true
	local all = PB.ActiveBases()
	for _, base in ipairs(all) do base:SetPoints(War.BATTLE_CHEST) end
	if PB.Notify then PB.Notify("The Battle of " .. game.GetMap() .. ": " .. Names(all), Color(255, 220, 90)) end
	Say(ply, "The battle is set: both armies deploy in full. Hold C and open PB Command to join a side; pb_battlecam follows the fight.", false)
end

function War.Start(ply, args, fromPending)
	if not IsValid(ply) then return end
	local blocked = War.Facts and War.Blocked(War.Facts())
	if blocked then return Say(ply, blocked, true) end
	local add = args.add == true
	local have = #PB.ActiveBases()
	local sides = NC.Int(args.sides, 2, 4, 2)
	local need = add and 1 or math.max(sides - have, 0)

	if have + math.max(need, 0) > NC.MaxBases then
		return Say(ply, "That is the most armies this map can hold (" .. NC.MaxBases .. "). Use End war to start over.", true)
	end
	local battle = NC.BattleStart(args.battle == true, add, need)
	if need == 0 then
		if battle then return BeginBattle(ply) end
		return Say(ply, "A war is already running. Press Join to pick a side, or Add another side.", false)
	end

	local stale = PB.Nav and PB.Nav.Stale and PB.Nav.Stale()
	local navOk = PB.Nav and PB.Nav.Ready and not stale
	if not navOk and not fromPending then
		Pending[ply] = { Args = args, Until = CurTime() + PENDING_TIMEOUT }
		if PB.Nav and not PB.JobRunning("nav_build") then PB.Nav.Build(stale) end
		return Say(ply, "Getting the map ready for driving. Your war starts by itself the moment that is done.", false)
	end

	if battle then PB.Battle = true end -- before placing, so the armies are sized as a battle's from the first plan
	local made, err = War.Place(ply, need, add, navOk, args.here ~= true)
	if not made then
		if battle then PB.Battle = nil end
		return Say(ply, err, true)
	end

	if PB.Campaign and not add then PB.Campaign.TerritoryDue = true end -- returning sides get their ground back once zones exist
	local all = PB.ActiveBases()
	if battle then
		BeginBattle(ply)
		return made
	end
	if PB.Notify then PB.Notify("War started: " .. Names(all), Color(255, 220, 90)) end
	local camp = PB.Campaign and PB.Campaign.Load()
	if camp and #camp.Sides > 0 and PB.Notify then PB.Notify(PB.Campaign.Summary(camp), Color(255, 220, 90)) end
	Say(ply, "War started: " .. Names(all) .. ". Hold C and open PB Command to join a side.", false)
	return made
end

hook.Add("PB_NavReady", "PB_WarPending", function()
	for ply, pending in pairs(Pending) do
		Pending[ply] = nil
		if IsValid(ply) and PB.CanEdit(ply) then War.Start(ply, pending.Args, true) end
	end
end)

timer.Create("PB_WarPending", 3, 0, function()
	if not PB.CV.Enabled:GetBool() then return end
	local now = CurTime()
	for ply, pending in pairs(Pending) do
		if not IsValid(ply) then Pending[ply] = nil
		elseif now > pending.Until then
			Pending[ply] = nil
			Say(ply, "Navigation took too long, so the war starts with simpler placement.", true)
			War.Start(ply, pending.Args, true)
		end
	end
end)

--- Ends the war: removes the bases it placed (War.Tag) with their units, and the auto zones. Hand-placed bases stay;
--- All removes every base.
function War.End(ply, all)
	local n, kept = 0, 0
	PB.Battle = nil
	if PB.Campaign then pcall(PB.Campaign.EndDay) end -- the day goes on the campaign record before the bases go
	for _, base in ipairs(PB.ActiveBases()) do
		if all or (base.GetWarMade and base:GetWarMade()) then base:Remove() n = n + 1 else kept = kept + 1 end
	end
	PB.Zones.ClearAuto()
	if hook and hook.Run then hook.Run("PB_ZonesChanged") end
	local text = n > 0 and ("War ended: " .. n .. " bases and all their units were removed.") or "There was no war to end."
	if kept > 0 then text = text .. " " .. kept .. " hand-placed base(s) kept (pb_war_end all removes every base)." end
	Say(ply, text, n == 0)
end

concommand.Add("pb_war_start", function(ply, _, args)
	local host = IsValid(ply) and ply or player.GetHumans()[1]
	if not IsValid(host) or not PB.Allowed(ply, "edit") then return end
	War.Start(host, { sides = 2, battle = args[1] == "battle" })
end, nil, "Start a war: two armies equidistant from the map's centre on an axis the war picks, same as the menu's Start war. 'pb_war_start battle' starts an event battle: pb_battle_mass times the armies, deployed at once.")

concommand.Add("pb_war_end", function(ply, _, args)
	local all = args[1] == "all"
	if not PB.Allowed(ply, all and "debug" or "destructive") then return end
	War.End(ply, all)
end, nil, "End the current war: the bases it placed, their units and the auto zones are removed; hand-placed bases stay. 'pb_war_end all' (host/superadmin) removes every base.")

--- The side that needs a hand most: fewest vehicles, then least supply.
function War.WeakestBase()
	local best, bestScore
	for _, base in ipairs(PB.ActiveBases()) do
		local score = base:GetUnitCount() * 100 + base:GetPoints() / 10 + base:GetZonesHeld() * 50
		if not best or score < bestScore then best, bestScore = base, score end
	end
	return best
end

-- Auto difficulty and the comeback --------------------------------------------------------------------------------------

--- A side's comeback multiplier (NC.Comeback) from its lead over the director's window; announced when it starts or
--- stops rallying (well behind) or overreaching (far ahead), so players see why it suddenly fields more.
local function Comeback(base, pbState, lead)
	local m = NC.Comeback(lead, PB.CV.Comeback and PB.CV.Comeback:GetFloat() or 1)
	local mood = m > 1.05 and "rally" or (m < 0.97 and "upkeep" or nil)
	pbState.Comeback = m
	if mood ~= pbState.ComebackState then
		pbState.ComebackState = mood
		if PB.Notify then
			local name = base:GetFactionName()
			if mood == "rally" then PB.Notify(name .. " is rallying: reinforcements pour in (+" .. math.floor((m - 1) * 100 + 0.5) .. "% income).", Color(255, 200, 90))
			elseif mood == "upkeep" then PB.Notify(name .. " is stretched thin: holding so much costs it supplies.", Color(200, 200, 255)) end
		end
	end
end

-- A zone spawned before the Hot network var existed (hot reload) has no SetHot.
local function MarkHot(z, on) if IsValid(z) and z.SetHot then z:SetHot(on) end end

--- Names the next hot zone (NC.PickHot: not the last, not a base's home zone) for Last s and announces it.
local function NewHot(now, last, bases)
	local zones, pts, homes, prev = PB.Zones.All(), {}, {}, nil
	for i, z in ipairs(zones) do
		local pos = z:GetPos()
		pts[i] = { x = pos.x, y = pos.y }
		if z == War.Hot then prev = i end
	end
	for i, base in ipairs(bases) do local pos = base:GetPos() homes[i] = { x = pos.x, y = pos.y } end
	local i = NC.PickHot(pts, homes, prev, math.random)
	MarkHot(War.Hot, false)
	War.Hot, War.HotUntil = i and zones[i] or nil, now + last
	MarkHot(War.Hot, true)
	hook.Run("PB_HotZone", War.Hot)
	if War.Hot then
		local name = War.Hot.GetZoneName and War.Hot:GetZoneName() or "A zone"
		print(string.format("[PB] hot zone: %s for %d s", name, last))
		if PB.Notify then PB.Notify(name .. " is the hot zone: whoever holds it may field one more vehicle.", Color(255, 150, 60)) end
	end
end

timer.Create("PB_WarDirector", 30, 0, function()
	if not PB.CV.Enabled:GetBool() then return end
	local now = CurTime()
	local bases = PB.ActiveBases()
	local hotFor = PB.CV.HotZone and PB.CV.HotZone:GetFloat() or 0
	if #bases < 2 or hotFor <= 0 then
		MarkHot(War.Hot, false)
		if War.Hot then hook.Run("PB_HotZone", nil) end
		War.Hot = nil
	elseif not IsValid(War.Hot) or now >= (War.HotUntil or 0) then NewHot(now, hotFor, bases) end
	if #bases < 2 then
		for _, base in ipairs(bases) do if base.PBState then base.PBState.Comeback, base.PBState.ComebackState = 1, nil end end
		return
	end
	local zoneTotal = #PB.Zones.All()
	local sectors = PB.Sectors
	for _, base in ipairs(bases) do
		-- Territory (sv_sectors.lua): its share of the cells any side holds; zones until there are cells.
		local held, total = base:GetZonesHeld(), zoneTotal
		if sectors and sectors.Total > 0 then held, total = sectors.Held(base), sectors.HeldAll() end
		local pbState = base.PBState
		if pbState and base:GetBaseActive() and pbState.Stats then
			pbState.Dir = pbState.Dir or { K0 = pbState.Stats.Kills, L0 = pbState.Stats.Lost }
			local dir = pbState.Dir
			local lead = NC.Lead(pbState.Stats.Kills - dir.K0, pbState.Stats.Lost - dir.L0, held, total, #bases)
			Comeback(base, pbState, lead)
		end
		if pbState and pbState.AutoDiff ~= false and base:GetBaseActive() and pbState.Stats then
			local dir = pbState.Dir
			local lead = NC.Lead(pbState.Stats.Kills - dir.K0, pbState.Stats.Lost - dir.L0, held, total, #bases)
			local cur = base:GetDifficulty()
			local new = NC.AdaptDifficulty(dir, cur, lead, now)
			if new ~= cur then
				base:SetDifficulty(new)
				dir.K0, dir.L0 = pbState.Stats.Kills, pbState.Stats.Lost
				pbState.DiffNote = (new > cur) and "sharpened to keep the war close" or "eased to keep the war close"
				print(string.format("[PB] auto difficulty: %s %d -> %d (lead %.2f)", base:GetFactionName(), cur, new, lead))
			end
		end
	end
end)

-- Welcome ------------------------------------------------------------------------------------------------------------------

hook.Add("PlayerInitialSpawn", "PB_Welcome", function(ply)
	timer.Simple(12, function()
		if not IsValid(ply) or #PB.ActiveBases() < 2 then return end
		PB.NotifyPlayer(ply, "A war is running on this map. Hold C and open PB Command to pick a side, or just watch; on a side, press middle mouse at an enemy to spot it, or at the ground to send your escort there (pb_spot_key). pb_battlecam follows the hottest fight.", Color(255, 220, 90))
	end)
end)

-- Field tips: a player on a side gets the next tip every TIP_EVERY s, each once, in order (what to try next).
War.TIP_EVERY = 240
War.TIPS = {
	"Middle mouse at an enemy vehicle spots it for your whole side (pb_spot).",
	"Ask for an infantry escort (pb_request_escort); they ride on your vehicle when you drive off.",
	"Call a friendly AI vehicle to fight beside you (pb_request_armor).",
	"Bury anti-tank mines where you aim (pb_mine); kills by your mines are yours.",
	"Walk up to a wreck to salvage it for supply; your infantry do it too.",
	"Stay near friendly infantry: they patch up and rearm your vehicle once a minute, and you on foot.",
	"Enlist your own ACF vehicle (pb_enlist): bases build copies of your design and you score for its kills.",
	"Dead? pb_battlecam follows the hottest fight on the map.",
	"Keep moving near enemy infantry: a vehicle standing still gets a satchel charge planted on it (get out and press Use on it to tear it off); plant your own with pb_satchel.",
	"Enemy officers wear a warm tint: kill one to break his squad and mark his side's forces nearby; walk up to the last men to take them prisoner.",
}
function War.Tip(i) return War.TIPS[i] end

local function TipTick()
	if #PB.ActiveBases() < 2 then return end
	for _, ply in ipairs(player.GetHumans()) do
		if IsValid(PB.PlayerBase(ply)) then
			local i = (ply.PB_TipN or 0) + 1
			local tip = War.Tip(i)
			if tip then ply.PB_TipN = i PB.NotifyPlayer(ply, "Tip: " .. tip, Color(170, 210, 255)) end
		end
	end
end
timer.Create("PB_WarTips", War.TIP_EVERY, 0, function() if PB.CV.Enabled:GetBool() then TipTick(CurTime()) end end)

if not War.Place and include then include("pb/sv_war_place.lua") end -- hot reload: placement and the problem list load with the war
if not War.RunFix and include then include("pb/sv_problems.lua") end
if not PB.Sectors and include then include("pb/sv_sectors.lua") end -- hot reload: the territory the war's lead reads
