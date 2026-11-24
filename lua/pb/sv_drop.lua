-- Supply drops: every new hot zone (sv_war.lua NewHot, hook PB_HotZone) gets a supply crate dropped into it under a
-- smoke column. A side with a vehicle, soldier or player within CLAIM_R of the crate and no hostile one there claims it
-- for pb_supply_drop supply; a player among the claimers gets a contract kill on their career. Every client sees it
-- (Global2 vector PB_Drop; zero = none) on the HUD and the war map. It goes when the hot zone moves on.
-- Each side sends its nearest free vehicle (u.Errand, which generals leave alone) to grab it.
-- Salvage: a dead PB vehicle's wreck, while it lies there (pb_wreck_time), can be stripped by men on foot: the first side
-- with a squad (not a bailed crew running home) or a player out of a vehicle within SALVAGE_R of it and no hostile one there gets SALVAGE_SHARE of the
-- vehicle's price (a player among them an assist on their career), and the wreck is cleared away.

PB = PB or {}
PB.Drop = PB.Drop or {}
local D = PB.Drop
D.MODEL, D.CLAIM_R = "models/items/item_item_crate.mdl", 300
D.Runners = D.Runners or {}

--- The side claiming a crate at Pos: the contenders ({Pos, Side, Ply}) within R, when none of them is Hostile to another.
--- Returns that side and the first player among them.
function D.Claimer(pos, r, list, hostile)
	local side, ply, r2 = nil, nil, r * r
	for _, c in ipairs(list) do
		local dx, dy, dz = c.Pos.x - pos.x, c.Pos.y - pos.y, c.Pos.z - pos.z
		if dx * dx + dy * dy + dz * dz <= r2 then
			if not side then side = c.Side elseif c.Side ~= side and hostile(side, c.Side) then return nil end
			ply = ply or c.Ply
		end
	end
	return side, ply
end

D.SALVAGE_R, D.SALVAGE_SHARE, D.WRECKS_MAX = 350, 0.15, 16
D.Wrecks = D.Wrecks or {} -- { Pos, Price, Name, Ents, Until }

--- Strips every wreck of Wrecks a side alone claims from List (contenders on foot) and drops the cleared-away ones.
--- Returns { {Wreck, Side, Ply, Supply}, ... }.
function D.Salvage(wrecks, list, now, hostile)
	local out = {}
	for i = #wrecks, 1, -1 do
		local w = wrecks[i]
		if w.Until <= now then table.remove(wrecks, i) else
			local side, ply = D.Claimer(w.Pos, D.SALVAGE_R, list, hostile)
			if side then
				table.remove(wrecks, i)
				out[#out + 1] = { Wreck = w, Side = side, Ply = ply, Supply = math.floor((w.Price or 100) * D.SALVAGE_SHARE) }
			end
		end
	end
	return out
end

--- "x,y;x,y" (whole units) for the war map (Global2 PB_Wrecks; cl_warmap.lua WM.Wrecks).
function D.WreckString(wrecks)
	local t = {}
	for i, w in ipairs(wrecks) do t[i] = math.floor(w.Pos.x + 0.5) .. "," .. math.floor(w.Pos.y + 0.5) end
	return table.concat(t, ";")
end

local function Publish()
	D.Shown = #D.Wrecks > 0
	if SetGlobal2String then SetGlobal2String("PB_Wrecks", D.WreckString(D.Wrecks)) end
end

--- The nearest of Wrecks within R of Pos, or nil (spare squads walk over to strip it: sv_infantry.lua AssignSpare).
function D.NearWreck(wrecks, pos, r)
	local best, bd = nil, r * r
	for _, w in ipairs(wrecks) do
		local d = (w.Pos.x - pos.x) ^ 2 + (w.Pos.y - pos.y) ^ 2
		if d < bd then best, bd = w, d end
	end
	return best
end

--- How far from the centre of a zone of radius R a crate lands: inside a unit's claim reach while it takes the zone.
function D.Spread(r) return math.min(r * 0.4, D.CLAIM_R * 0.6) end

local function Clear()
	if IsValid(D.Crate) then D.Crate:Remove() end
	D.Crate, D.Ground = nil, nil
	for _, u in pairs(D.Runners) do
		if u.Errand then u.Errand = nil if u.Alive then u:SetOrder(nil) end end -- back to its general
	end
	D.Runners = {}
	if SetGlobal2Vector then SetGlobal2Vector("PB_Drop", vector_origin) end
end

-- Each side's nearest free vehicle drives for the crate (one per side; a fallen runner is replaced).
local function SendRunners(at)
	if not (PB.Escort and PB.Escort.WingPick) then return end
	local units = PB.Units.All()
	for _, b in ipairs(PB.ActiveBases()) do
		local u = D.Runners[b]
		if not (u and u.Alive and u.Errand) then
			u = PB.Escort.WingPick(at, units, b, PB.BasesHostile)
			if u and u.Base == b then
				u.Errand, D.Runners[b] = true, u
				u:SetOrder({ Type = "attack", Pos = Vector(at.x, at.y, at.z) })
			end
		end
	end
end

--- Drops a crate somewhere inside Zone (none: clears the last one).
function D.Spawn(zone)
	Clear()
	local supply = PB.CV.SupplyDrop and PB.CV.SupplyDrop:GetInt() or 0
	if supply <= 0 or not IsValid(zone) then return end
	local c, a = zone:GetPos(), math.random() * 6.2832
	local r = D.Spread(zone:GetRadius())
	local x, y = c.x + math.cos(a) * r, c.y + math.sin(a) * r
	local down = util.TraceLine({ start = Vector(x, y, c.z + 600), endpos = Vector(x, y, c.z - 1200), mask = MASK_SOLID_BRUSHONLY })
	local ground = down.Hit and down.HitPos or Vector(x, y, c.z)
	local e = ents.Create("prop_physics")
	if not IsValid(e) then return end
	e:SetModel(D.MODEL)
	e:SetPos(ground + Vector(0, 0, 24))
	e:Spawn()
	D.Crate, D.Ground = e, ground
	SetGlobal2Vector("PB_Drop", ground)
	if PB.Strike and PB.Strike.Smoke then PB.Strike.Smoke(ground, PB.Strike.KINDS.smoke) end
	SendRunners(ground)
	local name = zone.GetZoneName and zone:GetZoneName() or "the hot zone"
	if PB.Notify then PB.Notify("Supply cache on " .. name .. ": the first side to reach it gets " .. supply .. " supply.", Color(255, 200, 60)) end
end

-- Reused contender records: one per live vehicle, squad and side player.
local Contenders, N = {}, 0
local function Add(pos, side, ply)
	N = N + 1
	local c = Contenders[N]
	if not c then c = {} Contenders[N] = c end
	c.Pos, c.Side, c.Ply = pos, side, ply
end

--- Fills Contenders with every live vehicle, squad and side player; OnFoot (salvage) leaves out vehicles, players in
--- one, and bailed crews running home.
local function Gather(onFoot)
	N = 0
	if not onFoot then for _, u in ipairs(PB.Units.All()) do if u.Alive and u.Pos and IsValid(u.Base) then Add(u.Pos, u.Base, nil) end end end
	for _, s in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do
		-- prisoners walk with their captor's base but claim nothing; crews running home claim crates, not salvage
		if s.Pos and IsValid(s.Base) and not (s.Captive or (onFoot and s.Bailed)) then Add(s.Pos, s.Base, nil) end
	end
	for _, p in ipairs(player.GetHumans()) do
		local b = p:Alive() and not (onFoot and p:InVehicle()) and PB.PlayerBase(p)
		if IsValid(b) then Add(p:GetPos(), b, p) end
	end
	for i = N + 1, #Contenders do Contenders[i] = nil end
	return Contenders
end
D.Gather = Gather

local function Claim()
	if D.Crate and #PB.ActiveBases() == 0 then Clear() return end -- the war ended with it unclaimed
	if D.Ground then SendRunners(D.Ground) end
	local e = D.Crate
	if not IsValid(e) then return end
	local side, ply = D.Claimer(e:GetPos(), D.CLAIM_R, Gather(false), PB.BasesHostile)
	if not side then return end
	local supply = PB.CV.SupplyDrop:GetInt()
	side:SetPoints(side:GetPoints() + supply)
	local who = side:GetFactionName()
	if IsValid(ply) then
		who = ply:Nick() .. " (" .. who .. ")"
		local promo = PB.Campaign and PB.Campaign.Award(ply, "c")
		if promo and PB.NotifyPlayer then PB.NotifyPlayer(ply, "Promoted to " .. promo .. "!", Color(255, 220, 90)) end
	end
	if PB.Notify then PB.Notify(who .. " claimed the supply drop: +" .. supply .. " supply.", Color(255, 200, 60)) end
	Clear()
end
D.Claim = Claim

local function SalvageTick()
	if #D.Wrecks == 0 then if D.Shown then Publish() end return end
	local before = #D.Wrecks
	local got = D.Salvage(D.Wrecks, Gather(true), CurTime(), PB.BasesHostile)
	if #D.Wrecks ~= before then Publish() end
	for _, r in ipairs(got) do
		r.Side:SetPoints(r.Side:GetPoints() + r.Supply)
		PB.Vehicles.RemoveEnts(r.Wreck.Ents)
		if IsValid(r.Ply) and PB.Campaign then PB.Campaign.Award(r.Ply, "a") end
		if PB.NotifySide then PB.NotifySide(r.Side, (IsValid(r.Ply) and r.Ply:Nick() or "Your infantry") .. " salvaged the " .. tostring(r.Wreck.Name) .. " wreck: +" .. r.Supply .. " supply.", Color(255, 200, 60)) end
	end
end

if hook and hook.Add then
	hook.Add("PB_HotZone", "PB_Drop", D.Spawn)
	hook.Add("PB_UnitDied", "PB_Salvage", function(u)
		if u.Inserted or not u.Pos then return end
		if #D.Wrecks >= D.WRECKS_MAX then table.remove(D.Wrecks, 1) end
		D.Wrecks[#D.Wrecks + 1] = { Pos = Vector(u.Pos.x, u.Pos.y, u.Pos.z), Price = u.Price or 100, Name = u.Entry and u.Entry.Name or "vehicle",
			Ents = u.Ents, Until = CurTime() + PB.CV.WreckTime:GetFloat() - 1 }
		Publish()
	end)
end
if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("drop_claim", 2, Claim)
	PB.Sched.Every("salvage", 2, SalvageTick)
end
