-- Extraction: the resource sites of sv_expand.lua made physical. Each site is a zone of a kind read from its ground
-- (S.Parts: buildings -> scrap yard, a hill -> quarry, open ground -> fuel well; an objective by its cell number), so
-- every battlefield's economy sits in different places (plain ground takes a kind by its cell number, so it varies too).
-- A horde (creatures, Arch) holds its posts but builds nothing. A side's forward post on a zone is stage 0; its garrison then
-- builds the zone's rig up, stage by stage, one real prop at a time, only while a crew member stands at it and the hold
-- is secure (X.Secure over sv_fort_why.lua's W.Context: few fresh sightings, few losses, not the frontier, no enemy
-- around, and quiet for QUIET_S). Each standing stage raises the post's stock rate (X.Rate, read by sv_supply.lua); the
-- stock still walks home with a runner and can be cut. Every piece has hit points: wrecked or removed, it burns out, and
-- a stage with under half its pieces standing stops paying. Every zone carries a one-line reason (why it is or is not
-- being developed), sent to clients every SEND_S for cl_extract.lua.
-- Cost: one EVERY s timer over the sites; one trace per piece placed.
TW = TW or {}
local X = TW.Extract or {}
TW.Extract = X

X.EVERY, X.SEND_S = 3, 4
X.QUIET_S = 60          -- s a zone must stay secure (and unhit) before work goes on
X.SEEN_MAX, X.LOSS_MAX = 0.6, 0.8 -- fresh sightings and loss weight a secure zone tolerates
X.CREW_R = 600          -- a garrison member this close to the post is at work
X.PIECE_S = 6           -- s between pieces while work goes on
X.PIECE_COST = { 3, 5, 8 } -- supply per piece of each stage
X.STAGE_MULT = { [0] = 1, 2, 3.2, 4.5 } -- stock rate by standing stage
X.HP, X.HP_BIG = 150, 400
X.WRECK_S = 25          -- s a wrecked piece burns before it goes

-- A piece: Model, R (units from the post), A (degrees round it), Yaw (its own turn), Big (more hit points).
local function P(model, r, a, yaw, big) return { Model = "models/" .. model .. ".mdl", R = r, A = a, Yaw = yaw or 0, Big = big } end
X.KINDS = {
	fuel = { Name = "Fuel well", Mult = 1.2, Stages = {
		{ Name = "hand pump", P("props_wasteland/gaspump001a", 110, 0, 180), P("props_c17/oildrum001", 140, 20), P("props_c17/oildrum001", 150, 28),
			P("props_c17/oildrum001", 125, 30), P("props_junk/metalgascan", 95, -20) },
		{ Name = "drum farm", P("props_junk/wood_pallet001a", 190, 70), P("props_c17/oildrum001_explosive", 190, 66), P("props_c17/oildrum001_explosive", 200, 74),
			P("props_junk/propane_tank001a", 170, 95), P("props_pipes/pipe01_straight01_long", 150, -50, 90), P("props_pipes/valve001", 120, -40) },
		{ Name = "boiler and tank", P("props_wasteland/horizontalcoolingtank04", 330, 180, 90, true), P("props_c17/trappropeller_engine", 200, 140, 0, true),
			P("props_c17/gaspipes006a", 230, -100), P("props_c17/oildrum001", 260, -120), P("props_junk/trafficcone001a", 150, -150) } } },
	scrap = { Name = "Scrap yard", Mult = 1.0, Stages = {
		{ Name = "picking", P("props_vehicles/car002a_physics", 230, 0, 30, true), P("props_vehicles/carparts_tire01a", 130, 40), P("props_vehicles/carparts_tire01a", 140, 48),
			P("props_vehicles/carparts_door01a", 150, -40), P("props_debris/metal_panel01a", 120, -70), P("props_junk/wood_crate001a", 110, 80) },
		{ Name = "cutting", P("props_vehicles/car004b_physics", 260, 110, 70, true), P("props_junk/ibeam01a_cluster01", 200, 160), P("props_junk/sawblade001a", 140, 140),
			P("props_junk/trashdumpster01a", 200, -130, 0, true), P("props_vehicles/carparts_axel01a", 160, -100) },
		{ Name = "crane and generator", P("props_wasteland/cranemagnet01a", 300, -60, 0, true), P("props_c17/substation_transformer01a", 220, -170, 90, true),
			P("props_vehicles/car001b_hatchback", 320, 60, 120, true), P("props_c17/pulleywheels_large01", 180, -20) } } },
	quarry = { Name = "Quarry", Mult = 0.9, Stages = {
		{ Name = "digging", P("props_wasteland/rockgranite03b", 170, 0, 0, true), P("props_wasteland/rockgranite04a", 150, 35), P("props_junk/shovel01a", 110, 15),
			P("props_junk/metalbucket01a", 105, -10), P("props_wasteland/laundry_cart001", 140, -45), P("props_junk/wood_pallet001a", 130, 70) },
		{ Name = "crushing", P("props_wasteland/rockgranite02a", 260, 120, 0, true), P("props_debris/concrete_chunk01a", 180, 150), P("props_wasteland/gear01", 190, -120, 0, true),
			P("props_c17/trappropeller_engine", 170, -90, 0, true), P("props_wasteland/laundry_cart002", 150, 100) },
		{ Name = "sorting", P("props_debris/concrete_spawnplug001a", 240, -160), P("props_c17/pulleywheels_large01", 220, 200), P("props_wasteland/wood_fence01a", 280, 60),
			P("props_c17/consolebox01a", 160, -60), P("props_c17/lamp_standard_off01", 200, 30) } } },
}
-- peat: cut from wet ground (bogs, marsh edges), dried on racks and pumped dry; real war-time fuel where nothing else is
X.KINDS.peat = { Name = "Peat cutting", Mult = 0.8, Stages = {
	{ Name = "cutting", P("props_junk/shovel01a", 110, 10), P("props_debris/wood_board02a", 130, 40), P("props_debris/wood_board06a", 140, 48),
		P("props_junk/wheebarrow01a", 150, -30), P("props_junk/metalbucket01a", 100, -60) },
	{ Name = "drying racks", P("props_wasteland/wood_fence02a", 210, 90), P("props_wasteland/wood_fence01a", 230, 120), P("props_junk/wood_pallet001a", 190, 150),
		P("props_debris/wood_board06a", 185, 155), P("props_wasteland/laundry_basket001", 170, 60) },
	{ Name = "drainage pump", P("props_c17/trappropeller_engine", 240, -90, 0, true), P("props_pipes/pipe01_straight01_long", 280, -60, 90),
		P("props_c17/oildrum001", 220, -130), P("props_c17/oildrum001", 230, -138), P("props_pipes/valve001", 200, -70) } } }
X.KIND_ORDER = { "fuel", "scrap", "quarry" }
X.WET_DEPTH = 20 -- water this deep over the ground: a piece is not set there, and a zone that is mostly so cuts peat
X.WET_DEPTH_PEAT = 48 -- peat works stand in the shallow bog itself (on pilings), not only on its dry edge
X.ROOM_RETRY_S = 120 -- a spot refused (wet, blocked) is tried again after this long: what stood there may be gone
local ROOM_REACH = { 1, 0.6, 1.5 } -- radius scales tried per spot, nearest the plan first

X.Zones = X.Zones or {} -- [post] = { Kind, Pieces = { [stage] = { [k] = entity } }, Room = { [stage] = { [k] = true } }, QuietSince, NextAt, Why }
X.SiteWhy = X.SiteWhy or {} -- [cell] = line, for sites with no post

--- The zone kind of a site from its ground (Parts: Objective, Building, Hill), its cell number and whether it is wet.
function X.KindOf(parts, cell, wet)
	parts = parts or {}
	if parts.Building then return "scrap" end
	if wet then return "peat" end
	if parts.Hill then return "quarry" end
	-- open ground or an objective: a well, a wreck field or a gravel pit, spread by the cell so a flat map still varies
	return X.KIND_ORDER[(cell or 0) * 7 % #X.KIND_ORDER + 1]
end

--- Whether a hold is secure enough to build on, and the reason key when not. Facts: Enemy (presence around the cell),
--- Seen (fresh sightings near it), Loss (loss weight there), Frontier (boolean), Quiet (s secure and unhit so far).
function X.Secure(f)
	if (f.Enemy or 0) > 0 then return false, "enemy" end
	if (f.Seen or 0) > X.SEEN_MAX then return false, "seen" end
	if (f.Loss or 0) > X.LOSS_MAX then return false, "loss" end
	if f.Frontier then return false, "frontier" end
	if (f.Quiet or 0) < X.QUIET_S then return false, "quiet" end
	return true
end

--- Standing stages of a zone: the stages from 1 up whose pieces (Valid(ent) counts one standing) are at least half there.
--- Stages with no room for any piece are skipped over.
function X.StageOf(zone, valid)
	local def = X.KINDS[zone.Kind]
	local stage = 0
	for s = 1, #def.Stages do
		local n, up = 0, 0
		for k = 1, #def.Stages[s] do
			if not (zone.Room and zone.Room[s] and zone.Room[s][k] == false) then
				n = n + 1
				if valid(zone.Pieces[s] and zone.Pieces[s][k]) then up = up + 1 end
			end
		end
		if n == 0 or up * 2 < n then break end
		stage = s
	end
	return stage
end

--- Supply a second a post stocks at Stage of Kind (a bare post, stage 0, pays the same everywhere), times its side's
--- income multiplier.
function X.RateOf(stage, kind, mult)
	local def = X.KINDS[kind]
	return (TW.Expand and TW.Expand.POST_INCOME or 1.5) * (X.STAGE_MULT[stage] or 1) * ((stage or 0) > 0 and def and def.Mult or 1) * (mult or 1)
end

--- The post's stock rate (sv_supply.lua); a post with no zone yet pays stage 0.
function X.Rate(post)
	local zone = X.Zones[post]
	local mult = IsValid(post.Owner) and post.Owner.GetIncomeMult and post.Owner:GetIncomeMult() or 1
	return X.RateOf(zone and zone.Stage or 0, zone and zone.Kind or "fuel", mult)
end

-- The reason words (TW.L literals, so l10n.py finds them).
local function L(key, text, ...) return TW.L and TW.L(key, text, ...) or string.format(text, ...) end
local function Why(key, a, b, c, d)
	if key == "enemy" then return L("extract.why_enemy", "contested: the enemy is at it") end
	if key == "seen" then return L("extract.why_seen", "not secure: the enemy was seen near it") end
	if key == "loss" then return L("extract.why_loss", "not secure: we lost men here") end
	if key == "frontier" then return L("extract.why_frontier", "not secure: on the frontier") end
	if key == "quiet" then return L("extract.why_quiet", "holding: quiet %d s of %d", a, b) end
	if key == "crew" then return L("extract.why_crew", "secure: waiting for a crew") end
	if key == "supply" then return L("extract.why_supply", "secure: saving supply (%d a piece)", a) end
	if key == "build" then return L("extract.why_build", "building the %s: %d of %d, crew of %d", a, b, c, d) end
	if key == "horde" then return L("extract.why_horde", "a horde builds nothing") end
	if key == "full" then return L("extract.why_full", "fully built") end
	if key == "none" then return L("extract.why_none", "no one holds it") end
	if key == "held" then return L("extract.why_held", "held: no post yet (supply or post limit)") end
	if key == "heldhot" then return L("extract.why_heldhot", "held but contested: no post") end
	return key
end

-- How deep water stands over the ground at (x, y) near height Z (0: dry).
local function WaterDepth(x, y, z)
	local top = Vector(x, y, z + 200)
	local ground = util.TraceLine({ start = top, endpos = Vector(x, y, z - 400), mask = MASK_SOLID_BRUSHONLY })
	local water = util.TraceLine({ start = top, endpos = ground.HitPos, mask = MASK_WATER })
	if not (water.Hit and ground.Hit) or water.StartSolid then return 0 end
	return math.max(0, water.HitPos.z - ground.HitPos.z)
end

X.Wet = X.Wet or {} -- [cell] = boolean, read once per layout
--- Whether a site cell is wet ground: water stands over three or more of nine points round its spot.
function X.WetCell(i)
	local s = TW.Sectors
	if X.Wet[i] == nil and s and s.Spot and s.Spot[i] then
		local spot, n = s.Spot[i], 0
		for dx = -1, 1 do for dy = -1, 1 do
			if WaterDepth(spot.x + dx * 250, spot.y + dy * 250, spot.z) > 0 then n = n + 1 end
		end end
		X.Wet[i] = n >= 3
	end
	return X.Wet[i] or false
end

--- The kinds a site's ground allows, best first: what KindOf names, then the kinds that also fit there.
function X.Prefs(parts, cell, wet)
	parts = parts or {}
	local first = X.KindOf(parts, cell, wet)
	local list = { first }
	local also = wet and { "peat", "fuel", "scrap" } or parts.Building and { "scrap", "fuel", "quarry" } or parts.Hill and { "quarry", "fuel" } or X.KIND_ORDER
	for _, kind in ipairs(also) do if kind ~= first then list[#list + 1] = kind end end
	return list
end

--- One kind for each of N sites (Prefs(k) -> its list, best first), so no kind holds more than its share: each site takes
--- its best kind still under ceil(N / 3), the sites with the fewest choices first; when all are full, its best. Returns
--- { [k] = kind }. A marsh of shacks still gets peat, fuel and scrap, not twelve scrap yards.
function X.Spread(n, prefs)
	local cap, count, out, order = math.ceil(n / 3), {}, {}, {}
	for k = 1, n do order[k] = k end
	local lists = {}
	for k = 1, n do lists[k] = prefs(k) end
	table.sort(order, function(a, b) if #lists[a] ~= #lists[b] then return #lists[a] < #lists[b] end return a < b end)
	for _, k in ipairs(order) do
		local pick = lists[k][1]
		for _, kind in ipairs(lists[k]) do if (count[kind] or 0) < cap then pick = kind break end end
		out[k], count[pick] = pick, (count[pick] or 0) + 1
	end
	return out
end

X.SiteKind = X.SiteKind or {} -- [cell] = kind, laid once per layout
local function LayKinds(sites)
	local s = TW.Sectors
	local spread = X.Spread(#sites, function(k) local i = sites[k] return X.Prefs(s.Parts and s.Parts[i], i, X.WetCell(i)) end)
	X.SiteKind = {}
	for k, i in ipairs(sites) do X.SiteKind[i] = spread[k] end
end

local function Kind(post)
	local s = TW.Sectors
	return X.SiteKind[post.Cell] or X.KindOf(s and s.Parts and s.Parts[post.Cell], post.Cell, X.WetCell(post.Cell))
end

-- Whether Ent overlaps something solid already standing (a building, cover, another piece, a vehicle): people and
-- creatures walk round it and do not count, nor do map volumes wider than MAP_VOLUME (gm_marsh spans its whole map with
-- a trigger and a vehicle clip, which would refuse every spot).
local MAP_VOLUME = 4000
local function Blocked(ent)
	local lo, hi = ent:WorldSpaceAABB()
	for _, other in ipairs(ents.FindInBox(lo, hi)) do
		if other ~= ent and not other:IsNPC() and not other:IsPlayer() and not other:IsNextBot() and other:GetSolid() ~= SOLID_NONE
			and not IsValid(other:GetParent()) and other:GetClass() ~= "tw_soldier" then
			local olo, ohi = other:WorldSpaceAABB()
			if (ohi - olo):Length() < MAP_VOLUME then return true end
		end
	end
	return false
end

-- Seats Ent on the ground at Hit: the ground is read under the four corners of its footprint (brushes only), and the
-- piece tilts with the slope up to SEAT_TILT degrees and sinks so no corner floats (sv_structure.lua S.Seat).
X.SEAT_TILT = 12
local function Seat(ent, hit)
	local lo, hi = ent:OBBMins(), ent:OBBMaxs()
	local cx, cy, hx, hy = (lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (hi.x - lo.x) / 2, (hi.y - lo.y) / 2
	local zs = {}
	for n, c in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
		local at = ent:LocalToWorld(Vector(cx + c[1] * hx, cy + c[2] * hy, 0))
		local tr = util.TraceLine({ start = Vector(at.x, at.y, hit.z + 120), endpos = Vector(at.x, at.y, hit.z - 200), mask = MASK_SOLID_BRUSHONLY })
		zs[n] = tr.Hit and not tr.StartSolid and tr.HitPos.z - hit.z or 0
	end
	local seat = TW.Structure and TW.Structure.Seat
	local dz, pitch, roll = 0, 0, 0
	if seat then dz, pitch, roll = seat(zs[1], zs[2], zs[3], zs[4], hx, hy, X.SEAT_TILT) end
	local ang = ent:GetAngles()
	ent:SetAngles(Angle(pitch, ang.y, roll))
	ent:SetPos(hit + Vector(0, 0, dz - lo.z - 2)) -- its base on the ground, a little sunk
	ent.TW_Seated = true
end

--- Seats Ent (a post's cache, sv_expand.lua) on the ground under Pos: brushes only, tilted with the slope, no corner afloat.
function X.SeatAt(ent, pos)
	if not (IsValid(ent) and isvector(pos)) then return end
	local tr = util.TraceLine({ start = pos + Vector(0, 0, 80), endpos = pos - Vector(0, 0, 400), mask = MASK_SOLID_BRUSHONLY })
	if tr.Hit and not tr.StartSolid then Seat(ent, tr.HitPos) end
end

-- Seats a standing piece placed before seating existed, once, on the ground under its middle.
local function Reseat(ent)
	local mid = ent:WorldSpaceCenter()
	local tr = util.TraceLine({ start = mid + Vector(0, 0, 60), endpos = mid - Vector(0, 0, 400), mask = MASK_SOLID_BRUSHONLY })
	if tr.Hit and not tr.StartSolid then
		ent:SetAngles(Angle(0, ent:GetAngles().y, 0))
		ent:SetPos(Vector(ent:GetPos().x, ent:GetPos().y, tr.HitPos.z))
		Seat(ent, ent:GetPos())
	end
	ent.TW_Seated = true
end

-- Places piece K of stage S round the post on the ground, clear of what stands there; false when there is no room
-- (no clear ground near the post's level at any of four turns).
local function Place(post, zone, s, k)
	local def = X.KINDS[zone.Kind].Stages[s][k]
	local base = (post.Cell or 0) * 47 % 360
	local wet = zone.Kind == "peat" and X.WET_DEPTH_PEAT or X.WET_DEPTH
	for n = 0, 4 * #ROOM_REACH - 1 do
		local try, r = n % 4, def.R * ROOM_REACH[math.floor(n / 4) + 1]
		local a = math.rad(base + def.A + try * 23)
		local at = post.Pos + Vector(math.cos(a) * r, math.sin(a) * r, 0)
		local tr = util.TraceLine({ start = at + Vector(0, 0, 150), endpos = at - Vector(0, 0, 450), mask = MASK_SOLID_BRUSHONLY })
		if tr.Hit and not tr.StartSolid and math.abs(tr.HitPos.z - post.Pos.z) < 120 and tr.HitNormal.z > 0.7 and WaterDepth(at.x, at.y, tr.HitPos.z) < wet then
			local ent = ents.Create("prop_physics")
			if not IsValid(ent) then return nil end
			ent:SetModel(def.Model)
			ent:SetAngles(Angle(0, base + def.A + def.Yaw + try * 23, 0))
			ent:SetPos(tr.HitPos)
			ent:Spawn()
			local ph = ent:GetPhysicsObject()
			if IsValid(ph) then ph:EnableMotion(false) end
			Seat(ent, tr.HitPos)
			if Blocked(ent) then
				ent:Remove()
			else
				ent:SetColor(Color(165, 155, 140)) -- weathered
				ent.TW_Rig, ent.TW_HP = zone, def.Big and X.HP_BIG or X.HP
				local effect = EffectData()
				effect:SetOrigin(ent:GetPos())
				util.Effect("ThumperDust", effect, true, true)
				return ent
			end
		end
	end
	return false
end

--- Wrecks a rig piece: it chars, burns and goes after WRECK_S.
function X.Wreck(ent)
	if not IsValid(ent) or ent.TW_Wrecked then return end
	local zone = ent.TW_Rig
	ent.TW_Wrecked, ent.TW_Rig = true, nil
	if zone then zone.QuietSince = CurTime() end
	ent:SetColor(Color(45, 40, 36))
	ent:Ignite(X.WRECK_S * 0.6)
	timer.Simple(X.WRECK_S, function() if IsValid(ent) then ent:Remove() end end)
end

--- The post fell or was retired: its rig burns.
function X.PostGone(post)
	local zone = X.Zones[post]
	if not zone then return end
	X.Zones[post] = nil
	for _, list in pairs(zone.Pieces) do for _, ent in pairs(list) do X.Wreck(ent) end end
end

-- A piece that stands: there and not wrecked.
local function Up(ent) return IsValid(ent) and not ent.TW_Wrecked end

local function Crew(post)
	local n = 0
	-- any soldier of the side at the post works it: its garrison, or a squad passing through
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		if squad.Base == post.Owner then
			for _, member in ipairs(squad.Members or {}) do
				if IsValid(member) and member:Health() > 0 and not member.Arch and member:GetPos():DistToSqr(post.Pos) < X.CREW_R * X.CREW_R then n = n + 1 end
			end
		end
	end
	return n
end

-- The next piece to place: the lowest stage with a missing piece that has room. Returns stage, k, or nil.
local function NextPiece(zone)
	for s, stage in ipairs(X.KINDS[zone.Kind].Stages) do
		for k = 1, #stage do
			if zone.Room[s][k] ~= false and not IsValid(zone.Pieces[s][k]) then return s, k end
		end
	end
end

local function Count(zone, s)
	local up, n = 0, 0
	for k = 1, #X.KINDS[zone.Kind].Stages[s] do
		if zone.Room[s][k] ~= false then n = n + 1 if Up(zone.Pieces[s][k]) then up = up + 1 end end
	end
	return up, n
end

local function Develop(post, ctx, now)
	local zone = X.Zones[post]
	if not zone then
		zone = { Kind = Kind(post), Pieces = {}, Room = {}, QuietSince = now, NextAt = 0, Stage = 0 }
		for s = 1, #X.KINDS[zone.Kind].Stages do zone.Pieces[s], zone.Room[s] = {}, {} end
		X.Zones[post] = zone
	end
	for _, list in pairs(zone.Pieces) do for _, ent in pairs(list) do if IsValid(ent) and not ent.TW_Seated and not ent.TW_Wrecked then Reseat(ent) end end end
	local s, side, i = TW.Sectors, post.Owner, post.Cell
	local w = TW.FortWhy
	local seen = w and w.Sightings and w.Sightings(ctx.Threats, post.Pos.x, post.Pos.y) or 0
	local loss = ctx.LossCh and TW.Field and TW.Field.At(ctx.LossCh, post.Pos.x, post.Pos.y, now) or 0
	local ok, key = X.Secure({ Enemy = s.EnemyAround(i, side), Seen = seen, Loss = loss, Frontier = (s.FacesEnemy or s.Frontier)(i, side), Quiet = now - zone.QuietSince })
	if not ok and key ~= "quiet" then zone.QuietSince = now end
	local was = zone.Stage
	zone.Stage = X.StageOf(zone, Up)
	if zone.Stage < was then TW.Notify(string.format("%s's %s loses its %s.", side:GetFactionName(), X.KINDS[zone.Kind].Name:lower(), X.KINDS[zone.Kind].Stages[was].Name)) end
	if not ok then zone.Why = key == "quiet" and Why("quiet", math.floor(now - zone.QuietSince), X.QUIET_S) or Why(key) return end
	local first = post.Keeper and post.Keeper.Members and post.Keeper.Members[1]
	if IsValid(first) and first.Arch then zone.Why = Why("horde") return end
	if now >= (zone.RoomAt or 0) then
		zone.RoomAt = now + X.ROOM_RETRY_S
		for s = 1, #zone.Room do zone.Room[s] = {} end
	end
	local ps, pk = NextPiece(zone)
	if not ps then zone.Why = Why("full") return end
	local crew = Crew(post)
	if crew == 0 then zone.Why = Why("crew") return end
	local cost = X.PIECE_COST[ps]
	local reserve = 0 -- a rig pays for itself: no reserve is kept back from it (upkeep keeps treasuries low)
	if (TW.Quota and TW.Quota.Free and TW.Quota.Free(side) or side:GetPoints()) < cost + reserve then zone.Why = Why("supply", cost) return end
	local up, n = Count(zone, ps)
	zone.Why = Why("build", X.KINDS[zone.Kind].Stages[ps].Name, up, n, crew)
	if now < zone.NextAt then return end
	zone.NextAt = now + X.PIECE_S
	local ent = Place(post, zone, ps, pk)
	if ent == false then zone.Room[ps][pk] = false return end
	if not ent then return end
	zone.Pieces[ps][pk] = ent
	side:SetPoints(side:GetPoints() - cost)
	local nowStage = X.StageOf(zone, Up)
	if nowStage > zone.Stage then
		zone.Stage = nowStage
		TW.Notify(string.format("%s builds a %s at its %s.", side:GetFactionName(), X.KINDS[zone.Kind].Stages[nowStage].Name, X.KINDS[zone.Kind].Name:lower()))
	end
end

function X.Think()
	local e, s = TW.Expand, TW.Sectors
	if not (e and s and s.N and s.N > 0) then return end
	local now, ctxs = CurTime(), {}
	if X.WetGen ~= e.Gen or next(X.SiteKind) == nil then X.Wet, X.WetGen = {}, e.Gen LayKinds(e.Sites) end -- a new layout: its cells are read afresh
	local withPost = {}
	for post, _ in pairs(X.Zones) do if not post:IsValid() then X.PostGone(post) end end
	for _, post in ipairs(e.Posts) do
		local side = post.Owner
		if IsValid(side) then
			withPost[post.Cell] = true
			ctxs[side] = ctxs[side] or (TW.FortWhy and TW.FortWhy.Context and TW.FortWhy.Context(side, now)) or { Threats = {} }
			Develop(post, ctxs[side], now)
		end
	end
	for _, i in ipairs(e.Sites) do
		if not withPost[i] then
			local owner = s.Owner[i]
			X.SiteWhy[i] = not IsValid(owner) and Why("none") or s.EnemyAround(i, owner) > 0 and Why("heldhot") or Why("held")
		end
	end
end

-- Clients ------------------------------------------------------------------------------------------------------------

local function Send()
	local e, s = TW.Expand, TW.Sectors
	if not (e and s and s.N and s.N > 0) then return end
	local rows, byCell = {}, {}
	for _, post in ipairs(e.Posts) do byCell[post.Cell] = post end
	for _, i in ipairs(e.Sites) do
		local post, owner = byCell[i], s.Owner[i]
		local zone = post and X.Zones[post]
		local kind = zone and zone.Kind or X.SiteKind[i] or X.KindOf(s.Parts and s.Parts[i], i, X.WetCell(i))
		local pos = post and post.Pos or s.Spot[i]
		if isvector(pos) and X.KINDS[kind] then -- every value checked before net.Start: a throw mid-message breaks the next sender's
			rows[#rows + 1] = { Pos = pos, Kind = kind, Stage = math.Clamp(zone and zone.Stage or -1, -1, 3),
				Owner = IsValid(owner) and owner or nil, Why = tostring(zone and zone.Why or X.SiteWhy[i] or ""),
				Rate = tonumber(post and X.Rate(post)) or 0 }
		end
	end
	if #rows > 63 then for k = #rows, 64, -1 do rows[k] = nil end end
	for _, row in ipairs(rows) do
		row.Name = row.Owner and tostring(row.Owner:GetFactionName()) or ""
		row.Color = row.Owner and row.Owner:GetFactionColor() or vector_origin
		if not isvector(row.Color) then row.Color = vector_origin end
	end
	net.Start("TW_Zones")
	net.WriteUInt(#rows, 6)
	for _, row in ipairs(rows) do
		net.WriteVector(row.Pos)
		net.WriteString(X.KINDS[row.Kind].Name)
		net.WriteInt(row.Stage, 4)
		net.WriteString(row.Name)
		net.WriteVector(row.Color)
		net.WriteString(row.Why)
		net.WriteFloat(row.Rate)
	end
	net.Broadcast()
end

if SERVER and util and util.AddNetworkString then util.AddNetworkString("TW_Zones") end
if timer and timer.Create then
	timer.Create("TW_Extract", X.EVERY, 0, function() if TW.CV.Enabled:GetBool() then X.Think() end end)
	timer.Create("TW_ExtractSend", X.SEND_S, 0, function() if TW.CV.Enabled:GetBool() then Send() end end)
end
if hook and hook.Add then
	hook.Add("EntityTakeDamage", "TW_Extract", function(ent, dmg)
		local zone = ent.TW_Rig
		if not zone then return end
		zone.QuietSince = CurTime()
		ent.TW_HP = (ent.TW_HP or X.HP) - dmg:GetDamage()
		if ent.TW_HP <= 0 then X.Wreck(ent) end
	end)
end

-- Every rig prop spawned once at map load: a model's first spawn also loads its break pieces, a freeze of up to two
-- seconds in a war. Precaching the model alone does not.
if hook and hook.Add then
	hook.Add("InitPostEntity", "TW_ExtractModels", function()
		local wanted = GetConVar and GetConVar("tw_preload")
		if wanted and not wanted:GetBool() then return end
		local seen = {}
		for _, kind in pairs(X.KINDS) do
			for _, stage in ipairs(kind.Stages) do
				for _, piece in ipairs(stage) do
					local ent = not seen[piece.Model] and util.IsValidModel(piece.Model) and ents.Create("prop_physics")
					seen[piece.Model] = true
					if ent and IsValid(ent) then
						ent:SetModel(piece.Model)
						ent:Spawn()
						ent:Remove()
					end
				end
			end
		end
	end)
end
