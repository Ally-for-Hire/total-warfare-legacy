-- Emplacements (TOTAL_WARFARE.md section 0, stroke A): a forward post whose cover is complete builds the emplacements
-- its doctrine lists (sh_doctrine.lua Nests), each manned by a soldier of the post's garrison (sv_expand.lua
-- E.GarrisonFor):
--   mg      a heavy machine gun facing the enemy: its gunner fires it (tw_soldier.lua WEAPONS.tw_hmg) at what he sees
--   mortar  a mortar pit: its gunner shells what any soldier of its side sees between MORTAR_MIN and MORTAR_MAX; each
--           shell is a TW.Blast (real damage to vehicles through the damage provider), never fired near a friend
--   dupe    a vehicle-library emplacement (a dupe with no engine, TW.Vehicles.Emplacements) pasted at the
--           post as a static unit of its side: its own crew aims and fires it like any vehicle; it takes one of the
--           map's vehicle slots (Gov.MaxUnits), so at most DUPES_PER_SIDE per side and only while a slot is free. A
--           faction's roster rows with role "static" name its own emplacements (any library dupe, a player's own or
--           a mobile one, which then never drives): they are built first, and even where the doctrine lists no dupe
--   aa      a SAM site: its gunner launches a Stinger (sv_infantry_missile.lua, the damage provider's warhead) at the nearest
--           hostile aircraft within AA_RANGE every AA_GAP s, AA_SHOT supply a missile. Built only by a side that has
--           had a hostile aircraft within AIR_SPOT of its HQ or a post in the last AIR_MEMORY s, and then first
-- Engineers: a post builds (and rebuilds a wrecked emplacement) only while a work crew of its side stands at it
-- (TW.Fort.Crew, the squads that dig its cover); a horde builds none.
-- Physical only: an emplacement is a prop that does nothing until a gunner walks to it; a blast on it, or its post
-- falling, destroys it; a dead gunner is replaced from the garrison.
-- Cost: one 1 s timer over the few emplacements; a mortar's targets are its side's soldiers' current enemies (no
-- entity queries), gathered once per side per pass.
TW = TW or {}
local Em = TW.Emplace or {}
TW.Emplace = Em

-- Out: distance from the post toward the enemy (negative: behind it); Pitch: the gun's tilt (a mortar tube points up);
-- Models: the first one installed is used; Bases: the mount it sits on (a crate for a gun, a plate for a mortar), the
-- first installed, resting on the ground with the gun seated on its top (Em.Bottom), never a gun in the air.
Em.KINDS = {
	mg = { Label = "machine-gun nest", Cost = 60, Out = 170, Pitch = 0, Weapon = "tw_hmg",
		Models = { "models/airboatgun.mdl", "models/props_combine/bunker_gun01.mdl" }, Bases = { "models/props_junk/wood_crate001a.mdl" } },
	mortar = { Label = "mortar pit", Cost = 90, Out = -150, Pitch = -60,
		Models = { "models/props_c17/canister01a.mdl", "models/props_junk/propane_tank001a.mdl" }, Bases = { "models/props_junk/wood_pallet001a.mdl" } },
	dupe = { Label = "gun emplacement", Cost = 150, Out = 320, Dupe = true }, -- Cost: the least it asks; the dupe's price is paid
	aa = { Label = "SAM site", Cost = 120, Out = -90, Pitch = -50, Air = true,
		Models = { "models/props_phx/amraam.mdl", "models/props_phx/misc/flakshell_big.mdl", "models/props_c17/canister02a.mdl" },
		Bases = { "models/props_junk/wood_crate002a.mdl", "models/props_junk/wood_crate001a.mdl" } },
}
Em.AA_RANGE, Em.AA_GAP, Em.AA_SHOT = 9000, 8, 10
Em.AIR_SPOT, Em.AIR_MEMORY = 9000, 600
Em.AirSeen = Em.AirSeen or {} -- [side] = when a hostile aircraft was last near its HQ or a post
Em.DUPES_PER_SIDE = 1
Em.SEAT_BACK, Em.SEAT_R = 46, 90 -- the gunner stands SEAT_BACK behind the gun and mans it within SEAT_R of that spot
Em.MORTAR_MIN, Em.MORTAR_MAX, Em.MORTAR_GAP = 700, 6000, 7
Em.MORTAR_FILLER = 0.8 -- kg: an 81 mm bomb
Em.SHELL_SPEED, Em.SCATTER, Em.SCATTER_MIN, Em.SAFE_R = 1400, 0.03, 50, 450
Em.WRECK_R = 140 -- a blast this close destroys an emplacement
Em.BUILD_EVERY = 5
Em.List = Em.List or {} -- { Post, Kind, Ent, Seat, Gunner, NextFire }

--- The emplacement kind a post builds next: the first of Kinds (its doctrine's list, repeats allowed) it lacks, once its
--- cover is complete (Pieces >= Cap) and its side can pay. Built: { [kind] = count standing }. Nil: nothing now.
function Em.Next(kinds, built, pieces, cap, points)
	if pieces < cap then return nil end
	local wanted = {}
	for _, kind in ipairs(kinds or {}) do
		wanted[kind] = (wanted[kind] or 0) + 1
		if (built[kind] or 0) < wanted[kind] then
			local def = Em.KINDS[kind]
			return def and points >= def.Cost and kind or nil
		end
	end
end

--- The garrison member to man an emplacement: alive, a man with a gun (not a creature, not anti-armour), not already
--- at another emplacement (Taken). Nil: none.
function Em.PickGunner(members, taken)
	for _, member in ipairs(members or {}) do
		if IsValid(member) and member:Health() > 0 and member.Man and not member.Arch and not member.TW_AT and not member.TW_Cargo and not taken[member] then
			return member
		end
	end
end

local function Near2D(a, b, r) local dx, dy = a.x - b.x, a.y - b.y return dx * dx + dy * dy < r * r end

--- Where a mortar at Pos fires: the nearest of Spotted (positions its side's soldiers see) between MORTAR_MIN and
--- MORTAR_MAX of it with no friend (Friends: positions) within SAFE_R. Returns the position and its distance, or nil.
function Em.MortarTarget(pos, spotted, friends)
	local best, bestDist = nil, math.huge
	for _, spot in ipairs(spotted) do
		local dx, dy = spot.x - pos.x, spot.y - pos.y
		local dist = math.sqrt(dx * dx + dy * dy)
		if dist >= Em.MORTAR_MIN and dist <= Em.MORTAR_MAX and dist < bestDist then
			local clear = true
			for _, friend in ipairs(friends) do if Near2D(friend, spot, Em.SAFE_R) then clear = false break end end
			if clear then best, bestDist = spot, dist end
		end
	end
	return best, best and bestDist
end

--- How far a mortar shell may land from its aim at Dist: a share of the range, never less than SCATTER_MIN.
function Em.Scatter(dist) return math.max(Em.SCATTER_MIN, dist * Em.SCATTER) end

local function ModelOf(models)
	for _, model in ipairs(models or {}) do if util.IsValidModel(model) then return model end end
end

--- How far below its origin a prop with bounds Mins, Maxs reaches when tilted to Pitch (degrees, Source: negative
--- raises the nose): set its origin that high over a surface and it rests on it.
function Em.Bottom(mins, maxs, pitch)
	local radians = math.rad(pitch)
	local sinP, cosP = math.sin(radians), math.cos(radians)
	local low = math.huge
	for _, x in ipairs({ mins.x, maxs.x }) do
		for _, z in ipairs({ mins.z, maxs.z }) do low = math.min(low, -x * sinP + z * cosP) end
	end
	return -low
end

local function Release(rec)
	local gunner = rec.Gunner
	rec.Gunner = nil
	if IsValid(gunner) and gunner.Man then gunner:Man(nil) gunner:Seat(nil) end
end

--- The vehicle-library emplacement Side builds next, or nil: one installed, a vehicle slot free on the map (Count and
--- Cap: live units and queued pastes, the governor's ceiling), fewer than DUPES_PER_SIDE of its own, and the price.
function Em.DupePick(choices, count, cap, own, points, price)
	if count >= cap or own >= Em.DUPES_PER_SIDE then return nil end
	for _, entry in ipairs(choices) do if points >= price(entry) then return entry end end
end

--- The library entries a faction names as its emplacements (roster rows with role "static"), in roster order.
function Em.FactionDupes(faction, library)
	local out = {}
	for _, row in ipairs(faction and faction.Roster or {}) do
		local entry = row.Role == "static" and library[row.Entry]
		if entry then out[#out + 1] = entry end
	end
	return out
end

--- The emplacements a post of this side builds: its doctrine's list, with a dupe added when its faction names one,
--- and a SAM site first while Air (a hostile aircraft seen lately). A doctrine that builds nothing (a horde) stays so.
function Em.NestsFor(nests, ownDupes, air)
	if #nests == 0 and #ownDupes == 0 then return nests end
	local hasDupe, hasAA = false, false
	for _, kind in ipairs(nests) do hasDupe, hasAA = hasDupe or kind == "dupe", hasAA or kind == "aa" end
	if (hasDupe or #ownDupes == 0) and (hasAA or not air) then return nests end
	local out = { unpack(nests) }
	if air and not hasAA then table.insert(out, 1, "aa") end
	if not hasDupe and #ownDupes > 0 then out[#out + 1] = "dupe" end
	return out
end

--- The aircraft a SAM site at Pos fires at: the nearest target that Hostile(t) and Air(t.P) within AA_RANGE, or nil.
function Em.AATarget(pos, targets, hostile, air)
	local best, bestSqr = nil, Em.AA_RANGE * Em.AA_RANGE
	for _, target in ipairs(targets or {}) do
		local p = target.P
		if p then
			local distSqr = (p.x - pos.x) ^ 2 + (p.y - pos.y) ^ 2 + (p.z - pos.z) ^ 2
			if distSqr < bestSqr and hostile(target) and air(p) then best, bestSqr = target, distSqr end
		end
	end
	return best
end

--- True when Side saw a hostile aircraft within AIR_MEMORY of Now.
function Em.AirThreat(side, now) local seen = Em.AirSeen[side] return seen ~= nil and now - seen < Em.AIR_MEMORY end

local function OwnDupes(side)
	local factions, vehicles = TW.FactionData, TW.Vehicles
	local faction = factions and factions.ByName(side:GetFactionName())
	return Em.FactionDupes(faction, vehicles and vehicles.Library or {})
end

Em.OwnDupes = OwnDupes

local function BuildDupe(post, yaw)
	local owner, vehicles, units = post.Owner, TW.Vehicles, TW.Units
	if not (vehicles and units and vehicles.Emplacements) then return end
	local own = 0
	for _, rec in ipairs(Em.List) do if rec.Kind == "dupe" and rec.Post.Owner == owner then own = own + 1 end end
	local cap = TW.Gov and TW.Gov.MaxUnits and TW.Gov.MaxUnits() or TW.CV.MaxUnits:GetInt()
	local choices = OwnDupes(owner)
	if #choices == 0 then choices = vehicles.Emplacements() end -- none named: the installed emplacements
	local entry = Em.DupePick(choices, units.Count() + #vehicles.Queue, cap, own, owner:GetPoints(), vehicles.Price)
	if not entry then return end
	local price = vehicles.Price(entry)
	local radians = math.rad(yaw)
	local def = Em.KINDS.dupe
	local at = Vector(post.Pos.x + math.cos(radians) * def.Out, post.Pos.y + math.sin(radians) * def.Out, post.Pos.z)
	local rec = { Post = post, Kind = "dupe", Entry = entry, NextFire = 0 }
	Em.List[#Em.List + 1] = rec
	owner:SetPoints(owner:GetPoints() - price)
	vehicles.Enqueue({ Base = owner, Entry = entry, Yaw = yaw, At = at,
		OnSpawned = function(items, controllers)
			local unit = units.Create(owner, entry, items, controllers)
			if not unit then return end
			unit.Static, rec.Unit = true, unit
			TW.Notify(string.format("%s emplaces a %s at a forward post.", owner:GetFactionName(), tostring(entry.Name)))
		end,
		OnFail = function()
			rec.Failed = true
			if IsValid(owner) then owner:SetPoints(owner:GetPoints() + price) end
		end })
end

local function Build(post, kind, yaw)
	if kind == "dupe" then return BuildDupe(post, yaw) end
	local def = Em.KINDS[kind]
	local model = ModelOf(def.Models)
	if not model then return end
	local radians = math.rad(yaw)
	local dirX, dirY = math.cos(radians), math.sin(radians)
	local x, y = post.Pos.x + dirX * def.Out, post.Pos.y + dirY * def.Out
	local ground = TW.Units.GroundAt(x, y, post.Pos.z)
	if not ground or TW.Units.Wet(x, y, ground, true) then return end
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return end
	ent:SetModel(model)
	local seat = ground -- the surface the gun sits on: its mount's top, else the ground
	local baseModel = ModelOf(def.Bases)
	if baseModel then
		local base = ents.Create("prop_physics")
		if IsValid(base) then
			base:SetModel(baseModel)
			local mins, maxs = base:OBBMins(), base:OBBMaxs()
			base:SetPos(Vector(x, y, ground - mins.z))
			base:SetAngles(Angle(0, yaw, 0))
			base:Spawn()
			local basePh = base:GetPhysicsObject()
			if IsValid(basePh) then basePh:EnableMotion(false) end
			base:SetNW2Bool("TW_Fort", true)
			ent:DeleteOnRemove(base) -- the mount goes with its gun (a wreck, the post falling, the war's end)
			ent.TW_Mount = base
			seat = ground + maxs.z - mins.z
		end
	end
	ent:SetPos(Vector(x, y, seat + Em.Bottom(ent:OBBMins(), ent:OBBMaxs(), def.Pitch)))
	ent:SetAngles(Angle(def.Pitch, yaw, 0))
	ent:Spawn()
	local ph = ent:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	ent:SetNW2Bool("TW_Fort", true) -- the war map draws it with the forts (cl_warmap.lua)
	local owner = post.Owner
	local tint = TW.FactionData and TW.FactionData.Tint(owner) -- none for a faction in its own colours (sh_factions.lua)
	if tint then ent:SetColor(tint) end
	local rec = { Post = post, Kind = kind, Ent = ent, Seat = Vector(x - dirX * Em.SEAT_BACK, y - dirY * Em.SEAT_BACK, ground + 4), NextFire = 0 }
	ent.TW_Nest = rec
	Em.List[#Em.List + 1] = rec
	owner:SetPoints(owner:GetPoints() - def.Cost)
	TW.Notify(string.format("%s digs in a %s at a forward post.", owner:GetFactionName(), def.Label))
end

--- Each forward post builds the next emplacement its doctrine wants once its cover is complete.
-- Marks each side that has a hostile aircraft within AIR_SPOT of its HQ or one of its posts (Em.AirSeen).
local function WatchAir(now, posts)
	local inf = TW.Infantry
	if not (inf and inf.ATTargets and inf.ATAirborne) then return end
	local spotSqr = Em.AIR_SPOT * Em.AIR_SPOT
	for _, target in ipairs(inf.ATTargets(now)) do
		local p = target.P
		if p and inf.ATAirborne(p) then
			for _, side in ipairs(TW.ActiveBases()) do
				local near = side:GetPos():DistToSqr(p) < spotSqr
				for _, post in ipairs(posts) do if not near and post.Owner == side and post.Pos:DistToSqr(p) < spotSqr then near = true end end
				if near and inf.ATHostile({ Base = side }, target) then Em.AirSeen[side] = now end
			end
		end
	end
end

-- The work crew at a post (TW.Fort.Crew): engineers build and rebuild its emplacements; a horde builds none.
function Em.CrewAt(post, fort, expand)
	local inf = TW.Infantry
	local crew = inf and fort.Crew(inf.Squads or {}, post.Owner, post.Pos, expand.POST_R + 300, TW.BasesHostile)
	local kindDef = crew and inf.Kinds and inf.Kinds[crew.Kind]
	return crew and not (kindDef and kindDef.Swarm)
end

function Em.BuildPass()
	local expand, fort, sectors = TW.Expand, TW.Fort, TW.Sectors
	if not (expand and fort and sectors) then return end
	local now = CurTime()
	WatchAir(now, expand.Posts)
	for _, post in ipairs(expand.Posts) do
		local owner = post.Owner
		local profile = IsValid(owner) and TW.Doctrine and TW.Doctrine.Of(owner)
		local nests = profile and profile.Nests and Em.NestsFor(profile.Nests, OwnDupes(owner), Em.AirThreat(owner, now)) or {}
		if #nests > 0 and Em.CrewAt(post, fort, expand) then
			local built = {}
			for _, rec in ipairs(Em.List) do if rec.Post == post then built[rec.Kind] = (built[rec.Kind] or 0) + 1 end end
			local pieces = fort.Pieces[post]
			local kind = Em.Next(nests, built, pieces and #pieces or 0, expand.PER_POST, owner:GetPoints())
			local yaw = kind and sectors.OutwardYaw(post.Cell, owner)
			if yaw then Build(post, kind, yaw) end
		end
	end
end

-- Positions each side's soldiers see an enemy at, and where each side's soldiers stand (reused per pass).
local Spotted, Friends = {}, {}
local function Gather(side)
	local spotted, friends = Spotted[side], Friends[side]
	if spotted then return spotted, friends end
	spotted, friends = {}, {}
	Spotted[side], Friends[side] = spotted, friends
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		local hostile = TW.BasesHostile(squad.Base, side)
		for _, member in ipairs(squad.Members or {}) do
			if IsValid(member) then
				if not hostile then friends[#friends + 1] = member:GetPos() end
				local enemy = squad.Base == side and member.Enemy
				if IsValid(enemy) then spotted[#spotted + 1] = enemy:GetPos() end
			end
		end
	end
	return spotted, friends
end

local DOWN = Vector(0, 0, 900)
local function Shell(rec, gunner, target, dist, now)
	rec.NextFire = now + Em.MORTAR_GAP * (0.85 + math.random() * 0.3)
	local ent = rec.Ent
	ent:EmitSound("weapons/mortar/mortar_fire1.wav", 95)
	local miss, angle = Em.Scatter(dist) * math.sqrt(math.random()), math.random() * 2 * math.pi
	local aim = Vector(target.x + math.cos(angle) * miss, target.y + math.sin(angle) * miss, target.z)
	local flight = 1.5 + dist / Em.SHELL_SPEED
	timer.Simple(math.max(0, flight - 1.2), function() sound.Play("weapons/mortar/mortar_shell_incomming1.wav", aim, 90) end)
	timer.Simple(flight, function()
		local tr = util.TraceLine({ start = aim + Vector(0, 0, 400), endpos = aim - DOWN, mask = MASK_SOLID_BRUSHONLY })
		TW.Boom(tr.Hit and tr.HitPos or aim, Em.MORTAR_FILLER, IsValid(gunner) and gunner or game.GetWorld())
	end)
end

Em.Shell = Shell -- the live probe fires one (sv_live.lua emplace)

-- A SAM site's gunner launches a Stinger at the nearest hostile aircraft in range, paid from its side's supply.
local function Launch(rec, gunner, now)
	local inf, owner, keeper = TW.Infantry, rec.Post.Owner, rec.Post.Keeper
	if not (inf and inf.LaunchMissile and keeper and owner:GetPoints() >= Em.AA_SHOT) then return end
	local target = Em.AATarget(rec.Ent:GetPos(), inf.ATTargets(now), function(t) return inf.ATHostile(keeper, t) end, inf.ATAirborne)
	if not target then return end
	rec.NextFire = now + Em.AA_GAP
	gunner:SetAngles(Angle(0, (target.P - gunner:GetPos()):Angle().y, 0))
	if inf.LaunchMissile(gunner, target, "direct", "air", "far") then owner:SetPoints(owner:GetPoints() - Em.AA_SHOT) end
end
Em.Launch = Launch

--- One pass: every emplacement keeps a gunner from its post's garrison; a manned gun fires, a manned mortar shells.
function Em.Think(now)
	for side in pairs(Spotted) do Spotted[side], Friends[side] = nil, nil end
	for i = #Em.List, 1, -1 do -- a gun emplacement destroyed, or a paste that failed: the post may build again
		local rec = Em.List[i]
		if rec.Kind == "dupe" and (rec.Failed or (rec.Unit and not rec.Unit.Alive)) then table.remove(Em.List, i) end
	end
	local taken = {}
	for _, rec in ipairs(Em.List) do if IsValid(rec.Gunner) and rec.Gunner:Health() > 0 then taken[rec.Gunner] = true end end
	for _, rec in ipairs(Em.List) do
		if rec.Kind == "dupe" then goto nextRec end -- its own crew fights it (not "continue": a GMod keyword)
		local keeper = rec.Post.Keeper
		local gunner = rec.Gunner
		local members = keeper and keeper.Members
		if IsValid(gunner) and not (gunner:Health() > 0 and members and table.HasValue(members, gunner)) then Release(rec) gunner = nil end
		if not IsValid(gunner) then
			gunner = Em.PickGunner(members, taken)
			if gunner then rec.Gunner, taken[gunner] = gunner, true gunner:Seat(rec.Seat) end
		end
		if IsValid(gunner) and IsValid(rec.Ent) then
			local manned = Near2D(gunner:GetPos(), rec.Seat, Em.SEAT_R)
			local def = Em.KINDS[rec.Kind]
			gunner:Man(manned and def.Weapon or nil)
			local enemy = manned and gunner.Enemy
			if def.Weapon and IsValid(enemy) then -- the gun turns with its gunner's aim
				local to = enemy:GetPos() - rec.Ent:GetPos()
				rec.Ent:SetAngles(Angle(def.Pitch, to:Angle().y, 0))
			elseif rec.Kind == "mortar" and manned and now >= rec.NextFire then
				local spotted, friends = Gather(rec.Post.Owner)
				local target, dist = Em.MortarTarget(rec.Ent:GetPos(), spotted, friends)
				if target then Shell(rec, gunner, target, dist, now) end
			elseif def.Air and manned and now >= rec.NextFire then
				Launch(rec, gunner, now)
			end
		end
		::nextRec::
	end
end

--- The emplacements of a fallen or removed post go with it.
function Em.PostGone(post)
	for i = #Em.List, 1, -1 do
		local rec = Em.List[i]
		if rec.Post == post then
			table.remove(Em.List, i)
			Release(rec)
			if IsValid(rec.Ent) then rec.Ent:Remove() end -- a gun emplacement (dupe) stays and fights on as a unit of its side
		end
	end
end

--- A blast within WRECK_R of an emplacement destroys it (TW.Blast, sv_strike.lua).
function Em.Wreck(pos)
	for i = #Em.List, 1, -1 do
		local rec = Em.List[i]
		if IsValid(rec.Ent) and rec.Ent:GetPos():DistToSqr(pos) < Em.WRECK_R * Em.WRECK_R then
			table.remove(Em.List, i)
			Release(rec)
			rec.Ent:Remove()
		end
	end
end

if timer and timer.Create then
	local nextBuild = 0
	timer.Create("TW_Emplace", 1, 0, function()
		if not TW.CV.Enabled:GetBool() then return end
		local now = CurTime()
		if now >= nextBuild then nextBuild = now + Em.BUILD_EVERY Em.BuildPass() end
		if #Em.List > 0 then Em.Think(now) end
	end)
end
if hook and hook.Add then
	hook.Add("EntityRemoved", "TW_Emplace", function(ent)
		local rec = ent.TW_Nest
		if not rec then return end
		for i, other in ipairs(Em.List) do if other == rec then table.remove(Em.List, i) Release(rec) return end end
	end)
end
