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

-- Out: distance from the post toward the enemy (negative: behind it). A prop kind is built from its parts
-- (sv_emplace_parts.lua) in STAGES stages, one each build pass while a crew stands at the post: cover, the weapon on its
-- stand (now it can be manned), then its kit. Every part rests on the ground or on the part under it (Em.Bottom).
Em.KINDS = {
	mg = { Label = "machine-gun nest", Cost = 15, Out = 170, Weapon = "tw_hmg" },
	mortar = { Label = "mortar pit", Cost = 22, Out = -150 },
	dupe = { Label = "gun emplacement", Cost = 30, Out = 320, Dupe = true }, -- Cost: the least it asks; the dupe's price is paid
	aa = { Label = "SAM site", Cost = 30, Out = -90, Air = true },
}
Em.STAGES = 3
Em.AA_RANGE, Em.AA_GAP, Em.AA_SHOT = 9000, 8, 5
Em.AIR_SPOT, Em.AIR_MEMORY = 9000, 600
Em.AirSeen = Em.AirSeen or {} -- [side] = when a hostile aircraft was last near its HQ or a post
Em.DUPES_PER_SIDE = 1
Em.SEAT_BACK, Em.SEAT_R = 46, 90 -- the gunner stands SEAT_BACK behind the gun and mans it within SEAT_R of that spot
Em.MORTAR_MIN, Em.MORTAR_MAX, Em.MORTAR_GAP = 700, 6000, 7
Em.MORTAR_FILLER = 0.8 -- kg: an 81 mm bomb
Em.SHELL_SPEED, Em.SCATTER, Em.SCATTER_MIN, Em.SAFE_R = 1400, 0.03, 50, 450
Em.WRECK_R = 140 -- a blast this close destroys an emplacement
Em.BUILD_EVERY = 5
Em.SETTLE = 3 -- s a pasted emplacement settles on the ground before every part is frozen where it lies

--- Freezes every part of a pasted emplacement (Items: its entities): it never drives, and a loose part would roll away.
function Em.Freeze(items)
	local frozen = 0
	for _, ent in pairs(items or {}) do
		local ph = IsValid(ent) and ent:GetPhysicsObject()
		if ph and IsValid(ph) then
			ph:EnableMotion(false)
			frozen = frozen + 1
		end
	end
	return frozen
end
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
		if IsValid(member) and member:Health() > 0 and member.Man and not member.Arch and not member.TW_AT and not member.TW_Cargo and not member.TW_Seat
			and not taken[member] then -- a seated member has a job already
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

-- Takes a prop emplacement down: its gunner stands up and every part goes (a gun emplacement, a dupe, has none).
local function Clear(rec)
	Release(rec)
	for _, job in pairs(rec.Jobs or {}) do if TW.Haul then TW.Haul.Retire(job.Ent, "nest gone") end end -- parts on their way are lost
	for _, part in ipairs(rec.Parts or {}) do if IsValid(part) then part:Remove() end end
	local mount = IsValid(rec.Ent) and rec.Ent.TW_Mount -- one built before the parts
	if IsValid(mount) then mount:Remove() end
	if IsValid(rec.Ent) then rec.Ent:Remove() end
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
	local entry = Em.DupePick(choices, units.Count() + #vehicles.Queue, cap, own, (TW.Quota and TW.Quota.Free and TW.Quota.Free(owner) or owner:GetPoints()), vehicles.Price)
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
			timer.Simple(Em.SETTLE, function() Em.Freeze(items) end)
			if TW.Tell then TW.Tell("gun_emplaced", { Side = owner, What = tostring(entry.Name), Pos = at }) end
		end,
		OnFail = function()
			rec.Failed = true
			if IsValid(owner) then owner:SetPoints(owner:GetPoints() + price) end
		end })
end

-- The same post always gets the same layout; a side builds in its faction's materials.
local function SeedOf(post) return math.floor(math.abs(post.Pos.x) / 64) + math.floor(math.abs(post.Pos.y) / 64) end
local function LookOf(side)
	local factions = TW.FactionData
	local faction = factions and factions.ByName and factions.ByName(side:GetFactionName())
	return faction and faction.Look
end

-- The weapon stage done: the weapon arms the nest (rec.Ent, the gunner's) and makes it a work a blast can wreck; a weapon
-- that could not be placed takes the emplacement down. Returns whether the nest stands.
local function Arm(rec)
	local post = rec.Post
	if not IsValid(rec.Ent) then
		for k = #Em.List, 1, -1 do if Em.List[k] == rec then table.remove(Em.List, k) end end
		Clear(rec)
		return false
	end
	if TW.Works then TW.Works.Add("nest", rec.Ent, post, post.Owner, rec.Parts) end -- flagged for the war map with its parts
	if TW.Tell then TW.Tell("nest_built", { Side = post.Owner, What = Em.KINDS[rec.Kind].Label, Pos = rec.Ent:GetPos() }) end
	return true
end

-- Whether every part of the stage being built is fixed or given up (rec.Skip: no ground for it, or lost on its way).
local function StageDone(rec)
	for i, part in ipairs(rec.Plan) do
		if part.Stage == rec.Stage and not (rec.Placed[i] or rec.Skip and rec.Skip[i]) then return false end
	end
	return true
end

--- Whether a prop emplacement still has work to do: a stage to start, or (hauled) parts of this one not yet fixed.
function Em.Rising(rec)
	return rec.Stage < Em.STAGES or (rec.Jobs ~= nil and not StageDone(rec))
end

-- A hauled part is fixed (sv_haul.lua): it is the nest's now, and a part may stand on it.
local function Placed(rec, i, part, ent, x, y, z)
	if not IsValid(ent) then return end
	rec.Placed[i] = { X = x, Y = y, Top = z + ent:OBBMaxs().z }
	rec.Parts[#rec.Parts + 1] = ent
	ent.TW_Nest = rec
	if part.Weapon then rec.Ent, rec.Pitch = ent, part.Pitch end
end

--- With tw_haul on as the nest started (rec.Jobs), its parts are brought as wall pieces are (TW.Fort.Build): each part
--- of the stage is bought at its side's nearest supply point (TW.Fort.Depot) in the hands of a crew member standing there
--- (TW.Fort.DepotHand), carried to where the layout puts it and fixed by him. A part waits for the one it stands on, a
--- stage for the last, and the weapon stage done arms the nest. Nothing is bought with no man at the supply point.
function Em.Bring(rec)
	local haul, fort, inf, units = TW.Haul, TW.Fort, TW.Infantry, TW.Units
	if not (haul and fort and inf) then return end
	local placed, jobs = rec.Placed, rec.Jobs
	rec.Skip = rec.Skip or {}
	local skip = rec.Skip
	for i, job in pairs(jobs) do
		if job.Done then jobs[i] = nil if not placed[i] then skip[i] = true end end -- lost on its way: given up
	end
	if StageDone(rec) then
		if rec.Stage == 2 and not Arm(rec) then return end
		if rec.Stage >= Em.STAGES then return end
		rec.Stage = rec.Stage + 1
	end
	local post = rec.Post
	local owner, expand = post.Owner, TW.Expand
	local crew = fort.Crew(inf.Squads or {}, owner, post.Pos, (expand and expand.POST_R or 0) + 300, TW.BasesHostile, haul.Able)
	if not crew then return end
	local hands = {}
	for _, man in ipairs(crew.Members) do if haul.Able(man) and not haul.ByMan[man] then hands[#hands + 1] = man end end
	local c, s = math.cos(math.rad(rec.Yaw)), math.sin(math.rad(rec.Yaw))
	for i, part in ipairs(rec.Plan) do
		local below = part.On and placed[part.On]
		local open = part.Stage == rec.Stage and not (placed[i] or skip[i] or jobs[i]) -- this stage's, not yet seen to
		if open and part.On and skip[part.On] then skip[i] = true
		elseif open and (not part.On or below) then
			local x, y = rec.X + c * part.F - s * part.S, rec.Y + s * part.F + c * part.S
			if below then x, y = below.X, below.Y end
			local base = below and below.Top or units.GroundAt(x, y, rec.Z + 40)
			if not (base and (below or not units.Wet(x, y, base, true))) then skip[i] = true
			else
				local dx, dy, dz = fort.Depot(owner, x, y)
				local hand = fort.DepotHand(haul, owner, hands, Vector(dx, dy, dz))
				if not hand then return end -- nobody there yet (one is on his way), or the side has its cap on the way
				local ent = ents.Create("prop_physics")
				if not IsValid(ent) then return end
				ent:SetModel(part.Model)
				local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
				local z = base + Em.Bottom(mins, maxs, part.Pitch)
				ent:SetPos(Vector(dx, dy, dz + Em.Bottom(mins, maxs, 0) + 2))
				ent:SetAngles(Angle(0, rec.Yaw + part.Yaw, 0))
				ent:Spawn()
				ent.PhysgunDisabled, ent.DoNotDuplicate = true, true
				fort.MarkPiece(ent, post)
				local job = haul.Start(ent, owner, post, hand, Vector(x, y, z), Angle(part.Pitch, rec.Yaw + part.Yaw, 0),
					function(fixed) Placed(rec, i, part, fixed, x, y, z) end)
				if not job then ent:Remove() return end
				jobs[i] = job
				for k = #hands, 1, -1 do if hands[k] == hand then table.remove(hands, k) end end
			end
		end
	end
end

--- Raises the next stage of a prop emplacement: each part of that stage comes up out of the ground (TW.Fort.Rise) where
--- the layout puts it, or onto the part it stands on; the weapon stage arms it (Arm). A nest started with tw_haul on is
--- brought by hand instead (Em.Bring).
function Em.Raise(rec)
	if rec.Jobs then return Em.Bring(rec) end
	rec.Stage = rec.Stage + 1
	local c, s = math.cos(math.rad(rec.Yaw)), math.sin(math.rad(rec.Yaw))
	local placed, units, fort = rec.Placed, TW.Units, TW.Fort
	for i, part in ipairs(rec.Plan) do
		local below = part.On and placed[part.On]
		if part.Stage == rec.Stage and (not part.On or below) then
			local x, y = rec.X + c * part.F - s * part.S, rec.Y + s * part.F + c * part.S
			if below then x, y = below.X, below.Y end
			local base = below and below.Top or units.GroundAt(x, y, rec.Z + 40)
			local ent = base and (below or not units.Wet(x, y, base, true)) and ents.Create("prop_physics")
			if IsValid(ent) then
				ent:SetModel(part.Model)
				local z = base + Em.Bottom(ent:OBBMins(), ent:OBBMaxs(), part.Pitch)
				ent:SetPos(Vector(x, y, z))
				ent:SetAngles(Angle(part.Pitch, rec.Yaw + part.Yaw, 0))
				ent:Spawn()
				local ph = ent:GetPhysicsObject()
				if IsValid(ph) then ph:EnableMotion(false) end
				ent.PhysgunDisabled, ent.DoNotDuplicate = true, true
				placed[i] = { X = x, Y = y, Top = z + ent:OBBMaxs().z }
				rec.Parts[#rec.Parts + 1] = ent
				ent.TW_Nest = rec -- every part is the nest's: none breaks alone, and one removed takes the nest down
				if part.Weapon then rec.Ent, rec.Pitch = ent, part.Pitch end
				if fort and fort.Rise then fort.Rise(ent, x, y, z) end
			end
		end
	end
	if rec.Stage == 2 then Arm(rec) end
end

-- A model's bounds as plain tables, measured once on a prop that is removed at once.
local Measured = {}
local function ModelBounds(model)
	local known = Measured[model]
	if known ~= nil then return known or nil end
	local probe = ents.Create("prop_physics")
	local out = false
	if IsValid(probe) then
		probe:SetModel(model)
		local mins, maxs = probe:OBBMins(), probe:OBBMaxs()
		out = { mins = { x = mins.x, y = mins.y, z = mins.z }, maxs = { x = maxs.x, y = maxs.y, z = maxs.z } }
		probe:Remove()
	end
	Measured[model] = out
	return out or nil
end
Em.ModelBounds = ModelBounds

-- Whether Model is installed, without loading it in this tick: util.IsValidModel loads a cold model (1-5 s on a
-- dedicated server) and a layout asks about several. A model with no cached answer (TW.Fort.Valid) counts as absent for
-- this pass; the job "emplace_models" asks the engine, one model per slice, and a later pass has the answer.
local Waiting = {}
function Em.Known(model)
	local fort = TW.Fort
	if not (fort and fort.Valid and fort.Installed and TW.Job) then return util.IsValidModel(model) end
	local known = fort.Valid[model]
	if known ~= nil then return known end
	if not Waiting[model] then
		Waiting[model] = true
		Waiting[#Waiting + 1] = model
	end
	if not (TW.JobRunning and TW.JobRunning("emplace_models")) then
		TW.Job("emplace_models", function()
			while #Waiting > 0 do
				local asking = table.remove(Waiting, 1)
				if TW.JobNote then TW.JobNote("model check " .. asking) end
				fort.Installed(asking)
				Waiting[asking] = nil
				if TW.Yield then TW.Yield() end
			end
		end)
	end
	return false
end

local function Build(post, kind, yaw)
	if kind == "dupe" then return BuildDupe(post, yaw) end
	local def, layout = Em.KINDS[kind], TW.EmplaceParts
	local parts = layout and layout.Layout(kind, LookOf(post.Owner), SeedOf(post), Em.Known, ModelBounds) or {}
	if #parts == 0 then return end
	local radians = math.rad(yaw)
	local dirX, dirY = math.cos(radians), math.sin(radians)
	local x, y = post.Pos.x + dirX * def.Out, post.Pos.y + dirY * def.Out
	local ground = TW.Units.GroundAt(x, y, post.Pos.z)
	if not ground or TW.Units.Wet(x, y, ground, true) then return end
	local rec = { Post = post, Kind = kind, Plan = parts, Parts = {}, Placed = {}, Stage = 0, X = x, Y = y, Z = ground, Yaw = yaw,
		Seat = Vector(x - dirX * Em.SEAT_BACK, y - dirY * Em.SEAT_BACK, ground + 4), NextFire = 0,
		Jobs = TW.Haul and TW.Haul.On() and {} or nil } -- tw_haul on as it starts: brought by hand (Em.Bring)
	Em.List[#Em.List + 1] = rec
	post.Owner:SetPoints(post.Owner:GetPoints() - def.Cost)
	Em.Raise(rec)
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

-- post.NestWhy: why the last pass built nothing at a post (nil after it started one), for the tools that read the war.
function Em.BuildPass()
	local expand, fort, sectors = TW.Expand, TW.Fort, TW.Sectors
	if not (expand and fort and sectors) then return end
	local now = CurTime()
	WatchAir(now, expand.Posts)
	for _, post in ipairs(expand.Posts) do
		local owner = post.Owner
		local profile = IsValid(owner) and TW.Doctrine and TW.Doctrine.Of(owner)
		local nests = profile and profile.Nests and Em.NestsFor(profile.Nests, OwnDupes(owner), Em.AirThreat(owner, now)) or {}
		post.NestWhy = #nests == 0 and "its doctrine builds no emplacements" or "no work crew at the post"
		if #nests > 0 and Em.CrewAt(post, fort, expand) then
			local built, rising = {}, nil
			for _, rec in ipairs(Em.List) do
				if rec.Post == post then
					built[rec.Kind] = (built[rec.Kind] or 0) + 1
					if rec.Stage and Em.Rising(rec) then rising = rec end
				end
			end
			if rising then Em.Raise(rising) post.NestWhy = nil goto nextPost end -- the crew finishes one before it starts the next
			local pieces = fort.Pieces[post]
			local have, cap, points = pieces and #pieces or 0, fort.Cap(post, expand.PER_POST), TW.Quota and TW.Quota.Free and TW.Quota.Free(owner) or owner:GetPoints()
			-- complete = as long as the post's open ground lets its wall be; faces the ground its side does not hold, else the nearest enemy
			local kind = Em.Next(nests, built, have, cap, points)
			local yaw = kind and (sectors.OutwardYaw(post.Cell, owner) or fort.EnemyYaw(owner, post.Pos))
			if yaw then post.NestWhy = nil Build(post, kind, yaw)
			else
				post.NestWhy = have < cap and string.format("cover %d of %d", have, cap) or kind and "no enemy to face"
					or string.format("nothing to build or pay for with %d free", points)
			end
		end
		::nextPost::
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
		if rec.Kind == "dupe" or not IsValid(rec.Ent) then goto nextRec end -- a dupe's own crew fights it; a nest going up has no weapon yet (not "continue": a GMod keyword)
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
				rec.Ent:SetAngles(Angle(rec.Pitch or 0, to:Angle().y, 0))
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
			if TW.Works then TW.Works.Lose(rec.Ent, "retired") end
			Clear(rec) -- a gun emplacement (dupe) has no parts: it stays and fights on as a unit of its side
		end
	end
end

-- A nest is a work a blast destroys within WRECK_R (sv_works.lua); nests standing when this file loads again join the works.
local function Destroy(ent)
	for i = #Em.List, 1, -1 do
		local rec = Em.List[i]
		if rec.Ent == ent then table.remove(Em.List, i) Clear(rec) end
	end
	if IsValid(ent) then ent:Remove() end
end
if TW.Works then
	TW.Works.Kind("nest", { Radius = Em.WRECK_R, Wreck = function(work) Destroy(work.Ent) end })
	for _, rec in ipairs(Em.List) do
		local mount = IsValid(rec.Ent) and rec.Ent.TW_Mount
		TW.Works.Add("nest", rec.Ent, rec.Post, rec.Post and rec.Post.Owner, rec.Parts or (IsValid(mount) and { mount } or nil))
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
--- True for a part of a prop nest: no shot breaks a crate out from under its gun; a blast wrecks the whole nest
--- through the works (TW.Works.Wreck) instead.
function Em.Shield(ent)
	if ent.TW_Nest then return true end
end

if hook and hook.Add then
	hook.Add("EntityTakeDamage", "TW_Emplace", Em.Shield)
	hook.Add("EntityRemoved", "TW_Emplace", function(ent)
		local rec = ent.TW_Nest
		if not rec then return end
		for i, other in ipairs(Em.List) do if other == rec then table.remove(Em.List, i) Clear(rec) return end end
	end)
end
