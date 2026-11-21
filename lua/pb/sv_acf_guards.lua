-- Guards for known endless loops in outside addons. Each guard checks it is replacing exactly the known code and
-- otherwise does nothing; PB never edits other addons' files. Background and evidence: dev/docs/HANG.md.
--
-- ACF-3 Ballistics.PenetrateMapEntity (lua/acf/ballistics/world_pen_sh.lua): its `repeat ... until Back.Entity ==
-- Trace.Entity` loop only changes state when the back trace hits a non-world entity. When the back trace hits the
-- world instead of the struck map entity, every iteration repeats the same trace and the server spins forever with
-- no error (seen on gm_bigcity_improved, run m4, watchdog traceback at world_pen_sh.lua:185). The copy below is
-- identical except that the loop gives up (no penetration) after MaxTries.

PB = PB or {}
PB.ACFGuards = PB.ACFGuards or {}
local G = PB.ACFGuards
G.MaxTries = 32
G.Trips = 0

local function GuardedPenetrateMapEntity(bullet, trace)
	local ballistics = ACF.Ballistics
	bullet.WorldHits = (bullet.WorldHits or 0) + 1

	local density, maxPen, rhAe, enter, fwd = ballistics.GetPenetrationSetup(bullet, trace)
	local passThrough = util.TraceLine({ start = enter, endpos = enter + fwd * rhAe / ACF.InchToMm, mask = MASK_SOLID_BRUSHONLY })

	local filt, back, tries = {}, nil, 0
	repeat
		tries = tries + 1
		if tries > G.MaxTries then
			G.Trips = G.Trips + 1
			return false
		end
		back = util.TraceLine({ start = passThrough.HitPos, endpos = enter, filter = filt })
		if not back.Hit then return false end
		if back.HitNonWorld and back.Entity ~= trace.Entity then
			filt[#filt + 1] = back.Entity
		elseif back.StartSolid then
			return ballistics.DoRicochet(bullet, trace)
		end
	until back.Entity == trace.Entity

	local thickness = (back.HitPos - enter):Length() * density * ACF.InchToMm
	bullet.Flight = bullet.Flight * (1 - thickness / maxPen)
	bullet.NextPos = back.HitPos + fwd * 0.25
	table.insert(bullet.Filter, back.Entity)
	return "Penetrated"
end

--- Installs the guard when ACF's function is the known one (same file and first line). Returns true, or false + why.
function G.Install()
	local b = ACF and ACF.Ballistics
	local f = b and b.PenetrateMapEntity
	if type(f) ~= "function" then return false, "ACF ballistics not loaded" end
	if f == GuardedPenetrateMapEntity then return true end
	if not (b.GetPenetrationSetup and b.DoRicochet and ACF.InchToMm) then return false, "ACF helpers missing" end
	local info = debug.getinfo(f, "S")
	if not (info and info.short_src and info.short_src:find("world_pen_sh.lua", 1, true) and info.linedefined == 171) then
		return false, "ACF PenetrateMapEntity changed (" .. tostring(info and info.short_src) .. ":" .. tostring(info and info.linedefined) .. "); guard not needed or not safe"
	end
	G.Original = f
	b.PenetrateMapEntity = GuardedPenetrateMapEntity
	return true
end

-- Prop protection owner guard. ACF factories call Entity:CPPISetOwner(Player) even when Player is nil, which is how
-- PB spawns its owner-less NPC vehicles. Nadmod PP indexes the nil player, so ACF's xpcall removes the part. Every ACF
-- part of the vehicle fails, then the AdvDupe2 fallback fails the same way ("Axis Constraint could not find an entity")
-- and the server spikes on each spawn. Calls with a valid player pass straight through. A call without one still goes
-- to the addon first (some PP addons accept nil); if that throws, the world entity is offered as the owner (Nadmod
-- treats it as "belongs to world"), and if that throws too the error is swallowed. The part is never deleted for it.
G.CPPISwallowed = 0
function G.InstallCPPI()
	local meta = FindMetaTable("Entity")
	local f = meta and meta.CPPISetOwner
	if type(f) ~= "function" then return false, "no CPPI prop protection loaded" end
	if f == G.CPPIGuarded then return true end
	G.CPPIOriginal = f
	G.CPPIGuarded = function(ent, ply, ...)
		if IsValid(ply) then return f(ent, ply, ...) end
		local ok, r = pcall(f, ent, ply, ...)
		if ok then return r end
		local world = game and game.GetWorld and game.GetWorld()
		if world and ply ~= world then
			local ok2, r2 = pcall(f, ent, world, ...)
			if ok2 then G.CPPIWorld = (G.CPPIWorld or 0) + 1 return r2 end
		end
		G.CPPISwallowed = G.CPPISwallowed + 1
		if G.CPPISwallowed == 1 then MsgN("[PB] prop protection rejected an owner-less part (kept world-owned): " .. tostring(r)) end
		return true
	end
	meta.CPPISetOwner = G.CPPIGuarded
	return true
end

-- Impact type guard. ACF decides what a shell hit from the target's prop-protection owner: no valid CPPI owner means
-- "World" (ballistics_sv.lua Ballistics.GetImpactType), so the round takes the world-impact path and the part takes no
-- damage. PB vehicles are owner-less (world-owned: no player is blamed or charged for them), so every shell, the
-- player's and other PB vehicles', passed through them as map geometry. PB parts (Ent.PB_Unit, live or wreck) are
-- props; every other entity gets ACF's own answer.
G.ImpactFixed = 0
function G.InstallImpact()
	local b = ACF and ACF.Ballistics
	local f = b and b.GetImpactType
	if type(f) ~= "function" then return false, "ACF ballistics not loaded" end
	if f == G.ImpactGuarded then return true end
	G.ImpactOriginal = f
	G.ImpactGuarded = function(trace, entityValue, ...)
		if trace and not trace.HitWorld and entityValue and entityValue.PB_Unit and IsValid(entityValue) then
			G.ImpactFixed = G.ImpactFixed + 1
			return "Prop"
		end
		return f(trace, entityValue, ...)
	end
	b.GetImpactType = G.ImpactGuarded
	return true
end

-- ACF-3 ACF.GenerateLuaSeat (acf/core/utilities/util_sh.lua) starts with Player:CheckLimit("vehicles"). A baseplate
-- regenerates its seat with its CPPI owner when the seat is removed or did not copy in a paste; a PB vehicle's parts
-- belong to the world entity (owner guard above), which has no CheckLimit, so every such regeneration threw (live:
-- 19 errors in one war). For an owner that is not a player the guarded call returns no seat, which every ACF caller
-- handles (no seat is configured); a real player's call is ACF's own.
G.SeatSkipped = 0
function G.InstallSeat()
	local f = ACF and ACF.GenerateLuaSeat
	if type(f) ~= "function" then return false, "ACF seat generator not loaded" end
	if f == G.SeatGuarded then return true end
	G.SeatOriginal = f
	G.SeatGuarded = function(entityValue, ply, ...)
		if not (IsValid(ply) and ply.IsPlayer and ply:IsPlayer()) then
			G.SeatSkipped = G.SeatSkipped + 1
			return nil
		end
		return f(entityValue, ply, ...)
	end
	ACF.GenerateLuaSeat = G.SeatGuarded
	return true
end

hook.Add("InitPostEntity", "PB_ACFGuards", function()
	local ok, why = G.Install()
	MsgN("[PB] ACF map-penetration loop guard: " .. (ok and "installed" or ("skipped: " .. tostring(why))))
	ok, why = G.InstallCPPI()
	MsgN("[PB] prop-protection owner guard: " .. (ok and "installed" or ("skipped: " .. tostring(why))))
	ok, why = G.InstallImpact()
	MsgN("[PB] ACF impact-type guard (PB vehicles take damage): " .. (ok and "installed" or ("skipped: " .. tostring(why))))
	ok, why = G.InstallSeat()
	MsgN("[PB] ACF seat guard (no seat for an owner that is not a player): " .. (ok and "installed" or ("skipped: " .. tostring(why))))
end)
if timer and timer.Create then -- survives ACF Lua refreshes
	timer.Create("PB_ImpactGuardWatch", 15, 0, function() G.InstallImpact() G.InstallSeat() end)
end
if ACF and ACF.Ballistics then G.InstallImpact() end
if ACF and ACF.GenerateLuaSeat then G.InstallSeat() end
if FindMetaTable and FindMetaTable("Entity") and GAMEMODE then G.InstallCPPI() end -- lua refresh mid-game

