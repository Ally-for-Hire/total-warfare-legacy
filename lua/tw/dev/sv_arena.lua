-- Dev arena: `tw_arena <kindA> <countA> <kindB> <countB> [gap]` drops two forces (squads of at most 12) of the named infantry kinds (combine,
-- rebels, police, zombies, antlions; either side may instead be a library vehicle "acf:<id>", fielded free with a pinned attack
-- order; kindB may instead be an entity class such as npc_zombie, spawned with no base) in front of the first human, with two temporary bases `gap` u apart (default 900), each
-- sent at the other. `tw_arena_clear` removes them. For looking at kinds fight with the real client and for headless
-- fights (dev/tools/tw_selftest_probe.lua has the same arena as a job). Arguments are plain tokens so the live channel can send it.
TW = TW or {}
TW.Arena = TW.Arena or { Bases = {} }
local Arena = TW.Arena
local ARENA_SQUAD, ARENA_BURST = 12, 4
Arena.VEHICLE_MAX = 3 -- vehicles a side at most: about six live ACF vehicles is the realistic ceiling anywhere

local function Human()
	for _, ply in ipairs(player.GetHumans()) do if IsValid(ply) and ply:Alive() then return ply end end
	return player.GetAll()[1]
end

--- The library entry a side names ("<vehicle provider>:<library id>", as trial keys), or nil for an infantry kind or a class.
function Arena.VehicleOf(kind)
	local provider, id = tostring(kind):match("^([^:]+):(.+)$")
	return id and TW.Vehicles and provider == TW.Vehicles.PROVIDER and TW.Vehicles.Library[id] or nil
end

--- What side I still fields: its living vehicles plus those still pasting, or for an infantry side its living soldiers
--- (a dead vehicle's bailed-out crew are soldiers of its base, and do not keep a vehicle side alive).
function Arena.Alive(i)
	local base = Arena.Bases[i]
	if not IsValid(base) then return 0 end
	if Arena.Vehicles and Arena.Vehicles[i] then return #TW.Units.ForBase(base) + (Arena.Pasting and Arena.Pasting[i] or 0) end
	local count = 0
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		if soldier:Health() > 0 and soldier.TW_Squad and soldier.TW_Squad.Base == base then count = count + 1 end
	end
	return count
end

--- Whether a side is still being fielded (squads spawning or vehicles queued or pasting): nobody is wiped out yet.
function Arena.Fielding()
	return timer.Exists("TW_Arena") or (Arena.Pasting ~= nil and (Arena.Pasting[1] > 0 or Arena.Pasting[2] > 0))
end

function Arena.Clear()
	for _, base in ipairs(Arena.Bases) do if IsValid(base) then base:Remove() end end
	for _, ent in ipairs(Arena.Foreign or {}) do if IsValid(ent) then ent:Remove() end end
	Arena.Bases, Arena.Foreign, Arena.Pasting = {}, {}, nil
end

-- Queues Count of a library vehicle for side I, free; each one attacks the other side's base, held off its general
-- (Errand) so the fight stays the arena's.
local function FieldVehicles(i, entry, count, target)
	local base = Arena.Bases[i]
	for _ = 1, count do
		Arena.Pasting[i] = Arena.Pasting[i] + 1
		TW.Vehicles.Enqueue({ Base = base, Entry = entry, Yaw = (target - base:GetPos()):Angle().y,
			OnSpawned = function(items, controllers)
				Arena.Pasting[i] = math.max(0, Arena.Pasting[i] - 1)
				local unit = TW.Units.Create(base, entry, items, controllers)
				if unit then
					unit.Errand = "arena"
					unit:SetOrder({ Type = "attack", Pos = target })
				end
			end,
			OnFail = function(err)
				Arena.Pasting[i] = math.max(0, Arena.Pasting[i] - 1)
				print("[TW] arena: " .. tostring(entry.Name) .. " failed to spawn: " .. tostring(err))
			end })
	end
end

--- Starts a fight. Fixed: the bases get no supply, so only the fielded forces fight (trials). At: a ground point to hold
--- it at instead of in front of the first human (headless probes). Returns true, or false and why.
function Arena.Start(kindA, countA, kindB, countB, gap, fixed, at)
	local inf = TW.Infantry
	local vehicles = { Arena.VehicleOf(kindA), Arena.VehicleOf(kindB) }
	Arena.Vehicles = vehicles
	if not (inf and (inf.Kinds[kindA] or vehicles[1])) then return false, "unknown kind" end
	local foreign = not (inf.Kinds[kindB] or vehicles[2]) -- kindB names an entity class instead: that many of it, with no base (sv_foreign.lua)
	if foreign and not scripted_ents.GetStored(kindB) and not list.Get("NPC")[kindB] then return false, "unknown kind or class" end
	local ply = Human()
	if not (at or IsValid(ply)) then return false, "no player to place it in front of" end
	Arena.Clear()
	local forward, center = Vector(1, 0, 0), at
	if not at then
		forward = ply:GetForward()
		forward.z = 0
		forward:Normalize()
		center = util.TraceLine({ start = ply:EyePos(), endpos = ply:EyePos() + forward * 1200 + Vector(0, 0, -400), filter = ply, mask = MASK_SOLID_BRUSHONLY }).HitPos
	end
	local side = Vector(-forward.y, forward.x, 0)
	local spots = { center - side * (gap / 2), center + side * (gap / 2) }
	local kinds, counts = { kindA, kindB }, { countA, countB }
	local squads = {}
	Arena.Squads = squads
	Arena.Foreign = {}
	if foreign then
		for n = 1, countB do
			local ent = ents.Create(kindB)
			if IsValid(ent) then
				ent:SetPos(spots[2] + Vector(math.random(-200, 200), math.random(-200, 200), 8))
				ent:Spawn()
				ent:Activate()
				Arena.Foreign[n] = ent
			end
		end
	end
	for i = 1, foreign and 1 or 2 do
		local base = ents.Create("tw_base")
		base:SetPos(spots[i] + Vector(0, 0, 4))
		base:Spawn()
		base:Activate()
		local vehicle = vehicles[i]
		base:ApplyConfig({ Name = (vehicle and vehicle.Name or kinds[i]) .. " " .. i, Color = i == 1 and Vector(0.9, 0.2, 0.2) or Vector(0.2, 0.4, 0.95), Difficulty = 3,
			MaxUnits = 0, Exclusion = 100, Income = 0, Persistent = false, Infantry = vehicle and "" or kinds[i] })
		base:SetPoints(fixed and 0 or 5000)
		Arena.Bases[i] = base
	end
	Arena.Pasting = { 0, 0 }
	for i = 1, 2 do
		if vehicles[i] then FieldVehicles(i, vehicles[i], math.min(counts[i], Arena.VEHICLE_MAX), spots[3 - i]) end
	end
	-- The squads spawn once the bases exist (and the engine's warm-up is done): a big count is fielded as squads of at
	-- most ARENA_SQUAD, ARENA_BURST a second, in rows behind its base so they do not crowd one spawn point.
	local left = { vehicles[1] and 0 or countA, (foreign or vehicles[2]) and 0 or countB }
	local fielded = { 0, 0 }
	timer.Create("TW_Arena", 1, 60, function()
		for i = 1, 2 do
			local base = Arena.Bases[i]
			for _ = 1, ARENA_BURST do
				if left[i] <= 0 or not IsValid(base) then break end
				local size = math.min(left[i], ARENA_SQUAD)
				local row, col = math.floor(fielded[i] / 3), fielded[i] % 3 - 1
				local away = (spots[i] - center):GetNormalized()
				local at = spots[i] + away * (350 + row * 220) + forward * col * 300
				local squad = inf.SpawnSquad(base, at, "rifle", size) or inf.SpawnSquad(base, nil, "rifle", size) -- a row past a wall: the base's own spot
				if not squad then break end
				left[i], fielded[i] = left[i] - #squad.Members, fielded[i] + 1
				squads[#squads + 1] = squad
				inf.SetOrder(squad, { Type = "attack", Pos = foreign and spots[2] or Arena.Bases[3 - i]:GetPos() }, CurTime())
			end
		end
		if left[1] <= 0 and left[2] <= 0 then
			if fielded[1] + fielded[2] > 0 then print(string.format("[TW] arena: fielded %d and %d squads", fielded[1], fielded[2])) end
			timer.Remove("TW_Arena")
		end
	end)
	return true
end

concommand.Add("tw_arena", function(ply, _, args)
	if IsValid(ply) and not ply:IsAdmin() then return end
	local ok, why = Arena.Start(args[1] or "zombies", tonumber(args[2]) or 12, args[3] or "combine", tonumber(args[4]) or 6, tonumber(args[5]) or 900)
	print("[TW] arena: " .. (ok and "started" or ("not started: " .. tostring(why))))
end, nil, "Dev: two squads of the named kinds fight in front of the first player.")
concommand.Add("tw_arena_clear", function(ply) if not IsValid(ply) or ply:IsAdmin() then Arena.Clear() end end, nil, "Dev: remove the arena's bases and squads.")
concommand.Add("tw_arena_status", function(ply)
	if IsValid(ply) and not ply:IsAdmin() then return end
	local arch, men = {}, 0
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		if soldier:Health() > 0 then
			if soldier.Arch then arch[soldier.TWArch] = (arch[soldier.TWArch] or 0) + 1 else
				men = men + 1
				local look = string.GetFileFromFilename(soldier:GetModel() or ""):gsub("%.mdl$", ""):gsub("male_0%d", "male")
				local key = look .. (soldier.TW_Medic and " (medic)" or "")
				arch[key] = (arch[key] or 0) + 1
			end
		end
	end
	local parts = {}
	for name, count in pairs(arch) do parts[#parts + 1] = name .. " " .. count end
	table.sort(parts)
	local foreign = 0
	for _, ent in ipairs(Arena.Foreign or {}) do if IsValid(ent) and ent:Health() > 0 then foreign = foreign + 1 end end
	if foreign > 0 then parts[#parts + 1] = "foreign " .. foreign end
	local inf = TW.Infantry
	local cap = inf and inf.NPCCap and string.format(" (soldiers %d of cap %d)", inf.NPCCount(), inf.NPCCap()) or ""
	print("[TW] arena status: men " .. men .. cap .. (#parts > 0 and (" | " .. table.concat(parts, ", ")) or ""))
	local cover = {}
	for _, prop in ipairs(ents.FindByClass("prop_physics")) do
		if prop.TW_Fort then local stem = string.GetFileFromFilename(prop:GetModel() or "") cover[stem] = (cover[stem] or 0) + 1 end
	end
	local built = {}
	for stem, count in pairs(cover) do built[#built + 1] = stem .. " " .. count end
	table.sort(built)
	if #built > 0 then print("[TW] arena status: cover " .. table.concat(built, ", ")) end
end, nil, "Dev: living soldiers by kind (men, then creature archetypes), and built cover by model.")
