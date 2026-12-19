-- Supply drops: every announced assault (sv_assault.lua, hook TW_AssaultLaunched) drops a supply crate into its region under a
-- smoke column. A side with a vehicle, soldier or player within CLAIM_R of the crate and no hostile one there claims it
-- for tw_supply_drop supply; a player among the claimers gets a contract kill on their career. Every client sees it
-- (Global2 vector TW_Drop; zero = none) on the HUD and the war map. It goes when that assault ends.
-- Each side sends its nearest free vehicle (u.Errand, which generals leave alone) to grab it.
-- Salvage: a dead TW vehicle's wreck, while it lies there (tw_wreck_time), can be stripped by men on foot: the first side
-- with a squad (not a bailed crew running home) or a player out of a vehicle within SALVAGE_R of it and no hostile one there gets SALVAGE_SHARE of the
-- vehicle's price (a player among them an assist on their career), and the wreck is cleared away.

TW = TW or {}
TW.Drop = TW.Drop or {}
local drop = TW.Drop
drop.MODEL, drop.CLAIM_R = "models/items/item_item_crate.mdl", 300
TW.WarmProps = TW.WarmProps or {}
TW.WarmProps.drop_crate = drop.MODEL -- loaded at map start (sv_infantry_warmup.lua)
drop.Runners = drop.Runners or {}

--- The side claiming a crate at Pos: the contenders ({Pos, Side, Ply}) within R, when none of them is Hostile to another.
--- Returns that side and the first player among them.
function drop.Claimer(pos, radius, list, hostile)
	local side, ply, radiusSqr = nil, nil, radius * radius
	for _, contender in ipairs(list) do
		local dx, dy, dz = contender.Pos.x - pos.x, contender.Pos.y - pos.y, contender.Pos.z - pos.z
		if dx * dx + dy * dy + dz * dz <= radiusSqr then
			if not side then side = contender.Side elseif contender.Side ~= side and hostile(side, contender.Side) then return nil end
			ply = ply or contender.Ply
		end
	end
	return side, ply
end

drop.SALVAGE_R, drop.SALVAGE_SHARE, drop.WRECKS_MAX = 350, 0.15, 16
drop.Wrecks = drop.Wrecks or {} -- { Pos, Price, Name, Ents, Until }

--- Strips every wreck of Wrecks a side alone claims from List (contenders on foot) and drops the cleared-away ones.
--- Returns { {Wreck, Side, Ply, Supply}, ... }.
function drop.Salvage(wrecks, list, now, hostile)
	local out = {}
	for i = #wrecks, 1, -1 do
		local wreck = wrecks[i]
		if wreck.Until <= now then table.remove(wrecks, i) else
			local side, ply = drop.Claimer(wreck.Pos, drop.SALVAGE_R, list, hostile)
			if side then
				table.remove(wrecks, i)
				out[#out + 1] = { Wreck = wreck, Side = side, Ply = ply, Supply = math.floor((wreck.Price or 100) * drop.SALVAGE_SHARE) }
			end
		end
	end
	return out
end

--- "x,y;x,y" (whole units) for the war map (Global2 TW_Wrecks; cl_warmap.lua WM.Wrecks).
function drop.WreckString(wrecks)
	local parts = {}
	for i, wreck in ipairs(wrecks) do parts[i] = math.floor(wreck.Pos.x + 0.5) .. "," .. math.floor(wreck.Pos.y + 0.5) end
	return table.concat(parts, ";")
end

local function Publish()
	drop.Shown = #drop.Wrecks > 0
	if SetGlobal2String then SetGlobal2String("TW_Wrecks", drop.WreckString(drop.Wrecks)) end
end

--- The nearest of Wrecks within R of Pos, or nil (spare squads walk over to strip it: sv_infantry.lua AssignSpare).
function drop.NearWreck(wrecks, pos, radius)
	local best, bestDistSqr = nil, radius * radius
	for _, wreck in ipairs(wrecks) do
		local distSqr = (wreck.Pos.x - pos.x) ^ 2 + (wreck.Pos.y - pos.y) ^ 2
		if distSqr < bestDistSqr then best, bestDistSqr = wreck, distSqr end
	end
	return best
end

--- How far from the centre of a zone of radius R a crate lands: inside a unit's claim reach while it takes the zone.
function drop.Spread(radius) return math.min(radius * 0.4, drop.CLAIM_R * 0.6) end

local function Clear()
	if IsValid(drop.Crate) then drop.Crate:Remove() end
	drop.Crate, drop.Ground = nil, nil
	for _, unit in pairs(drop.Runners) do
		if unit.Errand then unit.Errand = nil if unit.Alive then unit:SetOrder(nil) end end -- back to its general
	end
	drop.Runners = {}
	if SetGlobal2Vector then SetGlobal2Vector("TW_Drop", vector_origin) end
end

-- Each side's nearest free vehicle drives for the crate (one per side; a fallen runner is replaced).
local function SendRunners(at)
	if not (TW.Escort and TW.Escort.WingPick) then return end
	local units = TW.Units.All()
	for _, b in ipairs(TW.ActiveBases()) do
		local u = drop.Runners[b]
		if not (u and u.Alive and u.Errand) then
			u = TW.Escort.WingPick(at, units, b, TW.BasesHostile)
			if u and u.Base == b then
				u.Errand, drop.Runners[b] = true, u
				u:SetOrder({ Type = "attack", Pos = Vector(at.x, at.y, at.z) })
			end
		end
	end
end

--- Whether Ground is somewhere the sides can walk or drive to: a navigation node within SITE_NODE_R of it, at about its height,
--- in the same connected piece of the map as the zone it lands in (crates landed on roofs, ledges and
--- islands nobody could reach). Nav is TW.Nav; a map with no graph yet has nothing to judge by, so every spot passes.
drop.SITE_NODE_R, drop.SITE_DZ, drop.SITE_TRIES = 160, 96, 12
function drop.Reachable(nav, ground, zonePos)
	if not (nav and nav.Ready and nav.Nearest and nav.Pos and nav.Comp) then return true end
	local zoneNode = nav.Nearest(zonePos)
	if not zoneNode then return true end
	local node, distSqr = nav.Nearest(ground)
	if not node then return false end
	return distSqr <= drop.SITE_NODE_R ^ 2 and math.abs(nav.Pos[node].z - ground.z) <= drop.SITE_DZ and nav.Comp[node] == nav.Comp[zoneNode]
end

--- Where a crate lands in Zone: the first of SITE_TRIES random spots inside the zone's spread that is dry, level and
--- reachable; none: the zone's own centre, snapped to its nearest navigation node.
function drop.Site(zone)
	local center, spread = zone:GetPos(), drop.Spread(zone:GetRadius())
	for try = 1, drop.SITE_TRIES do
		local angle, reach = math.random() * 6.2832, spread * (try == 1 and 1 or math.random())
		local x, y = center.x + math.cos(angle) * reach, center.y + math.sin(angle) * reach
		local down = util.TraceLine({ start = Vector(x, y, center.z + 600), endpos = Vector(x, y, center.z - 1200), mask = MASK_SOLID_BRUSHONLY })
		if down.Hit and down.HitNormal.z > 0.7 and bit.band(util.PointContents(down.HitPos + Vector(0, 0, 8)) or 0, CONTENTS_WATER) == 0
			and drop.Reachable(TW.Nav, down.HitPos, center) then return down.HitPos end
	end
	local nav = TW.Nav
	local node = nav and nav.Ready and nav.Nearest and nav.Nearest(center)
	return node and Vector(nav.Pos[node].x, nav.Pos[node].y, nav.Pos[node].z) or Vector(center.x, center.y, center.z)
end

--- Drops a crate somewhere inside Zone (none: clears the last one).
function drop.Spawn(zone)
	Clear()
	local supply = TW.CV.SupplyDrop and TW.CV.SupplyDrop:GetInt() or 0
	if supply <= 0 or not IsValid(zone) then return end
	local ground = drop.Site(zone)
	local crate = ents.Create("prop_physics")
	if not IsValid(crate) then return end
	crate:SetModel(drop.MODEL)
	crate:SetPos(ground + Vector(0, 0, 24))
	crate:Spawn()
	drop.Crate, drop.Ground, drop.Zone = crate, ground, zone
	SetGlobal2Vector("TW_Drop", ground)
	SendRunners(ground)
	if TW.Tell then TW.Tell("drop_landed", { Place = zone.GetName and zone:GetName() or nil, Supply = supply, Pos = ground, Color = Color(255, 200, 60) }) end
end

-- Reused contender records: one per live vehicle, squad and side player.
local Contenders, contenderCount = {}, 0
local function Add(pos, side, ply)
	contenderCount = contenderCount + 1
	local contender = Contenders[contenderCount]
	if not contender then contender = {} Contenders[contenderCount] = contender end
	contender.Pos, contender.Side, contender.Ply = pos, side, ply
end

--- Fills Contenders with every live vehicle, squad and side player; OnFoot (salvage) leaves out vehicles, players in
--- one, and bailed crews running home.
local function Gather(onFoot)
	contenderCount = 0
	if not onFoot then for _, unit in ipairs(TW.Units.All()) do if unit.Alive and unit.Pos and IsValid(unit.Base) then Add(unit.Pos, unit.Base, nil) end end end
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		-- prisoners walk with their captor's base but claim nothing; crews running home claim crates, not salvage
		if squad.Pos and IsValid(squad.Base) and not (squad.Captive or (onFoot and squad.Bailed)) then Add(squad.Pos, squad.Base, nil) end
	end
	for _, ply in ipairs(player.GetHumans()) do
		local base = ply:Alive() and not (onFoot and ply:InVehicle()) and TW.PlayerBase(ply)
		if IsValid(base) then Add(ply:GetPos(), base, ply) end
	end
	for i = contenderCount + 1, #Contenders do Contenders[i] = nil end
	return Contenders
end
drop.Gather = Gather

local function Claim()
	if drop.Crate and #TW.ActiveBases() == 0 then Clear() return end -- the war ended with it unclaimed
	if drop.Ground then SendRunners(drop.Ground) end
	local crate = drop.Crate
	if not IsValid(crate) then return end
	local side, ply = drop.Claimer(crate:GetPos(), drop.CLAIM_R, Gather(false), TW.BasesHostile)
	if not side then return end
	local supply = TW.CV.SupplyDrop:GetInt()
	side:SetPoints(side:GetPoints() + supply)
	if IsValid(ply) then
		local promo = TW.Campaign and TW.Campaign.Award(ply, "c")
		if promo and TW.NotifyPlayer then TW.NotifyPlayer(ply, TW.L("drop.promoted", "Promoted to %s!", promo), Color(255, 220, 90)) end
	end
	if TW.Tell then
		TW.Tell("drop_claimed", { Side = side, Who = IsValid(ply) and ply:Nick() or nil, Supply = supply, Pos = crate:GetPos(), Color = Color(255, 200, 60) })
	end
	Clear()
end
drop.Claim = Claim

local function SalvageTick()
	if #drop.Wrecks == 0 then if drop.Shown then Publish() end return end
	local before = #drop.Wrecks
	local got = drop.Salvage(drop.Wrecks, Gather(true), CurTime(), TW.BasesHostile)
	if #drop.Wrecks ~= before then Publish() end
	for _, salvage in ipairs(got) do
		salvage.Side:SetPoints(salvage.Side:GetPoints() + salvage.Supply)
		TW.Vehicles.RemoveEnts(salvage.Wreck.Ents)
		if IsValid(salvage.Ply) and TW.Campaign then TW.Campaign.Award(salvage.Ply, "a") end
		if TW.Tell then
			TW.Tell("salvaged", { Side = salvage.Side, Who = IsValid(salvage.Ply) and salvage.Ply:Nick() or nil, Wreck = tostring(salvage.Wreck.Name),
				Supply = salvage.Supply, Pos = salvage.Wreck.Pos, Color = Color(255, 200, 60) })
		end
	end
end

if hook and hook.Add then
	hook.Add("TW_AssaultLaunched", "TW_Drop", function(_, region) drop.Spawn(region) end)
	hook.Add("TW_AssaultEnded", "TW_Drop", function(_, region) if drop.Zone == region then drop.Spawn(nil) end end)
	hook.Remove("TW_UnitDied", "TW_Salvage") -- no wrecks, so nothing to strip; a reload drops the old hook
end
drop.Wrecks = {}
timer.Create("TW_DropClaim", 2, 0, function() if TW.CV.Enabled:GetBool() then Claim(CurTime()) end end)
timer.Create("TW_Salvage", 2, 0, function() if TW.CV.Enabled:GetBool() then SalvageTick(CurTime()) end end)
