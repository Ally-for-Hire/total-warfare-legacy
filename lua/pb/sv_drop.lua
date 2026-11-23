-- Supply drops: every new hot zone (sv_war.lua NewHot, hook PB_HotZone) gets a supply crate dropped into it under a
-- smoke column. A side with a vehicle, soldier or player within CLAIM_R of the crate and no hostile one there claims it
-- for pb_supply_drop supply; a player among the claimers gets a contract kill on their career. Every client sees it
-- (Global2 vector PB_Drop; zero = none) on the HUD and the war map. It goes when the hot zone moves on.
-- A helicopter (drawn by every client from Global2 PB_DropFrom/PB_DropAt/PB_DropYaw, cl_hud.lua) brings it in LEAD s
-- after the call, and each side sends its nearest free vehicle (u.Errand, which generals leave alone) to grab it.

PB = PB or {}
PB.Drop = PB.Drop or {}
local D = PB.Drop
D.MODEL, D.CLAIM_R, D.FALL, D.LEAD = "models/items/item_item_crate.mdl", 300, 1500, 6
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

--- How far from the centre of a zone of radius R a crate lands: inside a unit's claim reach while it takes the zone.
function D.Spread(r) return math.min(r * 0.4, D.CLAIM_R * 0.6) end

local function Clear()
	if IsValid(D.Crate) then D.Crate:Remove() end
	D.Crate, D.Token, D.Ground = nil, (D.Token or 0) + 1, nil
	for _, u in pairs(D.Runners) do
		if u.Errand then u.Errand = nil if u.Alive then u:SetOrder(nil) end end -- back to its general
	end
	D.Runners = {}
	if SetGlobal2Vector then SetGlobal2Vector("PB_Drop", vector_origin) SetGlobal2Float("PB_DropAt", 0) end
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
	local up = util.TraceLine({ start = ground + Vector(0, 0, 40), endpos = ground + Vector(0, 0, D.FALL), mask = MASK_SOLID_BRUSHONLY })
	local from, token = up.HitPos - Vector(0, 0, 60), D.Token -- under any ceiling: it falls the rest of the way
	D.Ground = ground
	SetGlobal2Vector("PB_Drop", ground)
	SetGlobal2Vector("PB_DropFrom", from)
	SetGlobal2Float("PB_DropYaw", math.random() * 360)
	SetGlobal2Float("PB_DropAt", CurTime() + D.LEAD)
	if PB.Strike and PB.Strike.Smoke then PB.Strike.Smoke(ground, PB.Strike.KINDS.smoke) end
	SendRunners(ground)
	local name = zone.GetZoneName and zone:GetZoneName() or "the hot zone"
	if PB.Notify then PB.Notify("Supply helicopter inbound to " .. name .. ": the first side to reach the crate gets " .. supply .. " supply.", Color(255, 200, 60)) end
	timer.Simple(D.LEAD, function()
		if D.Token ~= token then return end -- cleared or replaced meanwhile
		local e = ents.Create("prop_physics")
		if not IsValid(e) then return end
		e:SetModel(D.MODEL)
		e:SetPos(from)
		e:Spawn()
		D.Crate = e
	end)
end

-- Reused contender records: one per live vehicle, squad and side player.
local Contenders, N = {}, 0
local function Add(pos, side, ply)
	N = N + 1
	local c = Contenders[N]
	if not c then c = {} Contenders[N] = c end
	c.Pos, c.Side, c.Ply = pos, side, ply
end

local function Claim()
	if D.Ground then SendRunners(D.Ground) end
	local e = D.Crate
	if not IsValid(e) then return end
	N = 0
	for _, u in ipairs(PB.Units.All()) do if u.Alive and u.Pos and IsValid(u.Base) then Add(u.Pos, u.Base, nil) end end
	for _, s in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do if s.Pos and IsValid(s.Base) then Add(s.Pos, s.Base, nil) end end
	for _, p in ipairs(player.GetHumans()) do
		local b = p:Alive() and PB.PlayerBase(p)
		if IsValid(b) then Add(p:GetPos(), b, p) end
	end
	for i = N + 1, #Contenders do Contenders[i] = nil end
	local side, ply = D.Claimer(e:GetPos(), D.CLAIM_R, Contenders, PB.BasesHostile)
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

if hook and hook.Add then hook.Add("PB_HotZone", "PB_Drop", D.Spawn) end
if PB.Sched and PB.Sched.Every then PB.Sched.Every("drop_claim", 2, Claim) end
