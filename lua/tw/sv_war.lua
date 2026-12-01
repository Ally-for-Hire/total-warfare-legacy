-- The player-facing war flow: one-click "start a war" (the ground is sv_war_place.lua; names and colours), a war asked
-- for before navigation is ready, ending it, the auto-difficulty director and the welcome notice. The problem list with
-- its fix buttons is sv_problems.lua. Pure decisions live in sv_netcheck.lua (tested);
-- this file does the GMod calls. Every function is safe to call with a bad argument and never throws into the game.

TW.War = TW.War or {}
local War = TW.War
local NC = TW.NetCheck

local Pending = {}   -- [player] = { Args, Until }: a war requested before navigation finished
local PENDING_TIMEOUT = 90

local function Say(ply, text, bad)
	if IsValid(ply) and TW.NotifyPlayer then TW.NotifyPlayer(ply, text, bad and Color(255, 110, 90) or Color(130, 230, 140)) end
end
War.Say = Say

local function Names(items)
	local names = {}
	for _, base in ipairs(items) do names[#names + 1] = base:GetFactionName() end
	return table.concat(names, " vs ")
end

--- Why a war cannot be fought on this server at all, in the problem list's own words (War.Facts, NC.Diagnose), or nil:
--- no vehicle mod, or one that cannot drive, and no infantry to fight instead. Bases could still be placed, and nothing would ever come.
local BLOCKING = { no_vehicle_mod = true, old_vehicle_mod = true }
function War.Blocked(facts)
	if facts.InfantryOn and TW.Providers.Available("soldier") then return nil end -- our own soldiers can fight alone
	for _, p in ipairs(TW.NetCheck.Diagnose(facts)) do
		if BLOCKING[p.Id] then return p.Text end
	end
end

--- Start (or extend) a war around Ply. Safe to call repeatedly; the caller has already checked permission and rate.
War.BATTLE_CHEST = 2500 -- a full treasury (sv_commander.lua MAX_POINTS)
-- An event battle: both armies in mass (Gov.Mass) and paid for up front, so they deploy at once instead of trickling
-- in on income.
local function BeginBattle(ply)
	TW.Battle = true
	local all = TW.ActiveBases()
	for _, base in ipairs(all) do base:SetPoints(War.BATTLE_CHEST) end
	if TW.Notify then TW.Notify("The Battle of " .. game.GetMap() .. ": " .. Names(all), Color(255, 220, 90)) end
	Say(ply, "The battle is set: both armies deploy in full. Hold C and open TW Command to join a side; tw_battlecam follows the fight.", false)
end

function War.Start(ply, args, fromPending)
	if not IsValid(ply) then return end
	local blocked = War.Facts and War.Blocked(War.Facts())
	if blocked then return Say(ply, blocked, true) end
	local add = args.add == true
	local have = #TW.ActiveBases()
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

	local stale = TW.Nav and TW.Nav.Stale and TW.Nav.Stale()
	local navOk = TW.Nav and TW.Nav.Ready and not stale
	if not navOk and not fromPending then
		Pending[ply] = { Args = args, Until = CurTime() + PENDING_TIMEOUT }
		if TW.Nav and not TW.JobRunning("nav_build") then TW.Nav.Build(stale) end
		return Say(ply, "Getting the map ready for driving. Your war starts by itself the moment that is done.", false)
	end

	if battle then TW.Battle = true end -- before placing, so the armies are sized as a battle's from the first plan
	local made, err = War.Place(ply, need, add, navOk, args.here ~= true)
	if not made then
		if battle then TW.Battle = nil end
		return Say(ply, err, true)
	end

	if TW.Campaign and not add then TW.Campaign.TerritoryDue = true end -- returning sides get their ground back once the cells are laid
	local all = TW.ActiveBases()
	if battle then
		BeginBattle(ply)
		return made
	end
	if TW.Notify then TW.Notify("War started: " .. Names(all), Color(255, 220, 90)) end
	local camp = TW.Campaign and TW.Campaign.Load()
	if camp and #camp.Sides > 0 and TW.Notify then TW.Notify(TW.Campaign.Summary(camp), Color(255, 220, 90)) end
	Say(ply, "War started: " .. Names(all) .. ". Hold C and open TW Command to join a side.", false)
	return made
end

hook.Add("TW_NavReady", "TW_WarPending", function()
	for ply, pending in pairs(Pending) do
		Pending[ply] = nil
		if IsValid(ply) and TW.CanEdit(ply) then War.Start(ply, pending.Args, true) end
	end
end)

timer.Create("TW_WarPending", 3, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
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

--- Ends the war: removes the bases it placed (War.Tag) with their units (their ground goes back to nobody). Hand-placed bases stay;
--- All removes every base.
function War.End(ply, all)
	local n, kept = 0, 0
	TW.Battle = nil
	if TW.Campaign then pcall(TW.Campaign.EndDay) end -- the day goes on the campaign record before the bases go
	for _, base in ipairs(TW.ActiveBases()) do
		if all or (base.GetWarMade and base:GetWarMade()) then base:Remove() n = n + 1 else kept = kept + 1 end
	end
	if kept == 0 and TW.Fort and TW.Fort.Clear then TW.Fort.Clear() end -- no side left: the map's cover, mines and posts go too
	local text = n > 0 and ("War ended: " .. n .. " bases and all their units were removed.") or "There was no war to end."
	if kept > 0 then text = text .. " " .. kept .. " hand-placed base(s) kept (tw_war_end all removes every base)." end
	Say(ply, text, n == 0)
end

concommand.Add("tw_war_start", function(ply, _, args)
	local host = IsValid(ply) and ply or player.GetHumans()[1]
	if not IsValid(host) or not TW.Allowed(ply, "edit") then return end
	if args[1] == "one" then return War.Start(host, { add = true, here = true }) end -- one army near the host, to take the map alone
	War.Start(host, { sides = 2, battle = args[1] == "battle" })
end, nil, "Start a war: two armies equidistant from the map's centre on an axis the war picks, same as the menu's Start war. 'tw_war_start battle' starts an event battle: tw_battle_mass times the armies, deployed at once. 'tw_war_start one' places one army near you that takes the map alone (add more with the menu's Add side).")

concommand.Add("tw_war_end", function(ply, _, args)
	local all = args[1] == "all"
	if not TW.Allowed(ply, all and "debug" or "destructive") then return end
	War.End(ply, all)
end, nil, "End the current war: the bases it placed and their units are removed; hand-placed bases stay. 'tw_war_end all' (host/superadmin) removes every base.")

--- The side that needs a hand most: fewest vehicles, then least supply and ground.
function War.WeakestBase()
	local best, bestScore
	for _, base in ipairs(TW.ActiveBases()) do
		local score = base:GetUnitCount() * 100 + base:GetPoints() / 10 + (TW.Sectors and TW.Sectors.Share(base) or 0) * 300
		if not best or score < bestScore then best, bestScore = base, score end
	end
	return best
end

-- Auto difficulty and the comeback --------------------------------------------------------------------------------------

--- A side's comeback multiplier (NC.Comeback) from its lead over the director's window; announced when it starts or
--- stops rallying (well behind) or overreaching (far ahead), so players see why it suddenly fields more.
local function Comeback(base, pbState, lead)
	local m = NC.Comeback(lead, TW.CV.Comeback and TW.CV.Comeback:GetFloat() or 1)
	local mood = m > 1.05 and "rally" or (m < 0.97 and "upkeep" or nil)
	pbState.Comeback = m
	if mood ~= pbState.ComebackState then
		pbState.ComebackState = mood
		if TW.Notify then
			local name = base:GetFactionName()
			if mood == "rally" then TW.Notify(name .. " is rallying: reinforcements pour in (+" .. math.floor((m - 1) * 100 + 0.5) .. "% income).", Color(255, 200, 90))
			elseif mood == "upkeep" then TW.Notify(name .. " is stretched thin: holding so much costs it supplies.", Color(200, 200, 255)) end
		end
	end
end

timer.Create("TW_WarDirector", 30, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	local now = CurTime()
	local bases = TW.ActiveBases()
	if #bases < 2 then
		for _, base in ipairs(bases) do if base.TWState then base.TWState.Comeback, base.TWState.ComebackState = 1, nil end end
		return
	end
	local sectors = TW.Sectors
	for _, base in ipairs(bases) do
		-- Territory (sv_sectors.lua): its share of the worth any side holds.
		local held, total = 0, 0
		if sectors and sectors.Total > 0 then held, total = sectors.Held(base), sectors.HeldAll() end
		local pbState = base.TWState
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
				print(string.format("[TW] auto difficulty: %s %d -> %d (lead %.2f)", base:GetFactionName(), cur, new, lead))
			end
		end
	end
end)

-- Welcome ------------------------------------------------------------------------------------------------------------------

hook.Add("PlayerInitialSpawn", "TW_Welcome", function(ply)
	timer.Simple(12, function()
		if not IsValid(ply) or #TW.ActiveBases() < 2 then return end
		TW.NotifyPlayer(ply, "A war is running on this map. Hold C and open TW Command to pick a side, or just watch; on a side, press middle mouse at an enemy to spot it, or at the ground to send your escort there (tw_spot_key). tw_battlecam follows the hottest fight.", Color(255, 220, 90))
	end)
end)

-- Field tips: a player on a side gets the next tip every TIP_EVERY s, each once, in order (what to try next).
War.TIP_EVERY = 240
War.TIPS = {
	"Middle mouse at an enemy vehicle spots it for your whole side (tw_spot).",
	"Ask for an infantry escort (tw_request_escort); they ride on your vehicle when you drive off.",
	"Call a friendly AI vehicle to fight beside you (tw_request_armor).",
	"Bury anti-tank mines where you aim (tw_mine); kills by your mines are yours.",
	"Walk up to a wreck to salvage it for supply; your infantry do it too.",
	"Stay near friendly infantry: they patch up and rearm your vehicle once a minute, and you on foot.",
	"Enlist your own vehicle (tw_enlist): bases build copies of your design and you score for its kills.",
	"Dead? tw_battlecam follows the hottest fight on the map.",
	"Keep moving near enemy infantry: a vehicle standing still gets a satchel charge planted on it (get out and press Use on it to tear it off); plant your own with tw_satchel.",
	"Enemy officers wear a warm tint: kill one to break his squad and mark his side's forces nearby; walk up to the last men to take them prisoner.",
}
function War.Tip(i) return War.TIPS[i] end

local function TipTick()
	if #TW.ActiveBases() < 2 then return end
	for _, ply in ipairs(player.GetHumans()) do
		if IsValid(TW.PlayerBase(ply)) then
			local i = (ply.TW_TipN or 0) + 1
			local tip = War.Tip(i)
			if tip then ply.TW_TipN = i TW.NotifyPlayer(ply, "Tip: " .. tip, Color(170, 210, 255)) end
		end
	end
end
timer.Create("TW_WarTips", War.TIP_EVERY, 0, function() if TW.CV.Enabled:GetBool() then TipTick(CurTime()) end end)

if not War.Place and include then include("tw/sv_war_place.lua") end -- hot reload: placement and the problem list load with the war
if not War.RunFix and include then include("tw/sv_problems.lua") end
if not TW.Sectors and include then include("tw/sv_sectors.lua") end -- hot reload: the territory the war's lead reads
if not TW.Regions and include then include("tw/sv_regions.lua") end -- hot reload: the places the generals fight over
