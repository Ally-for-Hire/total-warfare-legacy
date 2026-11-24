-- Campaign: the war carries over map sessions. data/pb_bases/campaign.json keeps a roster of sides (Name, Color, Days,
-- Wins, Losses) and the day count. A new war (sv_war_place.lua) brings back the most-played sides not already fighting,
-- with their name, colour and rank (Rank: 3 + half the win margin, Regular..Ace). A war's end, a map change or a
-- shutdown scores the day (Score: zones x100 + vehicles x20 + supply /10) for the side that was ahead. Pure parts are
-- tested; the save is untrusted input (Clean).
-- Player careers ride in the same roster: Players[SteamID64] = { Name, VK, SK, CK, Score } from kills on PB vehicles
-- (VK), soldiers (SK), contract targets (CK, sv_contract.lua) and spot assists (AK: a vehicle they spotted died to someone else, sv_escort.lua); Score earns a title (TITLES) and a kill on an enemy of the player's side pays that side a bounty
-- (Bounty: a quarter of a vehicle's price, SOLDIER_BOUNTY a soldier).

PB.Campaign = PB.Campaign or {}
local C = PB.Campaign
C.FILE, C.MAX_SIDES, C.MAX_COUNT, C.MAX_PLAYERS = "pb_bases/campaign.json", 16, 100000, 256
C.VEHICLE_SCORE, C.SOLDIER_BOUNTY, C.BOUNTY_SHARE, C.CONTRACT_SCORE, C.ASSIST_SCORE, C.OFFICER_BOUNTY = 5, 5, 0.25, 20, 2, 25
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
	for _, e in ipairs(type(data.Contracts) == "table" and data.Contracts or {}) do
		if #out.Contracts >= C.MAX_CONTRACTS then break end
		if type(e) == "table" and type(e.Day) == "number" and Str(e.Side, 32) and Str(e.Target, 16) and Str(e.By, 32) then
			out.Contracts[#out.Contracts + 1] = { Day = Count(e.Day), Side = e.Side, Target = e.Target, By = e.By, Reward = Count(e.Reward) }
		end
	end
	local np = 0
	for sid, p in pairs(type(data.Players) == "table" and data.Players or {}) do
		if np >= C.MAX_PLAYERS then break end
		if type(sid) == "string" and #sid <= 24 and type(p) == "table" and type(p.Name) == "string" and #p.Name <= 32 then
			local rec = { Name = p.Name, VK = Count(p.VK), SK = Count(p.SK), CK = Count(p.CK), AK = Count(p.AK) }
			rec.Score = C.ScoreOf(rec)
			out.Players[sid] = rec
			np = np + 1
		end
	end
	for _, s in ipairs(type(data.Sides) == "table" and data.Sides or {}) do
		if #out.Sides >= C.MAX_SIDES then break end
		if type(s) == "table" and type(s.Name) == "string" and #s.Name > 0 and #s.Name <= 32 then
			local c = type(s.Color) == "table" and s.Color or {}
			out.Sides[#out.Sides + 1] = { Name = s.Name, Days = Count(s.Days), Wins = Count(s.Wins), Losses = Count(s.Losses),
				Color = { x = Unit01(c.x), y = Unit01(c.y), z = Unit01(c.z) }, Share = type(s.Share) == "number" and Unit01(s.Share) or nil }
		end
	end
	return out
end

--- Puts a completed contract ({Day, Side, Target, By, Reward}) first in Roster's history, keeping MAX_CONTRACTS.
function C.LogContract(roster, e)
	local list = roster.Contracts or {}
	roster.Contracts = list
	table.insert(list, 1, e)
	for i = #list, C.MAX_CONTRACTS + 1, -1 do list[i] = nil end
end

function C.Find(roster, name)
	for _, s in ipairs(roster.Sides) do if s.Name == name then return s end end
end

--- Territory: which zones (Pts, {x, y}) each returning side starts with, as {[zone index] = side index}. Side i
--- (home Homes[i], Shares[i] of the map last time) takes its nearest free zones, in turns, up to its share; at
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
		for i, h in ipairs(homes) do
			if want[i] > 0 then
				local best, bd
				for z, p in ipairs(pts) do
					local d = (p.x - h.x) ^ 2 + (p.y - h.y) ^ 2
					if not give[z] and (not bd or d < bd) then best, bd = z, d end
				end
				if best then give[best], want[i], more = i, want[i] - 1, true end
			end
		end
	end
	return give
end

--- A side's difficulty from its record.
function C.Rank(s) return math.Clamp(3 + math.floor(((s.Wins or 0) - (s.Losses or 0)) / 2), 2, 4) end

local function Worth(b) return b:GetZonesHeld() * 100 + b:GetUnitCount() * 20 + b:GetPoints() / 10 end

--- Scores a day among Bases (two or more): every side's record gets the day, the leader (or Winner, a round's) a
--- win, the rest a loss, and its Share of the map's Total zones (blended with the days before: territory). Returns
--- the winner's name.
function C.Score(roster, bases, winner, total)
	if #bases < 2 then return nil end
	local best, bw = winner, -math.huge
	if not best then
		for _, b in ipairs(bases) do
			local w = Worth(b)
			if w > bw then best, bw = b, w end
		end
	end
	roster.Day = roster.Day + 1
	local held = 0
	for _, b in ipairs(bases) do held = held + b:GetZonesHeld() end
	total = math.max(total or held, held, 1)
	for _, b in ipairs(bases) do
		local name = b:GetFactionName()
		local s = C.Find(roster, name)
		if not s and #roster.Sides < C.MAX_SIDES then
			local c = b:GetFactionColor()
			s = { Name = name, Days = 0, Wins = 0, Losses = 0, Color = { x = c.x, y = c.y, z = c.z } }
			roster.Sides[#roster.Sides + 1] = s
		end
		if s then
			s.Days = s.Days + 1
			if b == best then s.Wins = s.Wins + 1 else s.Losses = s.Losses + 1 end
			local today = b:GetZonesHeld() / total
			s.Share = s.Share and (s.Share + today) / 2 or today
		end
	end
	return best:GetFactionName()
end

--- The most-played side not in Active (a set of names), or nil.
function C.NextSide(roster, active)
	local best
	for _, s in ipairs(roster.Sides) do
		if not active[s.Name] and (not best or s.Days > best.Days) then best = s end
	end
	return best
end

--- Base config Cfg with returning side S's name, colour and rank.
function C.Cfg(s, cfg)
	cfg = cfg or {}
	cfg.Name, cfg.Difficulty = s.Name, C.Rank(s)
	cfg.Color = Vector(s.Color.x, s.Color.y, s.Color.z)
	return cfg
end

function C.Title(score)
	local t = C.TITLES[1][2]
	for _, e in ipairs(C.TITLES) do if score >= e[1] then t = e[2] end end
	return t
end

--- Puts a kill (Kind "v" vehicle, "s" soldier, "c" contract target) on player Sid's record. Returns the record and the new title when
--- this kill earned one.
function C.Credit(roster, sid, name, kind)
	local p = roster.Players[sid]
	if not p then p = { VK = 0, SK = 0, CK = 0, AK = 0, Score = 0 } roster.Players[sid] = p end
	p.Name = string.sub(tostring(name), 1, 32)
	local before = C.Title(p.Score)
	if kind == "v" then p.VK = p.VK + 1 elseif kind == "c" then p.CK = p.CK + 1 elseif kind == "a" then p.AK = (p.AK or 0) + 1 else p.SK = p.SK + 1 end
	p.Score = C.ScoreOf(p)
	local after = C.Title(p.Score)
	return p, after ~= before and after or nil
end

--- Score the next title needs above Score (0 at the top title).
function C.NextAt(score)
	for _, e in ipairs(C.TITLES) do if score < e[1] then return e[1] end end
	return 0
end

--- Shows Ply's career (NW2 PB_Title, PB_Score, PB_NextAt) to every client; Rec defaults to their roster record.
function C.Badge(ply, rec)
	rec = rec or C.Load().Players[ply:SteamID64()]
	local score = rec and rec.Score or 0
	ply:SetNW2String("PB_Title", C.Title(score))
	ply:SetNW2Int("PB_Score", score)
	ply:SetNW2Int("PB_NextAt", C.NextAt(score))
end

C.STREAK = 3
--- Counts a vehicle kill in Ply's current life; every STREAK-th banks a free strike (sv_strike.lua PlayerCall). Returns
--- true when this kill banked one.
function C.Streak(ply)
	ply.PB_Streak = (ply.PB_Streak or 0) + 1
	local earned = ply.PB_Streak % C.STREAK == 0
	if earned then ply.PB_FreeStrikes = (ply.PB_FreeStrikes or 0) + 1 end
	if ply.SetNW2Int then ply:SetNW2Int("PB_Streak", ply.PB_Streak) ply:SetNW2Int("PB_Free", ply.PB_FreeStrikes or 0) end
	return earned
end

--- Ends Ply's streak (on death); banked strikes stay.
function C.EndStreak(ply)
	ply.PB_Streak = 0
	if ply.SetNW2Int then ply:SetNW2Int("PB_Streak", 0) end
end

-- This map day's record per SteamID64 ({Name, Kills, Score}), reported and cleared when the day is scored.
C.Today = C.Today or {}

--- The player who scored most in Today, or nil.
function C.Report(today)
	local best
	for _, t in pairs(today) do if not best or t.Score > best.Score then best = t end end
	return best
end

--- Puts a kill of Kind on Ply's career, badge and day. Returns the new title when this kill earned one.
function C.Award(ply, kind)
	local sid = ply:SteamID64()
	local rec, promo = C.Credit(C.Load(), sid, ply:Nick(), kind)
	C.Dirty = true
	local t = C.Today[sid]
	if not t then t = { Kills = 0, Score = 0 } C.Today[sid] = t end
	t.Name = rec.Name
	if kind == "v" or kind == "s" then t.Kills = t.Kills + 1 end
	t.Score = t.Score + (kind == "v" and C.VEHICLE_SCORE or kind == "c" and C.CONTRACT_SCORE or kind == "a" and C.ASSIST_SCORE or 1)
	C.Badge(ply, rec)
	return promo
end

--- Tallies a vehicle death on the library entries (Kills on the killer's design, Losses on the victim's). Returns the
--- SteamID64 of the player whose enlisted design (sv_insert.lua pb_enlist) made the kill, if any.
function C.DesignTally(lib, victim, killer)
	local ve = victim and victim.Entry and lib[victim.Entry.ID]
	if ve then ve.Losses = (ve.Losses or 0) + 1 end
	local ke = killer and killer.Entry and lib[killer.Entry.ID]
	if not ke then return nil end
	ke.Kills = (ke.Kills or 0) + 1
	return ke.EnlistedSID
end

--- Supply a side earns for a kill: a share of a vehicle's Price, or a soldier's flat bounty.
function C.Bounty(price) return price and math.floor(price * C.BOUNTY_SHARE) or C.SOLDIER_BOUNTY end

local RANK = { [2] = "Regulars", [3] = "Veterans", [4] = "Aces" }
--- "Campaign day N: Name (W-L, Aces), ..." for the sides on Roster.
function C.Summary(roster)
	local t = {}
	for _, s in ipairs(roster.Sides) do t[#t + 1] = s.Name .. " (" .. s.Wins .. "-" .. s.Losses .. ", " .. RANK[C.Rank(s)] .. ")" end
	return "Campaign day " .. (roster.Day + 1) .. ": " .. table.concat(t, ", ")
end

-- Rounds: a side holding DOMINANCE of the zones (and at least 2) for ROUND_HOLD s wins the day (RoundStep "win");
-- ROUND_WARN s before, the map is told once ("warn"). Another side taking the grip, or nobody holding it, resets it.
C.DOMINANCE, C.ROUND_HOLD, C.ROUND_WARN = 0.75, 180, 60

--- The base holding DOMINANCE of Owners (each zone's owner base, or false for neutral), or nil.
function C.Dominant(owners)
	local n, count, best, bc = #owners, {}, nil, 0
	for _, o in ipairs(owners) do
		if o then
			count[o] = (count[o] or 0) + 1
			if count[o] > bc then best, bc = o, count[o] end
		end
	end
	if bc >= 2 and bc >= n * C.DOMINANCE then return best end
end

function C.RoundStep(st, dom, dt)
	if dom ~= st.Dom then st.Dom, st.Hold, st.Warned = dom, 0, nil end
	if not dom then st.Hold = 0 return nil end
	st.Hold = st.Hold + dt
	if st.Hold >= C.ROUND_HOLD then st.Winner = dom return "win" end
	if not st.Warned and st.Hold >= C.ROUND_HOLD - C.ROUND_WARN then st.Warned = true return "warn" end
end

--- What PB Command shows: { Day, Sides = { { Name, Wins, Losses, Rank (word), Color }, ... } }, best record first.
function C.View(roster)
	local sides = {}
	for _, s in ipairs(roster.Sides) do
		sides[#sides + 1] = { Name = s.Name, Wins = s.Wins, Losses = s.Losses, Rank = RANK[C.Rank(s)], Color = s.Color, Share = math.floor((s.Share or 0) * 100 + 0.5) }
	end
	table.sort(sides, function(a, b) if a.Wins ~= b.Wins then return a.Wins > b.Wins end return a.Losses < b.Losses end)
	local players = {}
	for _, p in pairs(roster.Players or {}) do players[#players + 1] = { Name = p.Name, Score = p.Score, VK = p.VK, SK = p.SK, Title = C.Title(p.Score) } end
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
	file.CreateDir("pb_bases")
	file.Write(C.FILE, util.TableToJSON(C.Roster, true))
end

--- Config for the next war-made base: a returning side when one is free.
function C.NextCfg(cfg)
	local active = {}
	for _, b in ipairs(PB.ActiveBases()) do active[b:GetFactionName()] = true end
	local s = C.NextSide(C.Load(), active)
	return s and C.Cfg(s, cfg) or cfg
end

--- Scores the running war's day once (War.End, map change, shutdown; Winner: a round's) and saves.
function C.EndDay(winner)
	if C.Scored then C.Scored = nil return end -- a round already scored this war
	local bases = {}
	for _, b in ipairs(PB.ActiveBases()) do if b.GetWarMade and b:GetWarMade() then bases[#bases + 1] = b end end
	local roster = C.Load()
	winner = C.Score(roster, bases, winner, #PB.Zones.All())
	if not winner then return end
	C.Save()
	if PB.Notify then PB.Notify("Campaign day " .. roster.Day .. " goes to " .. winner .. ".", Color(255, 220, 90)) end
	local best = C.Report(C.Today)
	if best and PB.Notify then PB.Notify("Best soldier of the day: " .. best.Name .. " (" .. best.Kills .. " kills, +" .. best.Score .. ").", Color(255, 220, 90)) end
	for _, p in ipairs(PB.NotifyPlayer and player.GetHumans() or {}) do
		local t = C.Today[p:SteamID64()]
		if t then PB.NotifyPlayer(p, "Your day: " .. t.Kills .. " kills, +" .. t.Score .. " score.", Color(255, 220, 90)) end
	end
	C.Today = {}
end

--- Territory at war start: once a new war's zones exist (PB_ZonesChanged after War.Place), each returning side
--- takes the zones nearest its base up to the share of the map it held last time.
function C.GiveTerritory()
	C.TerritoryDue = nil
	local bases, homes, shares, roster = {}, {}, {}, C.Load()
	for _, b in ipairs(PB.ActiveBases()) do
		local s = b.GetWarMade and b:GetWarMade() and C.Find(roster, b:GetFactionName())
		if s and (s.Share or 0) > 0 then
			local p = b:GetPos()
			bases[#bases + 1], homes[#homes + 1], shares[#shares + 1] = b, { x = p.x, y = p.y }, s.Share
		end
	end
	local zones, pts = PB.Zones.All(), {}
	for i, z in ipairs(zones) do local p = z:GetPos() pts[i] = { x = p.x, y = p.y } end
	local got = {}
	for zi, si in pairs(C.StartZones(pts, homes, shares)) do
		local z, b = zones[zi], bases[si]
		if IsValid(z) and not IsValid(z:GetOwnerBase()) then
			z:SetOwnerBase(b) z:SetCapBase(b) z:SetProgress(1)
			got[b] = (got[b] or 0) + 1
		end
	end
	for b, n in pairs(got) do
		if PB.Notify then PB.Notify(b:GetFactionName() .. " holds on to its territory: it starts the day with " .. n .. " zone" .. (n > 1 and "s" or "") .. ".", b:GetFactionColor():ToColor()) end
	end
end
if hook and hook.Add then
	hook.Add("PB_ZonesChanged", "PB_Territory", function()
		if C.TerritoryDue and #PB.Zones.All() > 0 then timer.Simple(0, function() pcall(C.GiveTerritory) end) end
	end)
end

-- The round clock (5 s): on a win the day is scored at once, and 20 s later the war starts over around any player.
C.Round = C.Round or {}
local function RoundTick()
	local st = C.Round
	if st.Over or not (PB.CV.WarRounds and PB.CV.WarRounds:GetBool()) then return end
	local war = 0
	for _, b in ipairs(PB.ActiveBases()) do if b.GetWarMade and b:GetWarMade() then war = war + 1 end end
	if war < 2 then C.Round = {} return end
	local owners = {}
	for _, z in ipairs(PB.Zones.All()) do local o = z:GetOwnerBase() owners[#owners + 1] = IsValid(o) and o or false end
	local ev = C.RoundStep(st, C.Dominant(owners), 5)
	if SetGlobal2Float then -- the HUD's round clock (cl_hud.lua): when the holder wins, and who; 0 when nobody holds
		SetGlobal2Float("PB_RoundAt", st.Dom and CurTime() + C.ROUND_HOLD - st.Hold or 0)
		SetGlobal2Entity("PB_RoundSide", st.Dom or NULL)
	end
	if ev == "warn" and PB.Notify then
		PB.Notify(st.Dom:GetFactionName() .. " holds the map: it wins the day in " .. C.ROUND_WARN .. " s unless its zones are taken back.", Color(255, 200, 60))
	elseif ev == "win" then
		st.Over = true
		if SetGlobal2Float then SetGlobal2Float("PB_RoundAt", 0) end
		C.EndDay(st.Winner)
		C.Scored = true
		if PB.Notify then PB.Notify(st.Winner:GetFactionName() .. " wins the day! The next day begins in 20 s.", Color(255, 220, 90)) end
		timer.Simple(20, function()
			local host = player.GetHumans()[1]
			if PB.War and PB.War.End then PB.War.End(host) end
			C.Round = {}
			if IsValid(host) and PB.War.Start then PB.War.Start(host, { sides = war }) end
		end)
	end
end
if PB.Sched and PB.Sched.Every then PB.Sched.Every("campaign_round", 5, RoundTick) end

--- A player's kill on PB (Victim: the killed unit's base; Price: a vehicle's, nil for a soldier; Officer: a squad's officer).
--- A side's player killing their own side or an ally earns nothing; an unaligned player's kills all count.
function C.OnKill(ply, victim, price, officer)
	if not (IsValid(ply) and ply:IsPlayer()) then return end
	local mine = PB.PlayerBase and PB.PlayerBase(ply)
	local hostile = IsValid(mine) and IsValid(victim) and PB.BasesHostile(mine, victim)
	if IsValid(mine) and IsValid(victim) and not hostile then return end
	local promo = C.Award(ply, price and "v" or "s")
	local note
	if hostile then
		local b = officer and C.OFFICER_BOUNTY or C.Bounty(price)
		mine:SetPoints(mine:GetPoints() + b)
		if price then note = "+" .. b .. " supply for " .. mine:GetFactionName() .. "."
		elseif officer then note = "Officer down: the squad falls back. +" .. b .. " supply for " .. mine:GetFactionName() .. "." end
	end
	if price and C.Streak(ply) then note = (note and note .. " " or "") .. "Kill streak " .. ply.PB_Streak .. ": your next strike is free." end
	if promo then note = (note and note .. " " or "") .. "Promoted to " .. promo .. "!" end
	if note and PB.NotifyPlayer then PB.NotifyPlayer(ply, note, Color(255, 220, 90)) end
end

if hook and hook.Add then
	hook.Add("ShutDown", "PB_Campaign", function() pcall(C.EndDay) if C.Dirty then pcall(C.Save) end end)
	hook.Add("PlayerInitialSpawn", "PB_Career", function(ply) C.Badge(ply) end)
	hook.Add("PlayerDeath", "PB_Streak", function(ply) C.EndStreak(ply) end)
	hook.Add("PB_UnitDied", "PB_Career", function(u, killerUnit)
		local lib = PB.Vehicles and PB.Vehicles.Library
		local sid = lib and C.DesignTally(lib, u, killerUnit)
		local designer = sid and player and player.GetBySteamID64(sid)
		if IsValid(designer) then -- a copy of their design scored: a design assist, unless it killed their own side
			local side = PB.PlayerBase and PB.PlayerBase(designer)
			if not (IsValid(side) and IsValid(u.Base) and not PB.BasesHostile(side, u.Base)) then
				local promo = C.Award(designer, "a")
				local e = killerUnit.Entry
				if PB.NotifyPlayer then
					PB.NotifyPlayer(designer, "Your design " .. tostring(e.Name) .. " scored a kill (" .. (PB.Vehicles.Library[e.ID].Kills or 1) .. " total): +" .. C.ASSIST_SCORE
						.. (promo and (". Promoted to " .. promo .. "!") or "."), Color(255, 220, 90))
				end
			end
		end
		local p = u.LastPly
		local killer = IsValid(p) and u.LastBy == "p" .. p:UserID() and p or nil
		if killer then C.OnKill(p, u.Base, u.Price or 100) end
		local spotter = u.SpotBy -- spotted (sv_escort.lua pb_spot) and still marked: an assist unless the spotter killed it
		if IsValid(spotter) and spotter ~= killer and (u.SpotUntil or 0) > CurTime() then
			local mine = PB.PlayerBase and PB.PlayerBase(spotter)
			if IsValid(mine) and IsValid(u.Base) and PB.BasesHostile(mine, u.Base) then
				local promo = C.Award(spotter, "a")
				if PB.NotifyPlayer then PB.NotifyPlayer(spotter, "Spot assist: +" .. C.ASSIST_SCORE .. (promo and (". Promoted to " .. promo .. "!") or "."), Color(255, 220, 90)) end
			end
		end
	end)
	hook.Add("PB_NPCKilled", "PB_Career", function(npc, attacker, inflictor)
		local ply = PB.DamageCredit and PB.DamageCredit(attacker, inflictor)
		if ply then C.OnKill(ply, PB.PBOwner and PB.PBOwner(npc), nil, npc.PB_Officer) end
	end)
end
if timer and timer.Create then timer.Create("PB_CampaignSave", 120, 0, function() if C.Dirty then C.Dirty = nil C.Save() end end) end
if concommand and concommand.Add then
	concommand.Add("pb_campaign_reset", function(ply)
		if not PB.Allowed(ply, "destructive") then return end
		C.Roster = C.Clean(nil)
		C.Save()
		if PB.Notify then PB.Notify("The campaign starts over at day 1.", Color(255, 220, 90)) end
	end, nil, "Forget the campaign: sides, records and the day count start over.")
end
