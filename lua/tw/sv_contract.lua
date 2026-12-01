-- Contracts: every EVERY s each side with players on it is offered the enemy's most valuable live vehicle (Pick). Its
-- players hear about it, their HUD and war map mark it (NW2 vector "TW_Contract" on each of them, refreshed every 2 s;
-- zero when there is none), and its death pays the side Reward (half its price, whoever killed it); a player of the
-- side who killed it gets a contract on their career (sv_campaign.lua, kind "c"). With no vehicle to offer, the
-- officer of the enemy's biggest squad (sv_infantry.lua) is the target, worth OFFICER_PRICE.

TW.Contract = TW.Contract or {}
local Ct = TW.Contract
Ct.EVERY, Ct.SHARE = 240, 0.5
Ct.Of = Ct.Of or setmetatable({}, { __mode = "k" }) -- side base -> target unit
local NONE = Vector(0, 0, 0)

--- The enemy vehicle Base's players are offered: the most valuable live, activated one of a hostile side, or nil.
function Ct.Pick(base, units)
	local best
	for _, u in ipairs(units) do
		if u.Alive and u.Activated and u.Base ~= base and TW.BasesHostile(base, u.Base) and (not best or (u.Price or 0) > (best.Price or 0)) then best = u end
	end
	return best
end

function Ct.Reward(u) return math.floor((u.Price or 100) * Ct.SHARE) end

Ct.OFFICER_PRICE = 100
--- Refreshes an officer target's Alive and Pos from its NPC (a prisoner, whose squad surrendered, is no target).
local function Live(t)
	if t.Npc then
		local sq = IsValid(t.Npc) and t.Npc.TW_Squad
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
		local officer = sq.Officer
		if IsValid(officer) and officer.TW_Officer and not sq.Captive and sq.Base ~= base and IsValid(sq.Base) and TW.BasesHostile(base, sq.Base)
			and (not best or #sq.Members > #best.Members) then best = sq end
	end
	return best and Live({ Npc = best.Officer, Base = best.Base, Price = Ct.OFFICER_PRICE, Role = "officer" })
end

local function Offer(now)
	for _, base in ipairs(TW.ActiveBases()) do
		local players = TW.SidePlayers(base)
		local current = Ct.Of[base]
		if #players > 0 and not (current and Live(current).Alive) then
			local target = Ct.Pick(base, TW.Units.List) or Ct.PickOfficer(base, TW.Infantry and TW.Infantry.Squads or {})
			Ct.Of[base] = target
			if target then
				local name = target.Npc and "squad officer" or tostring(target.Entry and target.Entry.Name or "a vehicle")
				local owner = IsValid(target.Base) and target.Base:GetFactionName() or "the enemy"
				for _, ply in ipairs(players) do TW.NotifyPlayer(ply, "Contract: destroy " .. owner .. "'s " .. name .. " for " .. Ct.Reward(target) .. " supply. It is marked on your HUD and war map.", Color(255, 200, 60)) end
			end
		elseif #players == 0 then Ct.Of[base] = nil end
	end
end

local function Mark()
	for _, ply in ipairs(player.GetHumans()) do
		local base = TW.PlayerBase(ply)
		local target = base and Ct.Of[base]
		ply:SetNW2Vector("TW_Contract", target and Live(target).Alive and target.Pos or NONE)
	end
end

timer.Create("TW_ContractOffer", 15, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	local now = CurTime()
	if now >= (Ct.NextAt or 0) then Ct.NextAt = now + Ct.EVERY Offer(now) end
end)
timer.Create("TW_ContractMark", 2, 0, function() if TW.CV.Enabled:GetBool() then Mark(CurTime()) end end)

--- Pays Base's completed contract on target T; P is the player who killed it, if any.
local function Complete(base, target, killer)
	Ct.Of[base] = nil
	local reward = Ct.Reward(target)
	base:SetPoints(base:GetPoints() + reward)
	local byPlayer = IsValid(killer) and TW.PlayerBase(killer) == base
	if byPlayer and TW.Campaign then
		local promo = TW.Campaign.Award(killer, "c")
		if promo and TW.NotifyPlayer then TW.NotifyPlayer(killer, "Promoted to " .. promo .. "!", Color(255, 220, 90)) end
	end
	local who = byPlayer and killer:Nick() or base:GetFactionName()
	if TW.Campaign then
		local roster = TW.Campaign.Load()
		TW.Campaign.LogContract(roster, { Day = roster.Day + 1, Side = string.sub(base:GetFactionName(), 1, 32), Target = string.sub(target.Role or "vehicle", 1, 16),
			By = string.sub(who, 1, 32), Reward = reward })
		TW.Campaign.Dirty = true
	end
	TW.NotifySide(base, "Contract complete (" .. who .. "): +" .. reward .. " supply.", Color(255, 200, 60))
	Ct.NextAt = math.min(Ct.NextAt or 0, CurTime() + 30) -- the next contract comes soon after
end

--- An officer target's death pays its contract, unless it died a prisoner (its squad had surrendered).
function Ct.NPCKilled(npc, attacker, inflictor)
	local sq = npc.TW_Squad
	if sq and sq.Captive then return end
	for base, target in pairs(Ct.Of) do
		if target.Npc == npc and IsValid(base) then Complete(base, target, TW.DamageCredit and TW.DamageCredit(attacker, inflictor)) end
	end
end

if hook and hook.Add then
	hook.Add("TW_UnitDied", "TW_Contract", function(unit)
		for base, target in pairs(Ct.Of) do
			if target == unit and IsValid(base) then
				local ply = unit.LastPly
				Complete(base, unit, IsValid(ply) and unit.LastBy == "p" .. ply:UserID() and ply or nil)
			end
		end
	end)
	hook.Add("TW_NPCKilled", "TW_Contract", function(...) Ct.NPCKilled(...) end)
end
