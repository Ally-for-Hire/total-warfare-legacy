-- Guards for known endless loops in outside addons. Each guard checks it is replacing exactly the known code and
-- otherwise does nothing; PB never edits other addons' files. Background and evidence: docs/HANG.md.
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

local function GuardedPenetrateMapEntity(Bullet, Trace)
	local Ballistics = ACF.Ballistics
	Bullet.WorldHits = (Bullet.WorldHits or 0) + 1

	local Density, MaxPen, RHAe, Enter, Fwd = Ballistics.GetPenetrationSetup(Bullet, Trace)
	local PassThrough = util.TraceLine({ start = Enter, endpos = Enter + Fwd * RHAe / ACF.InchToMm, mask = MASK_SOLID_BRUSHONLY })

	local Filt, Back, Tries = {}, nil, 0
	repeat
		Tries = Tries + 1
		if Tries > G.MaxTries then
			G.Trips = G.Trips + 1
			return false
		end
		Back = util.TraceLine({ start = PassThrough.HitPos, endpos = Enter, filter = Filt })
		if not Back.Hit then return false end
		if Back.HitNonWorld and Back.Entity ~= Trace.Entity then
			Filt[#Filt + 1] = Back.Entity
		elseif Back.StartSolid then
			return Ballistics.DoRicochet(Bullet, Trace)
		end
	until Back.Entity == Trace.Entity

	local Thickness = (Back.HitPos - Enter):Length() * Density * ACF.InchToMm
	Bullet.Flight = Bullet.Flight * (1 - Thickness / MaxPen)
	Bullet.NextPos = Back.HitPos + Fwd * 0.25
	table.insert(Bullet.Filter, Back.Entity)
	return "Penetrated"
end

--- Installs the guard when ACF's function is the known one (same file and first line). Returns true, or false + why.
function G.Install()
	local B = ACF and ACF.Ballistics
	local F = B and B.PenetrateMapEntity
	if type(F) ~= "function" then return false, "ACF ballistics not loaded" end
	if F == GuardedPenetrateMapEntity then return true end
	if not (B.GetPenetrationSetup and B.DoRicochet and ACF.InchToMm) then return false, "ACF helpers missing" end
	local Info = debug.getinfo(F, "S")
	if not (Info and Info.short_src and Info.short_src:find("world_pen_sh.lua", 1, true) and Info.linedefined == 171) then
		return false, "ACF PenetrateMapEntity changed (" .. tostring(Info and Info.short_src) .. ":" .. tostring(Info and Info.linedefined) .. "); guard not needed or not safe"
	end
	G.Original = F
	B.PenetrateMapEntity = GuardedPenetrateMapEntity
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
	local Meta = FindMetaTable("Entity")
	local F = Meta and Meta.CPPISetOwner
	if type(F) ~= "function" then return false, "no CPPI prop protection loaded" end
	if F == G.CPPIGuarded then return true end
	G.CPPIOriginal = F
	G.CPPIGuarded = function(Ent, Ply, ...)
		if IsValid(Ply) then return F(Ent, Ply, ...) end
		local Ok, R = pcall(F, Ent, Ply, ...)
		if Ok then return R end
		local World = game and game.GetWorld and game.GetWorld()
		if World and Ply ~= World then
			local Ok2, R2 = pcall(F, Ent, World, ...)
			if Ok2 then G.CPPIWorld = (G.CPPIWorld or 0) + 1 return R2 end
		end
		G.CPPISwallowed = G.CPPISwallowed + 1
		if G.CPPISwallowed == 1 then MsgN("[PB] prop protection rejected an owner-less part (kept world-owned): " .. tostring(R)) end
		return true
	end
	Meta.CPPISetOwner = G.CPPIGuarded
	return true
end

-- Impact type guard. ACF decides what a shell hit from the target's prop-protection owner: no valid CPPI owner means
-- "World" (ballistics_sv.lua Ballistics.GetImpactType), so the round takes the world-impact path and the part takes no
-- damage. PB vehicles are owner-less (world-owned: no player is blamed or charged for them), so every shell, the
-- player's and other PB vehicles', passed through them as map geometry. PB parts (Ent.PB_Unit, live or wreck) are
-- props; every other entity gets ACF's own answer.
G.ImpactFixed = 0
function G.InstallImpact()
	local B = ACF and ACF.Ballistics
	local F = B and B.GetImpactType
	if type(F) ~= "function" then return false, "ACF ballistics not loaded" end
	if F == G.ImpactGuarded then return true end
	G.ImpactOriginal = F
	G.ImpactGuarded = function(Trace, Entity, ...)
		if Trace and not Trace.HitWorld and Entity and Entity.PB_Unit and IsValid(Entity) then
			G.ImpactFixed = G.ImpactFixed + 1
			return "Prop"
		end
		return F(Trace, Entity, ...)
	end
	B.GetImpactType = G.ImpactGuarded
	return true
end

hook.Add("InitPostEntity", "PB_ACFGuards", function()
	local Ok, Why = G.Install()
	MsgN("[PB] ACF map-penetration loop guard: " .. (Ok and "installed" or ("skipped: " .. tostring(Why))))
	Ok, Why = G.InstallCPPI()
	MsgN("[PB] prop-protection owner guard: " .. (Ok and "installed" or ("skipped: " .. tostring(Why))))
	Ok, Why = G.InstallImpact()
	MsgN("[PB] ACF impact-type guard (PB vehicles take damage): " .. (Ok and "installed" or ("skipped: " .. tostring(Why))))
end)
if timer and timer.Create then timer.Create("PB_ImpactGuardWatch", 15, 0, function() G.InstallImpact() end) end -- survives ACF Lua refreshes
if ACF and ACF.Ballistics then G.InstallImpact() end
if FindMetaTable and FindMetaTable("Entity") and GAMEMODE then G.InstallCPPI() end -- lua refresh mid-game

