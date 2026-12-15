-- Campaign: the war carries over map sessions. data/tw_bases/campaign.json keeps a roster of sides (Name, Color, Days,
-- Wins, Losses) and the day count. A new war (sv_war_place.lua) brings back the most-played sides not already fighting,
-- with their name, colour and rank (Rank: 3 + half the win margin, Regular..Ace). A war's end, a map change or a
-- shutdown scores the day (Score: share of the map's worth x1000 + vehicles x20 + supply /10) for the side that was ahead. Pure parts are
-- tested; the save is untrusted input (Clean).
-- Player careers ride in the same roster: Players[SteamID64] = { Name, VK, SK, CK, Score } from kills on TW vehicles
-- (VK), soldiers (SK), contract targets (CK, sv_contract.lua) and spot assists (AK: a vehicle they spotted died to someone else, sv_escort.lua); Score earns a title (TITLES) and a kill on an enemy of the player's side pays that side a bounty
-- (Bounty: a quarter of a vehicle's price, SOLDIER_BOUNTY a soldier).

TW.Campaign = TW.Campaign or {}
local C = TW.Campaign
C.FILE, C.MAX_SIDES, C.MAX_COUNT, C.MAX_PLAYERS = "tw_bases/campaign.json", 16, 100000, 256
C.VEHICLE_SCORE, C.SOLDIER_BOUNTY, C.BOUNTY_SHARE, C.CONTRACT_SCORE, C.ASSIST_SCORE, C.OFFICER_BOUNTY = 5, 2, 0.25, 20, 2, 8
C.TITLES = { { 0, "Private" }, { 10, "Corporal" }, { 30, "Sergeant" }, { 75, "Lieutenant" }, { 150, "Captain" }, { 300, "Major" }, { 600, "Colonel" } }

--- A career's score from its kills.
function C.ScoreOf(p) return p.VK * C.VEHICLE_SCORE + p.SK + p.CK * C.CONTRACT_SCORE + (p.AK or 0) * C.ASSIST_SCORE end

local function Count(x) return type(x) == "number" and x == x and math.Clamp(math.floor(x), 0, C.MAX_COUNT) or 0 end
local function Unit01(x) return type(x) == "number" and x == x and math.Clamp(x, 0, 1) or 1 end

--- A sane roster from Data (a decoded save, or nil for a new one).
C.MAX_CONTRACTS = 5
local function Str(v, n) return type(v) == "string" and #v > 0 and #v <= n and v or nil end

function C.Clean(data)
	local out = { Day = 0, Sides = {}, Players = {}, Contracts = {} }
	if type(data) ~= "table" then return out end
	out.Day = Count(data.Day)
	for _, contract in ipairs(type(data.Contracts) == "table" and data.Contracts or {}) do
		if #out.Contracts >= C.MAX_CONTRACTS then break end
		if type(contract) == "table" and type(contract.Day) == "number" and Str(contract.Side, 32) and Str(contract.Target, 16) and Str(contract.By, 32) then
			out.Contracts[#out.Contracts + 1] = { Day = Count(contract.Day), Side = contract.Side, Target = contract.Target, By = contract.By, Reward = Count(contract.Reward) }
		end
	end
	local np = 0
	for sid, career in pairs(type(data.Players) == "table" and data.Players or {}) do
		if np >= C.MAX_PLAYERS then break end
		if type(sid) == "string" and #sid <= 24 and type(career) == "table" and type(career.Name) == "string" and #career.Name <= 32 then
			local rec = { Name = career.Name, VK = Count(career.VK), SK = Count(career.SK), CK = Count(career.CK), AK = Count(career.AK) }
			rec.Score = C.ScoreOf(rec)
			out.Players[sid] = rec
			np = np + 1
		end
	end
	for _, side in ipairs(type(data.Sides) == "table" and data.Sides or {}) do
		if #out.Sides >= C.MAX_SIDES then break end
		if type(side) == "table" and type(side.Name) == "string" and #side.Name > 0 and #side.Name <= 32 then
			local color = type(side.Color) == "table" and side.Color or {}
			out.Sides[#out.Sides + 1] = { Name = side.Name, Days = Count(side.Days), Wins = Count(side.Wins), Losses = Count(side.Losses),
				Color = { x = Unit01(color.x), y = Unit01(color.y), z = Unit01(color.z) }, Share = type(side.Share) == "number" and Unit01(side.Share) or nil }
		end
	end
	return out
end

--- Puts a completed contract ({Day, Side, Target, By, Reward}) first in Roster's history, keeping MAX_CONTRACTS.
function C.LogContract(roster, contract)
	local list = roster.Contracts or {}
	roster.Contracts = list
	table.insert(list, 1, contract)
	for i = #list, C.MAX_CONTRACTS + 1, -1 do list[i] = nil end
end

function C.Find(roster, name)
	for _, side in ipairs(roster.Sides) do if side.Name == name then return side end end
end

--- Territory: which places (Pts, {x, y}: sector cells) each returning side starts with, as {[index] = side index}. Side i
--- (home Homes[i], Shares[i] of the map last time) takes its nearest free places, in turns, up to its share; at
--- least half the map always starts open so every war is still fought for.
function C.StartZones(pts, homes, shares)
	local n, give, want, left = #pts, {}, {}, 0
	for i = 1, #homes do want[i] = math.floor((shares[i] or 0) * n + 0.5) left = left + want[i] end
	local cap = math.floor(n / 2)
	while left > cap do -- trim the largest claim first
		local big = 1
		for i = 2, #want do if want[i] > want[big] then big = i end end
		want[big], left = want[big] - 1, left - 1
	end
	local more = true
	while more do
		more = false
		for i, home in ipairs(homes) do
			if want[i] > 0 then
				local best, bestDist
				for z, pt in ipairs(pts) do
					local dist = (pt.x - home.x) ^ 2 + (pt.y - home.y) ^ 2
					if not give[z] and (not bestDist or dist < bestDist) then best, bestDist = z, dist end
				end
				if best then give[best], want[i], more = i, want[i] - 1, true end
			end
		end
	end
	return give
end

--- A side's difficulty from its record.
function C.Rank(side) return math.Clamp(3 + math.floor(((side.Wins or 0) - (side.Losses or 0)) / 2), 2, 4) end

local function Worth(base, share) return share * 1000 + base:GetUnitCount() * 20 + base:GetPoints() / 10 end
--- A base's share of the map's worth (sv_sectors.lua), 0..1.
local function MapShare(base) return TW.Sectors and TW.Sectors.Share(base) or 0 end

--- Scores a day among Bases (two or more): every side's record gets the day, the leader (or Winner, a round's) a
--- win, the rest a loss, and its share of the map (ShareOf(base), 0..1; default its share of the map's worth; blended
--- with the days before: territory). Returns the winner's name.
function C.Score(roster, bases, winner, shareOf)
	shareOf = shareOf or MapShare
	if #bases < 2 then return nil end
	local best, bestWorth = winner, -math.huge
	if not best then
		for _, base in ipairs(bases) do
			local worth = Worth(base, shareOf(base))
			if worth > bestWorth then best, bestWorth = base, worth end
		end
	end
	roster.Day = roster.Day + 1
	for _, base in ipairs(bases) do
		local name = base:GetFactionName()
		local side = C.Find(roster, name)
		if not side and #roster.Sides < C.MAX_SIDES then
			local color = base:GetFactionColor()
			side = { Name = name, Days = 0, Wins = 0, Losses = 0, Color = { x = color.x, y = color.y, z = color.z } }
			roster.Sides[#roster.Sides + 1] = side
		end
		if side then
			side.Days = side.Days + 1
			if base == best then side.Wins = side.Wins + 1 else side.Losses = side.Losses + 1 end
			local today = math.Clamp(shareOf(base), 0, 1)
			side.Share = side.Share and (side.Share + today) / 2 or today
		end
	end
	return best:GetFactionName()
end

--- The most-played side not in Active (a set of names), or nil.
function C.NextSide(roster, active)
	local best
	for _, side in ipairs(roster.Sides) do
		if not active[side.Name] and (not best or side.Days > best.Days) then best = side end
	end
	return best
end

--- Base config Cfg with returning side S's name, colour and rank.
function C.Cfg(side, cfg)
	cfg = cfg or {}
	cfg.Name = side.Name
	cfg.Color = Vector(side.Color.x, side.Color.y, side.Color.z)
	return cfg
end

function C.Title(score)
	local title = C.TITLES[1][2]
	for _, entry in ipairs(C.TITLES) do if score >= entry[1] then title = entry[2] end end
	return title
end

--- Puts a kill (Kind "v" vehicle, "s" soldier, "c" contract target) on player Sid's record. Returns the record and the new title when
--- this kill earned one.
function C.Credit(roster, sid, name, kind)
	local career = roster.Players[sid]
	if not career then career = { VK = 0, SK = 0, CK = 0, AK = 0, Score = 0 } roster.Players[sid] = career end
	career.Name = string.sub(tostring(name), 1, 32)
	local before = C.Title(career.Score)
	if kind == "v" then career.VK = career.VK + 1 elseif kind == "c" then career.CK = career.CK + 1 elseif kind == "a" then career.AK = (career.AK or 0) + 1 else career.SK = career.SK + 1 end
	career.Score = C.ScoreOf(career)
	local after = C.Title(career.Score)
	return career, after ~= before and after or nil
end

--- Score the next title needs above Score (0 at the top title).
function C.NextAt(score)
	for _, entry in ipairs(C.TITLES) do if score < entry[1] then return entry[1] end end
	return 0
end

--- Shows Ply's career (NW2 TW_Title, TW_Score, TW_NextAt) to every client; Rec defaults to their roster record.
function C.Badge(ply, rec)
	rec = rec or C.Load().Players[ply:SteamID64()]
	local score = rec and rec.Score or 0
	ply:SetNW2String("TW_Title", C.Title(score))
	ply:SetNW2Int("TW_Score", score)
	ply:SetNW2Int("TW_NextAt", C.NextAt(score))
end

C.STREAK = 3
--- Counts a vehicle kill in Ply's current life; every STREAK-th banks a free strike (sv_strike.lua PlayerCall). Returns
--- true when this kill banked one.
function C.Streak(ply)
	ply.TW_Streak = (ply.TW_Streak or 0) + 1
	local earned = ply.TW_Streak % C.STREAK == 0
	if earned then ply.TW_FreeStrikes = (ply.TW_FreeStrikes or 0) + 1 end
	if ply.SetNW2Int then ply:SetNW2Int("TW_Streak", ply.TW_Streak) ply:SetNW2Int("TW_Free", ply.TW_FreeStrikes or 0) end
	return earned
end

--- Ends Ply's streak (on death); banked strikes stay.
function C.EndStreak(ply)
	ply.TW_Streak = 0
	if ply.SetNW2Int then ply:SetNW2Int("TW_Streak", 0) end
end

-- This map day's record per SteamID64 ({Name, Kills, Score}), reported and cleared when the day is scored.
C.Today = C.Today or {}

--- The player who scored most in Today, or nil.
function C.Report(today)
	local best
	for _, record in pairs(today) do if not best or record.Score > best.Score then best = record end end
	return best
end

--- Puts a kill of Kind on Ply's career, badge and day. Returns the new title when this kill earned one.
function C.Award(ply, kind)
	local sid = ply:SteamID64()
	local rec, promo = C.Credit(C.Load(), sid, ply:Nick(), kind)
	C.Dirty = true
	local dayRec = C.Today[sid]
	if not dayRec then dayRec = { Kills = 0, Score = 0 } C.Today[sid] = dayRec end
	dayRec.Name = rec.Name
	if kind == "v" or kind == "s" then dayRec.Kills = dayRec.Kills + 1 end
	dayRec.Score = dayRec.Score + (kind == "v" and C.VEHICLE_SCORE or kind == "c" and C.CONTRACT_SCORE or kind == "a" and C.ASSIST_SCORE or 1)
	C.Badge(ply, rec)
	return promo
end

--- Tallies a vehicle death on the library entries (Kills on the killer's design, Losses on the victim's). Returns the
--- SteamID64 of the player whose enlisted design (sv_insert.lua tw_enlist) made the kill, if any.
function C.DesignTally(lib, victim, killer)
	local victimEntry = victim and victim.Entry and lib[victim.Entry.ID]
	if victimEntry then victimEntry.Losses = (victimEntry.Losses or 0) + 1 end
	local killerEntry = killer and killer.Entry and lib[killer.Entry.ID]
	if not killerEntry then return nil end
	killerEntry.Kills = (killerEntry.Kills or 0) + 1
	return killerEntry.EnlistedSID
end

--- Supply a side earns for a kill: a share of a vehicle's Price, or a soldier's flat bounty.
function C.Bounty(price) return price and math.floor(price * C.BOUNTY_SHARE) or C.SOLDIER_BOUNTY end

local RANK = { [2] = "Regulars", [3] = "Veterans", [4] = "Aces" }
--- "Campaign day N: Name (W-L, Aces), ..." for the sides on Roster.
function C.Summary(roster)
	local parts = {}
	for _, side in ipairs(roster.Sides) do parts[#parts + 1] = side.Name .. " (" .. side.Wins .. "-" .. side.Losses .. ", " .. RANK[C.Rank(side)] .. ")" end
	return "Campaign day " .. (roster.Day + 1) .. ": " .. table.concat(parts, ", ")
end

-- Rounds: a side holding DOMINANCE of the regions (sv_regions.lua; and at least 2) for ROUND_HOLD s wins the day (RoundStep "win");
-- ROUND_WARN s before, the map is told once ("warn"). Another side taking the grip, or nobody holding it, resets it.
C.DOMINANCE, C.ROUND_HOLD, C.ROUND_WARN = 0.75, 180, 60

--- The base holding DOMINANCE of Owners (each region's holder, or false for nobody), or nil.
function C.Dominant(owners)
	local n, count, best, bestCount = #owners, {}, nil, 0
	for _, owner in ipairs(owners) do
		if owner then
			count[owner] = (count[owner] or 0) + 1
			if count[owner] > bestCount then best, bestCount = owner, count[owner] end
		end
	end
	if bestCount >= 2 and bestCount >= n * C.DOMINANCE then return best end
end

--- The sides a day can be won among: every switched-on base, hand-placed or war-made, when two of them are enemies.
function C.Counted(bases)
	local sides = {}
	for _, base in ipairs(bases) do if base:GetBaseActive() then sides[#sides + 1] = base end end
	for i = 2, #sides do
		for j = 1, i - 1 do if TW.BasesHostile(sides[i], sides[j]) then return sides end end
	end
	return {}
end

--- The new day after a round's win: war-made bases end and start again; hand-placed ones come back where they stood, as
--- they were set up, with their armies, ground and supply fresh.
function C.NewDay(host)
	local made, old, placed = 0, {}, {}
	for _, base in ipairs(TW.ActiveBases()) do
		if base:GetWarMade() then made = made + 1
		else
			old[#old + 1] = base
			placed[#placed + 1] = { Pos = base:GetPos(), Yaw = base:GetAngles().y, Cfg = base:GetConfig() }
		end
	end
	if made > 0 then TW.War.End(host) else C.Scored = nil end -- War.End uses up the round's "already scored" mark
	for _, base in ipairs(old) do base:Remove() end
	if #old > 0 and TW.Fort and TW.Fort.Clear then TW.Fort.Clear() end
	timer.Simple(0, function() -- removed bases are gone only after this tick
		for _, rec in ipairs(placed) do TW.Persist.Restore(rec) end
		C.Round = {}
		if made > 0 and IsValid(host) then TW.War.Start(host, { sides = made + #placed }) end
	end)
end

function C.RoundStep(roundState, dom, dt)
	if dom ~= roundState.Dom then roundState.Dom, roundState.Hold, roundState.Warned = dom, 0, nil end
	if not dom then roundState.Hold = 0 return nil end
	roundState.Hold = roundState.Hold + dt
	if roundState.Hold >= C.ROUND_HOLD then roundState.Winner = dom return "win" end
	if not roundState.Warned and roundState.Hold >= C.ROUND_HOLD - C.ROUND_WARN then roundState.Warned = true return "warn" end
end

--- What TW Command shows: { Day, Sides = { { Name, Wins, Losses, Rank (word), Color }, ... } }, best record first.
function C.View(roster)
	local sides = {}
	for _, side in ipairs(roster.Sides) do
		sides[#sides + 1] = { Name = side.Name, Wins = side.Wins, Losses = side.Losses, Rank = RANK[C.Rank(side)], Color = side.Color, Share = math.floor((side.Share or 0) * 100 + 0.5) }
	end
	table.sort(sides, function(a, b) if a.Wins ~= b.Wins then return a.Wins > b.Wins end return a.Losses < b.Losses end)
	local players = {}
	for _, career in pairs(roster.Players or {}) do players[#players + 1] = { Name = career.Name, Score = career.Score, VK = career.VK, SK = career.SK, Title = C.Title(career.Score) } end
	table.sort(players, function(a, b) return a.Score > b.Score end)
	for i = #players, 6, -1 do players[i] = nil end
	return { Day = roster.Day, Sides = sides, Players = players, Contracts = roster.Contracts or {} }
end

-- Game side ----------------------------------------------------------------------------------------------------------

function C.Load()
	if C.Roster then return C.Roster end
	local raw = file and file.Read and file.Read(C.FILE, "DATA")
	local ok, data = pcall(function() return raw and #raw < 1e6 and util.JSONToTable(raw) or nil end)
	C.Roster = C.Clean(ok and data or nil)
	return C.Roster
end

function C.Save()
	if not C.Roster then return end
	file.CreateDir("tw_bases")
	file.Write(C.FILE, util.TableToJSON(C.Roster, true))
end

--- Config for the next war-made base: a returning side when one is free.
function C.NextCfg(cfg)
	local chosen = GetConVar("tw_factions")
	if chosen and chosen:GetString() ~= "" then return cfg end -- sides named with tw_factions win over the campaign's returning ones
	local active = {}
	for _, base in ipairs(TW.ActiveBases()) do active[base:GetFactionName()] = true end
	local side = C.NextSide(C.Load(), active)
	return side and C.Cfg(side, cfg) or cfg
end

--- Scores the running war's day once (War.End, map change, shutdown; Winner: a round's) and saves.
function C.EndDay(winner)
	if C.Scored then C.Scored = nil return end -- a round already scored this war
	local bases = {}
	for _, base in ipairs(TW.ActiveBases()) do if winner or base.GetWarMade and base:GetWarMade() then bases[#bases + 1] = base end end
	local roster = C.Load()
	winner = C.Score(roster, bases, winner)
	if not winner then return end
	C.Save()
	hook.Run("TW_DayEnded", winner)
	if TW.Notify then TW.Notify("Campaign day " .. roster.Day .. " goes to " .. winner .. ".", Color(255, 220, 90)) end
	local best = C.Report(C.Today)
	if best and TW.Notify then TW.Notify("Best soldier of the day: " .. best.Name .. " (" .. best.Kills .. " kills, +" .. best.Score .. ").", Color(255, 220, 90)) end
	for _, human in ipairs(TW.NotifyPlayer and player.GetHumans() or {}) do
		local dayRec = C.Today[human:SteamID64()]
		if dayRec then TW.NotifyPlayer(human, "Your day: " .. dayRec.Kills .. " kills, +" .. dayRec.Score .. " score.", Color(255, 220, 90)) end
	end
	C.Today = {}
end

--- Territory at war start: once the war's bases stand on laid cells (the first TW_SectorsStepped after), each returning
--- side takes the cells nearest its base up to the share of the map it held last time.
function C.GiveTerritory()
	local sectors = TW.Sectors
	if not (sectors and sectors.N > 0) then return end
	local bases, homes, shares, roster = {}, {}, {}, C.Load()
	for _, base in ipairs(TW.ActiveBases()) do
		local side = base.GetWarMade and base:GetWarMade() and C.Find(roster, base:GetFactionName())
		if side and (side.Share or 0) > 0 then
			local pos = base:GetPos()
			bases[#bases + 1], homes[#homes + 1], shares[#shares + 1] = base, { x = pos.x, y = pos.y }, side.Share
		end
	end
	if #bases == 0 then return end
	local pts = {}
	for i = 1, sectors.N do local x, y = sectors.Center(i) pts[i] = { x = x, y = y } end
	local got = false
	for i, si in pairs(C.StartZones(pts, homes, shares)) do
		if not sectors.Owner[i] then sectors.Owner[i], sectors.Prog[i], sectors.Taker[i] = bases[si], 0, false got = true end
	end
	if not got then return end
	sectors.Publish()
	for _, base in ipairs(bases) do
		local pct = math.floor(sectors.Share(base) * 100 + 0.5)
		if TW.Notify and pct > 0 then TW.Notify(base:GetFactionName() .. " holds on to its territory: it starts the day with " .. pct .. "% of the map.", base:GetFactionColor():ToColor()) end
	end
end
if hook and hook.Add then
	hook.Add("TW_SectorsStepped", "TW_Territory", function()
		if not (C.TerritoryDue and TW.Sectors and TW.Sectors.N > 0) then return end
		for _, base in ipairs(TW.ActiveBases()) do
			if base.GetWarMade and base:GetWarMade() then C.TerritoryDue = nil pcall(C.GiveTerritory) return end
		end
	end)
end

-- The round clock (5 s): on a win the day is scored at once, and 20 s later the war starts over around any player.
C.Round = C.Round or {}
local function RoundTick()
	local roundState = C.Round
	if roundState.Over or not (TW.CV.WarRounds and TW.CV.WarRounds:GetBool()) then return end
	if #C.Counted(TW.ActiveBases()) < 2 then C.Round = {} return end
	local owners = {}
	for _, region in ipairs(TW.Regions and TW.Regions.All() or {}) do local owner = region:GetOwnerBase() owners[#owners + 1] = IsValid(owner) and owner or false end
	local roundEvent = C.RoundStep(roundState, C.Dominant(owners), 5)
	if SetGlobal2Float then -- the HUD's round clock (cl_hud.lua): when the holder wins, and who; 0 when nobody holds
		SetGlobal2Float("TW_RoundAt", roundState.Dom and CurTime() + C.ROUND_HOLD - roundState.Hold or 0)
		SetGlobal2Entity("TW_RoundSide", roundState.Dom or NULL)
	end
	if roundEvent == "warn" and TW.Notify then
		TW.Notify(roundState.Dom:GetFactionName() .. " holds the map: it wins the day in " .. C.ROUND_WARN .. " s unless its ground is taken back.", Color(255, 200, 60))
	elseif roundEvent == "win" then
		roundState.Over = true
		if SetGlobal2Float then SetGlobal2Float("TW_RoundAt", 0) end
		C.EndDay(roundState.Winner)
		C.Scored = true
		if TW.Notify then TW.Notify(roundState.Winner:GetFactionName() .. " wins the day! The next day begins in 20 s.", Color(255, 220, 90)) end
		timer.Simple(20, function() C.NewDay(player.GetHumans()[1]) end)
	end
end
timer.Create("TW_CampaignRound", 5, 0, function() if TW.CV.Enabled:GetBool() then RoundTick(CurTime()) end end)

--- A player's kill on TW (Victim: the killed unit's base; Price: a vehicle's, nil for a soldier; Officer: a squad's officer).
--- A side's player killing their own side or an ally earns nothing; an unaligned player's kills all count.
function C.OnKill(ply, victim, price, officer)
	if not (IsValid(ply) and ply:IsPlayer()) then return end
	local mine = TW.PlayerBase and TW.PlayerBase(ply)
	local hostile = IsValid(mine) and IsValid(victim) and TW.BasesHostile(mine, victim)
	if IsValid(mine) and IsValid(victim) and not hostile then return end
	local promo = C.Award(ply, price and "v" or "s")
	local note
	if hostile then
		local bounty = officer and C.OFFICER_BOUNTY or C.Bounty(price)
		mine:SetPoints(mine:GetPoints() + bounty)
		if price then note = "+" .. bounty .. " supply for " .. mine:GetFactionName() .. "."
		elseif officer then note = "Officer down: the squad falls back. +" .. bounty .. " supply for " .. mine:GetFactionName() .. "." end
	end
	if price and C.Streak(ply) then note = (note and note .. " " or "") .. "Kill streak " .. ply.TW_Streak .. ": your next strike is free." end
	if promo then note = (note and note .. " " or "") .. "Promoted to " .. promo .. "!" end
	if note and TW.NotifyPlayer then TW.NotifyPlayer(ply, note, Color(255, 220, 90)) end
end

if hook and hook.Add then
	hook.Add("ShutDown", "TW_Campaign", function() pcall(C.EndDay) if C.Dirty then pcall(C.Save) end end)
	hook.Add("PlayerInitialSpawn", "TW_Career", function(ply) C.Badge(ply) end)
	hook.Add("PlayerDeath", "TW_Streak", function(ply) C.EndStreak(ply) end)
	hook.Add("TW_UnitDied", "TW_Career", function(u, killerUnit)
		local lib = TW.Vehicles and TW.Vehicles.Library
		local sid = lib and C.DesignTally(lib, u, killerUnit)
		local designer = sid and player and player.GetBySteamID64(sid)
		if IsValid(designer) then -- a copy of their design scored: a design assist, unless it killed their own side
			local side = TW.PlayerBase and TW.PlayerBase(designer)
			if not (IsValid(side) and IsValid(u.Base) and not TW.BasesHostile(side, u.Base)) then
				local promo = C.Award(designer, "a")
				local entry = killerUnit.Entry
				if TW.NotifyPlayer then
					TW.NotifyPlayer(designer, "Your design " .. tostring(entry.Name) .. " scored a kill (" .. (TW.Vehicles.Library[entry.ID].Kills or 1) .. " total): +" .. C.ASSIST_SCORE
						.. (promo and (". Promoted to " .. promo .. "!") or "."), Color(255, 220, 90))
				end
			end
		end
		local ply = u.LastPly
		local killer = IsValid(ply) and u.LastBy == "p" .. ply:UserID() and ply or nil
		if killer then C.OnKill(ply, u.Base, u.Price or 100) end
		local spotter = u.SpotBy -- spotted (sv_escort.lua tw_spot) and still marked: an assist unless the spotter killed it
		if IsValid(spotter) and spotter ~= killer and (u.SpotUntil or 0) > CurTime() then
			local mine = TW.PlayerBase and TW.PlayerBase(spotter)
			if IsValid(mine) and IsValid(u.Base) and TW.BasesHostile(mine, u.Base) then
				local promo = C.Award(spotter, "a")
				if TW.NotifyPlayer then TW.NotifyPlayer(spotter, "Spot assist: +" .. C.ASSIST_SCORE .. (promo and (". Promoted to " .. promo .. "!") or "."), Color(255, 220, 90)) end
			end
		end
	end)
	hook.Add("TW_NPCKilled", "TW_Career", function(npc, attacker, inflictor)
		local ply = TW.DamageCredit and TW.DamageCredit(attacker, inflictor)
		if ply then C.OnKill(ply, TW.TWOwner and TW.TWOwner(npc), nil, npc.TW_Officer) end
	end)
end
if timer and timer.Create then timer.Create("TW_CampaignSave", 120, 0, function() if C.Dirty then C.Dirty = nil C.Save() end end) end
if concommand and concommand.Add then
	concommand.Add("tw_campaign_reset", function(ply)
		if not TW.Allowed(ply, "destructive") then return end
		C.Roster = C.Clean(nil)
		C.Save()
		if TW.Notify then TW.Notify("The campaign starts over at day 1.", Color(255, 220, 90)) end
	end, nil, "Forget the campaign: sides, records and the day count start over.")
end
