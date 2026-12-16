-- The ACF provider: registers ACF-3 with the provider registry (sv_providers.lua) and answers the operations the engine asks
-- of providers. Repair is ACF's own repair path (the one weapons/acf_torch uses: direct heal, then ACF_OnRepaired and
-- ACF.RefreshCondition, never fake negative damage).
TW = TW or {}

-- Tally (optional) gets what was put back, for its price (sv_resupply.lua R.Cost): Parts seen, Hurt (their lost health
-- as whole parts), Cap and Missing (ammo and fuel).
local function Repair(list, tally)
	local acf = ACF
	if not (acf and acf.Check) then return 0 end
	local damage, refresh = acf.Damage, acf.RefreshCondition
	local fixed = 0
	for i = 1, #list do
		local ent = list[i]
		if IsValid(ent) and acf.Check(ent) then
			local acfData = ent.ACF
			local old = acfData.Health
			local healed = false
			if tally then
				local hurt, max = 0, acfData.MaxHealth or 0
				if ent.IsACFEntity then
					if max > 0 then hurt = math.max(0, 1 - (acfData.Health or 0) / max) end
				else
					local convexes = ent.ACF_Volumetric_Mesh and ent.ACF_Volumetric_Mesh.Convexes or {}
					for _, convex in ipairs(convexes) do hurt = hurt + math.max(0, 1 - convex.Health / math.max(convex.MaxHealth, 1)) / #convexes end
				end
				tally.Parts, tally.Hurt = (tally.Parts or 0) + 1, (tally.Hurt or 0) + hurt
				if ent.SetAmount and ent.Capacity then
					tally.Cap, tally.Missing = (tally.Cap or 0) + ent.Capacity, (tally.Missing or 0) + math.max(0, ent.Capacity - (ent.Amount or 0))
				end
			end
			if ent.IsACFEntity then
				if (acfData.Health or 0) < (acfData.MaxHealth or 0) then acfData.Health, healed = acfData.MaxHealth, true end
			else
				local mesh = ent.ACF_Volumetric_Mesh
				if mesh and damage then
					for id, convex in ipairs(mesh.Convexes) do
						if convex.Health < convex.MaxHealth then
							convex.Health, healed = convex.MaxHealth, true
							damage.NetworkConvex(ent, id)
						end
					end
				end
			end
			if healed and ent.ACF_OnRepaired then ent:ACF_OnRepaired(nil, old, nil, acfData.Health) end
			local cap = ent.Capacity
			local filled = ent.SetAmount and cap and (ent.Amount or 0) < cap
			if filled then ent:SetAmount(cap) end -- ammo crates and fuel tanks (acf_container)
			if healed or filled then
				fixed = fixed + 1
				if refresh then refresh(ent) end
			end
		end
	end
	return fixed
end

--- One explosion of Filler kg at Pos credited to Attacker through ACF's own damage (armour, spall, crews). True when done.
local function Blast(pos, filler, attacker, inflictor)
	return ACF and ACF.Damage and ACF.Damage.createExplosion and ACF.Damage.Objects and pcall(function()
		ACF.Damage.createExplosion(pos, filler, filler * 1.2, {}, ACF.Damage.Objects.DamageInfo(attacker, inflictor or attacker))
	end) or false
end

-- A structure (tw_structure) under ACF fire: the round's damage lands at its hit position and breaks the nearest piece
-- (ENT:Hit). ACF builds per-convex meshes only for its own entities and a fixed class list (volumetrics_sh.lua
-- ArmorableClasses), so it reports no convex hits here. ACF's own health for the entity is never touched and Kill
-- stays false: the structure decides what breaks. This runs inside ACF's damage loop (one call per target of a blast):
-- an error is reported and answered with nil (ACF's blank result), so the blast's other targets still take theirs.
local function Damaged(ent, result, info)
	local hitRes = result:Compute()
	if type(hitRes) ~= "table" then return nil end
	ent:Hit(info.HitPos, tonumber(hitRes.Damage) or 0)
	hitRes.Kill = false
	return hitRes
end
local function StructureDamage(ent, result, info)
	if not (IsValid(ent) and ent.Hit and result and result.Compute and info and isvector(info.HitPos)) then return nil end
	local ok, hitRes = pcall(Damaged, ent, result, info)
	if ok then return hitRes end
	ErrorNoHaltWithStack("[TW] structure damage: " .. tostring(hitRes) .. "\n")
	return nil
end

--- Whether the segment A-B passes through an ACF smoke cloud (smoke rounds and launchers, anyone's).
local function Smoke(a, b) return ACF and ACF.TraceSmoke and ACF.TraceSmoke(a, b) or false end

--- What a vehicle (a seat or controller entity) is made of: mass, largest calibre, guns, missile racks and ACF's own raw cost
--- (0 when unknown). nil when the entity is no ACF contraption.
local function Measure(veh)
	local con = veh.CFW_GetContraption and veh:CFW_GetContraption()
	if not con then return end
	local mass, cal, guns, racks, raw, n = 0, 0, 0, 0, 0, 0
	for ent in pairs(con.ents or {}) do
		n = n + 1
		if n > 600 then break end -- bounded: a huge dupe is already known to be huge
		local phys = IsValid(ent) and ent:GetPhysicsObject()
		if phys and IsValid(phys) then mass = mass + phys:GetMass() end
	end
	local byClass = con.entsbyclass or {}
	for gun in pairs(byClass.acf_gun or {}) do if IsValid(gun) then guns, cal = guns + 1, math.max(cal, tonumber(gun.Caliber) or 0) end end
	for _ in pairs(byClass.acf_rack or {}) do racks = racks + 1 end
	local costSystem = ACF and ACF.Contraption and ACF.Contraption.CostSystem
	if costSystem and costSystem.CalcCostsFromContraption then
		local ok, v = pcall(costSystem.CalcCostsFromContraption, con)
		if ok and isnumber(v) and v == v then raw = v end
	end
	return mass, cal, guns, racks, raw
end

--- A vehicle's contraption: (state table to keep marks on, list of its parts), or nil when it is not one.
local function Contraption(veh)
	local con = veh.CFW_GetContraption and veh:CFW_GetContraption()
	if con and con.ents then return con, con.ents end
end

--- Whether a spawned controller is linked to its baseplate (the test spawn's check).
local function Mounted(controller) return IsValid(TW.ACFLink(controller, "Baseplate")) end

--- Vehicle-library ids for a faction's acf rows. A row's Entry is a library id (a dupe path), a pack (its folder or its
--- pack name: every vehicle in it) or a vehicle's name; case does not matter. Rows matching nothing add nothing.
local function Roster(rows)
	local out, lib = {}, TW.Vehicles and TW.Vehicles.Library or {}
	for _, row in ipairs(rows) do
		local want = string.lower(row.Entry)
		for id, entry in pairs(lib) do
			if string.lower(id) == want or string.lower(entry.Pack or "") == want or string.lower(entry.PackName or "") == want or string.lower(entry.Name or "") == want then
				out[#out + 1] = id
			end
		end
	end
	return out
end

TW.Providers.Register("acf", { Vehicles = true, Available = function() return ACF ~= nil end, Roster = Roster, Repair = Repair, Blast = Blast, Smoke = Smoke, Measure = Measure, Contraption = Contraption, Mounted = Mounted,
	StructureDamage = StructureDamage })

-- Being hit pauses the depot for that contraption (no repairing a tank mid-duel at the gate; sv_resupply.lua reads TW_HitAt).
hook.Add("ACF_OnDamageEntity", "TW_ResupplyHit", function(ent)
	local con = IsValid(ent) and ent.CFW_GetContraption and ent:CFW_GetContraption()
	if con then con.TW_HitAt = CurTime() end
end)

-- The arsenal's damage record (sv_arsenal.lua, ARSENAL A9): hits on a designed vehicle are counted by the facing they
-- came from (once per tick: one HE burst is one hit), its death adds them to its doctrine's record, and a doctrine
-- evolves after EVOLVE_DEATHS deaths or at the day's end. The new designs replace the old in the library.
local ArsenalRecord = {}

hook.Add("ACF_OnDamageEntity", "TW_ArsenalHit", function(ent, _, dmgInfo)
	local unit = IsValid(ent) and ent.TW_Unit
	if not (unit and unit.Entry and dmgInfo and dmgInfo.GetOrigin and TW.Arsenal) then return end -- every vehicle: designs learn, builders hear
	local now, plate = CurTime(), unit.Baseplate
	if unit.ArsenalHitAt == now or not IsValid(plate) then return end
	local toShooter = dmgInfo:GetOrigin() - dmgInfo:GetHitPos()
	if toShooter:LengthSqr() < 1 then return end
	toShooter:Normalize()
	unit.ArsenalHitAt = now
	local right = toShooter:Dot(plate:GetRight())
	local facing = TW.Arsenal.FacingOf(toShooter:Dot(plate:GetForward()), right, toShooter:Dot(plate:GetUp()))
	local hits = unit.ArsenalHits or { CE = {} }
	unit.ArsenalHits = hits
	hits[facing] = (hits[facing] or 0) + 1
	if facing == "Side" then
		local side = right > 0 and "Right" or "Left"
		hits[side] = (hits[side] or 0) + 1
	end
	-- A chemical hit (HEAT): the firing gun's loaded round, the best ACF tells (its damage type is only bullet or blast).
	local gun = dmgInfo.GetInflictor and dmgInfo:GetInflictor()
	local round = IsValid(gun) and gun.BulletData and gun.BulletData.AmmoType
	if TW.Arsenal.AmmoClass(round) == "CE" then hits.CE[facing] = (hits.CE[facing] or 0) + 1 end
	if round then unit.LastHitRound = tostring(round):match("([%w_]+)$") end
end)

-- Builder credit (TOTAL_WARFARE.md section 5): when a vehicle a player enlisted dies (or a design of it), that player
-- hears what killed it and from which side; the entry keeps the line as LastDeath.
hook.Add("TW_UnitDied", "TW_BuilderCredit", function(unit, killer)
	local entry, arsenal, vehicles = unit and unit.Entry, TW.Arsenal, TW.Vehicles
	if not (entry and arsenal and arsenal.DeathReport and vehicles) then return end
	local own = entry.Designed and vehicles.Library[entry.Chassis] or vehicles.Library[entry.ID] or entry
	local killerName = killer and killer.Entry and killer.Entry.Name
	local line = arsenal.DeathReport(entry.Name or own.Name or "vehicle", unit.ArsenalHits, killerName, unit.LastHitRound)
	own.LastDeath = line
	TW.Print("[TW] loss: " .. line) -- vehicle deaths are few (a handful live at once): the server log keeps every report
	local builder = own.EnlistedSID and player.GetBySteamID64 and player.GetBySteamID64(own.EnlistedSID)
	if IsValid(builder) and TW.NotifyPlayer then TW.NotifyPlayer(builder, "Your " .. line, Color(240, 200, 120)) end
end)

local FACING_WORDS = { Front = "front", Side = "side", Rear = "rear", Top = "roof" }

local function EvolveDoctrine(doctrine)
	local arsenal, rec = TW.Arsenal, ArsenalRecord[doctrine]
	local list = arsenal.Book and arsenal.Book[doctrine]
	if not (rec and list and #list > 0) then return end
	ArsenalRecord[doctrine] = nil
	local facing, share, ammo, material = arsenal.Evolve(list, doctrine, rec, math.random)
	arsenal.Save()
	if TW.Vehicles and TW.Vehicles.PublishDesigns then TW.Vehicles.PublishDesigns() end
	arsenal.LastChange[doctrine] = (facing and (FACING_WORDS[facing] .. " up after " .. rec.Deaths .. " losses") or ("reworked after " .. rec.Deaths .. " losses")) .. (material and (", " .. FACING_WORDS[facing] .. " " .. material) or "") .. (ammo and ", ammo swapped" or "")
	-- told through the one voice (sv_voice.lua), which holds the words
	local line = TW.Tell and TW.Tell("doctrine_evolved", { Doctrine = doctrine, Deaths = rec.Deaths, Facing = facing, Share = share, Material = material,
		Ammo = ammo, Color = Color(200, 220, 255) })
	TW.Print("[TW] arsenal: " .. (line or (doctrine .. " evolved after " .. rec.Deaths .. " losses")))
end

hook.Add("TW_UnitDied", "TW_ArsenalDeath", function(unit)
	local entry, arsenal = unit and unit.Entry, TW.Arsenal
	if not (entry and entry.Designed and entry.Doctrine and arsenal and arsenal.RecordDeath) then return end
	if arsenal.RecordDeath(ArsenalRecord, entry.Doctrine, unit.ArsenalHits, (unit.KilledCost or 0) <= 0).Deaths >= arsenal.EVOLVE_DEATHS then EvolveDoctrine(entry.Doctrine) end
end)

hook.Add("TW_DayEnded", "TW_ArsenalDay", function()
	local arsenal = TW.Arsenal
	if not (arsenal and arsenal.DAY_DEATHS) then return end
	for doctrine, rec in pairs(ArsenalRecord) do if rec.Deaths >= arsenal.DAY_DEATHS then EvolveDoctrine(doctrine) end end
end)

--- `tw_faction_vehicles <id> <entry> [entry...]`: adds vehicle rows to a faction (an acf row per entry: a pack, a dupe
--- path or a vehicle name, as the acf provider reads them) and saves it. `tw_faction_vehicles <id> clear` removes them.
concommand.Add("tw_faction_vehicles", function(ply, _, args)
	if IsValid(ply) and not TW.Allowed(ply, "edit") then return end
	if not TW.FactionData.Save then return end -- faction files (sv_faction_files.lua) not loaded
	local f = TW.FactionData
	local faction = f.Get(string.lower(tostring(args[1] or "")))
	if not faction or not args[2] then TW.Print("[TW] usage: tw_faction_vehicles <id> <pack, dupe path or vehicle name>... | clear") return end
	local roster = {}
	for _, row in ipairs(faction.Roster) do if row.Provider ~= "acf" then roster[#roster + 1] = row end end
	local added = 0
	if args[2] ~= "clear" then
		for i = 2, math.min(#args, f.MAX_ROSTER) do roster[#roster + 1] = { Provider = "acf", Entry = args[i], Role = "armor" } added = added + 1 end
	end
	faction.Roster = roster
	f.Save(faction.Id)
	local ids = TW.Providers.Roster(faction)
	local count, drivable, why = 0, 0, {}
	for id in pairs(ids or {}) do
		count = count + 1
		local entry = TW.Vehicles.Library[id]
		if entry and not entry.Unsupported then drivable = drivable + 1
		elseif entry then local reason = entry.Unsupported why[reason] = (why[reason] or 0) + 1 end
	end
	TW.Print(string.format("[TW] faction %s: %d vehicle rows, %d library vehicles match, %d of them drivable", faction.Id, added, count, drivable))
	for reason, n in pairs(why) do TW.Print(string.format("[TW]   %d not: %s", n, reason)) end
	if count > 0 and drivable == 0 then TW.Print("[TW]   this faction will buy no vehicles: pick another pack") end
end, nil, "Dev: give a faction its vehicles: tw_faction_vehicles <id> <pack, dupe path or vehicle name>... | clear")
