-- Contracts: every EVERY s each side with players on it is offered the enemy's most valuable live vehicle (Pick). Its
-- players hear about it, their HUD and war map mark it (NW2 vector "PB_Contract" on each of them, refreshed every 2 s;
-- zero when there is none), and its death pays the side Reward (half its price, whoever killed it); a player of the
-- side who killed it gets a contract on their career (sv_campaign.lua, kind "c"). With no vehicle to offer, the
-- officer of the enemy's biggest squad (sv_infantry.lua) is the target, worth OFFICER_PRICE.

PB.Contract = PB.Contract or {}
local Ct = PB.Contract
Ct.EVERY, Ct.SHARE = 240, 0.5
Ct.Of = Ct.Of or setmetatable({}, { __mode = "k" }) -- side base -> target unit
local NONE = Vector(0, 0, 0)

--- The enemy vehicle Base's players are offered: the most valuable live, activated one of a hostile side, or nil.
function Ct.Pick(base, units)
	local best
	for _, u in ipairs(units) do
		if u.Alive and u.Activated and u.Base ~= base and PB.BasesHostile(base, u.Base) and (not best or (u.Price or 0) > (best.Price or 0)) then best = u end
	end
	return best
end

function Ct.Reward(u) return math.floor((u.Price or 100) * Ct.SHARE) end

Ct.OFFICER_PRICE = 100
--- Refreshes an officer target's Alive and Pos from its NPC (a prisoner, whose squad surrendered, is no target).
local function Live(t)
	if t.Npc then
		local sq = IsValid(t.Npc) and t.Npc.PB_Squad
		t.Alive = IsValid(t.Npc) and t.Npc:Health() > 0 and not (sq and sq.Captive)
		if t.Alive then t.Pos = t.Npc:GetPos() end
	end
	return t
end
Ct.Live = Live

--- An officer target for Base: the officer of the biggest live hostile squad, wrapped as {Npc, Base, Price, Role}, or nil.
function Ct.PickOfficer(base, squads)
	local best
	for _, sq in ipairs(squads) do
		local o = sq.Officer
		if IsValid(o) and o.PB_Officer and not sq.Captive and sq.Base ~= base and IsValid(sq.Base) and PB.BasesHostile(base, sq.Base)
			and (not best or #sq.Members > #best.Members) then best = sq end
	end
	return best and Live({ Npc = best.Officer, Base = best.Base, Price = Ct.OFFICER_PRICE, Role = "officer" })
end

local function Offer(now)
	for _, b in ipairs(PB.ActiveBases()) do
		local ps = PB.SidePlayers(b)
		local cur = Ct.Of[b]
		if #ps > 0 and not (cur and Live(cur).Alive) then
			local u = Ct.Pick(b, PB.Units.List) or Ct.PickOfficer(b, PB.Infantry and PB.Infantry.Squads or {})
			Ct.Of[b] = u
			if u then
				local name = u.Npc and "squad officer" or tostring(u.Entry and u.Entry.Name or "a vehicle")
				local owner = IsValid(u.Base) and u.Base:GetFactionName() or "the enemy"
				for _, p in ipairs(ps) do PB.NotifyPlayer(p, "Contract: destroy " .. owner .. "'s " .. name .. " for " .. Ct.Reward(u) .. " supply. It is marked on your HUD and war map.", Color(255, 200, 60)) end
			end
		elseif #ps == 0 then Ct.Of[b] = nil end
	end
end

local function Mark()
	for _, p in ipairs(player.GetHumans()) do
		local b = PB.PlayerBase(p)
		local u = b and Ct.Of[b]
		p:SetNW2Vector("PB_Contract", u and Live(u).Alive and u.Pos or NONE)
	end
end

if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("contract_offer", 15, function(now) if now >= (Ct.NextAt or 0) then Ct.NextAt = now + Ct.EVERY Offer(now) end end)
	PB.Sched.Every("contract_mark", 2, Mark)
end

--- Pays Base's completed contract on target T; P is the player who killed it, if any.
local function Complete(b, t, p)
	Ct.Of[b] = nil
	local reward = Ct.Reward(t)
	b:SetPoints(b:GetPoints() + reward)
	local byPly = IsValid(p) and PB.PlayerBase(p) == b
	if byPly and PB.Campaign then
		local promo = PB.Campaign.Award(p, "c")
		if promo and PB.NotifyPlayer then PB.NotifyPlayer(p, "Promoted to " .. promo .. "!", Color(255, 220, 90)) end
	end
	local who = byPly and p:Nick() or b:GetFactionName()
	if PB.Campaign then
		local roster = PB.Campaign.Load()
		PB.Campaign.LogContract(roster, { Day = roster.Day + 1, Side = string.sub(b:GetFactionName(), 1, 32), Target = string.sub(t.Role or "vehicle", 1, 16),
			By = string.sub(who, 1, 32), Reward = reward })
		PB.Campaign.Dirty = true
	end
	PB.NotifySide(b, "Contract complete (" .. who .. "): +" .. reward .. " supply.", Color(255, 200, 60))
	Ct.NextAt = math.min(Ct.NextAt or 0, CurTime() + 30) -- the next contract comes soon after
end

--- An officer target's death pays its contract, unless it died a prisoner (its squad had surrendered).
function Ct.NPCKilled(npc, attacker, inflictor)
	local sq = npc.PB_Squad
	if sq and sq.Captive then return end
	for b, t in pairs(Ct.Of) do
		if t.Npc == npc and IsValid(b) then Complete(b, t, PB.DamageCredit and PB.DamageCredit(attacker, inflictor)) end
	end
end

if hook and hook.Add then
	hook.Add("PB_UnitDied", "PB_Contract", function(u)
		for b, t in pairs(Ct.Of) do
			if t == u and IsValid(b) then
				local p = u.LastPly
				Complete(b, u, IsValid(p) and u.LastBy == "p" .. p:UserID() and p or nil)
			end
		end
	end)
	hook.Add("PB_NPCKilled", "PB_Contract", function(...) Ct.NPCKilled(...) end)
end
