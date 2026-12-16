-- Guards for known endless loops in outside addons. Each guard checks it is replacing exactly the known code and
-- otherwise does nothing; TW never edits other addons' files. Each is an entry of the patch registry (sv_patches.lua):
-- installed once, re-verified by its watch, restored on ShutDown. Background and evidence: dev/docs/HANG.md.
--
-- ACF-3 Ballistics.PenetrateMapEntity (lua/acf/ballistics/world_pen_sh.lua): its `repeat ... until Back.Entity ==
-- Trace.Entity` loop only changes state when the back trace hits a non-world entity. When the back trace hits the
-- world instead of the struck map entity, every iteration repeats the same trace and the server spins forever with
-- no error (seen on gm_bigcity_improved, run m4, watchdog traceback at world_pen_sh.lua:185). The copy below is
-- identical except that the loop gives up (no penetration) after MaxTries.

--
-- GuardedPenetrateMapEntity below is a modified copy of ACF-3's Ballistics.PenetrateMapEntity
-- (https://github.com/ACF-Team/ACF-3, lua/acf/ballistics/world_pen_sh.lua); the change is the MaxTries limit. ACF-3 is
-- used under its licence, reproduced here as it requires:
--
-- MIT License
--
-- Copyright (c) 2019 Stooberton
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in all
-- copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
-- SOFTWARE.

TW = TW or {}
TW.ACFGuards = TW.ACFGuards or {}
local G = TW.ACFGuards
G.MaxTries = 32
G.Trips = 0

local function GuardedPenetrateMapEntity(bullet, trace)
	local ballistics = ACF.Ballistics
	bullet.WorldHits = (bullet.WorldHits or 0) + 1

	local density, maxPen, rhAe, enter, fwd = ballistics.GetPenetrationSetup(bullet, trace)
	local passThrough = util.TraceLine({ start = enter, endpos = enter + fwd * rhAe / ACF.InchToMm, mask = MASK_SOLID_BRUSHONLY })

	local filterList, backTrace, tries = {}, nil, 0
	repeat
		tries = tries + 1
		if tries > G.MaxTries then
			G.Trips = G.Trips + 1
			return false
		end
		backTrace = util.TraceLine({ start = passThrough.HitPos, endpos = enter, filter = filterList })
		if not backTrace.Hit then return false end
		if backTrace.HitNonWorld and backTrace.Entity ~= trace.Entity then
			filterList[#filterList + 1] = backTrace.Entity
		elseif backTrace.StartSolid then
			return ballistics.DoRicochet(bullet, trace)
		end
	until backTrace.Entity == trace.Entity

	local thickness = (backTrace.HitPos - enter):Length() * density * ACF.InchToMm
	bullet.Flight = bullet.Flight * (1 - thickness / maxPen)
	bullet.NextPos = backTrace.HitPos + fwd * 0.25
	table.insert(bullet.Filter, backTrace.Entity)
	return "Penetrated"
end

local Patch = TW.Patches
local function Mirror(orig, guarded) return function(install) G[orig], G[guarded] = install.Original, install.Installed end end
-- A server that ran the guards from before the registry has them installed: they are ours (PrevInstalled), so the
-- first registry install wraps ACF's original, not the old guard.
local function Legacy(spec, orig, guarded)
	if G[guarded] and G[orig] then spec.PrevInstalled, spec.PrevOriginal = G[guarded], G[orig] end
	return spec
end

-- ACF's function must be the known one (same file and first line) and its helpers present.
local function PenCheck(penFn)
	local ballistics = ACF.Ballistics
	if not (ballistics.GetPenetrationSetup and ballistics.DoRicochet and ACF.InchToMm) then return false, "ACF helpers missing" end
	local info = debug.getinfo(penFn, "S")
	if not (info and info.short_src and info.short_src:find("world_pen_sh.lua", 1, true) and info.linedefined == 171) then
		return false, "ACF PenetrateMapEntity changed (" .. tostring(info and info.short_src) .. ":" .. tostring(info and info.linedefined) .. "); guard not needed or not safe"
	end
	return true
end
-- An older load's guard (this file kept it local before the registry) stands for ACF's original it wrapped.
local function PenStale(penFn)
	local info = G.Original and debug.getinfo(penFn, "S")
	if info and info.short_src and info.short_src:find("sv_acf_guards.lua", 1, true) then return G.Original end
end
Patch.Register(Legacy({ Name = "acf_map_pen", Watch = true, Check = PenCheck, Stale = PenStale, OnInstall = Mirror("Original", "Guarded"),
	Get = function() return ACF and ACF.Ballistics and ACF.Ballistics.PenetrateMapEntity end,
	Set = function(f) ACF.Ballistics.PenetrateMapEntity = f end,
	Make = function() return GuardedPenetrateMapEntity end }, "Original", "Guarded"))

-- Prop protection owner guard. ACF factories call Entity:CPPISetOwner(Player) even when Player is nil, which is how
-- TW spawns its owner-less NPC vehicles. Nadmod PP indexes the nil player, so ACF's xpcall removes the part. Every ACF
-- part of the vehicle fails, then the AdvDupe2 fallback fails the same way ("Axis Constraint could not find an entity")
-- and the server spikes on each spawn. Calls with a valid player pass straight through. A call without one still goes
-- to the addon first (some PP addons accept nil); if that throws, the world entity is offered as the owner (Nadmod
-- treats it as "belongs to world"), and if that throws too the error is swallowed. The part is never deleted for it.
G.CPPISwallowed = 0
Patch.Register(Legacy({ Name = "cppi_owner", Watch = true, OnInstall = Mirror("CPPIOriginal", "CPPIGuarded"),
	Get = function() local meta = FindMetaTable and FindMetaTable("Entity") return meta and meta.CPPISetOwner end,
	Set = function(f) FindMetaTable("Entity").CPPISetOwner = f end,
	Make = function(orig)
		return function(ent, ply, ...)
			if IsValid(ply) then return orig(ent, ply, ...) end
			local ok, result = pcall(orig, ent, ply, ...)
			if ok then return result end
			local world = game and game.GetWorld and game.GetWorld()
			if world and ply ~= world then
				local ok2, result2 = pcall(orig, ent, world, ...)
				if ok2 then G.CPPIWorld = (G.CPPIWorld or 0) + 1 return result2 end
			end
			G.CPPISwallowed = G.CPPISwallowed + 1
			if G.CPPISwallowed == 1 then TW.MsgN("[TW] prop protection rejected an owner-less part (kept world-owned): " .. tostring(result)) end
			return true
		end
	end }, "CPPIOriginal", "CPPIGuarded"))

-- Impact type guard. ACF decides what a shell hit from the target's prop-protection owner: no valid CPPI owner means
-- "World" (ballistics_sv.lua Ballistics.GetImpactType), so the round takes the world-impact path and the part takes no
-- damage. TW vehicles are owner-less (world-owned: no player is blamed or charged for them), so every shell, the
-- player's and other TW vehicles', passed through them as map geometry. TW parts (Ent.TW_Unit, live or wreck) are
-- props; every other entity gets ACF's own answer.
G.ImpactFixed = 0
Patch.Register(Legacy({ Name = "acf_impact", Watch = true, OnInstall = Mirror("ImpactOriginal", "ImpactGuarded"),
	Get = function() return ACF and ACF.Ballistics and ACF.Ballistics.GetImpactType end,
	Set = function(f) ACF.Ballistics.GetImpactType = f end,
	Make = function(orig)
		return function(trace, entityValue, ...)
			if trace and not trace.HitWorld and entityValue and entityValue.TW_Unit and IsValid(entityValue) then
				G.ImpactFixed = G.ImpactFixed + 1
				return "Prop"
			end
			return orig(trace, entityValue, ...)
		end
	end }, "ImpactOriginal", "ImpactGuarded"))

-- ACF-3 ACF.GenerateLuaSeat (acf/core/utilities/util_sh.lua) starts with Player:CheckLimit("vehicles"). A baseplate
-- regenerates its seat with its CPPI owner when the seat is removed or did not copy in a paste; a TW vehicle's parts
-- belong to the world entity (owner guard above), which has no CheckLimit, so every such regeneration threw (live:
-- 19 errors in one war). For an owner that is not a player the guarded call returns no seat, which every ACF caller
-- handles (no seat is configured); a real player's call is ACF's own.
G.SeatSkipped = 0
Patch.Register(Legacy({ Name = "acf_seat", Watch = true, OnInstall = Mirror("SeatOriginal", "SeatGuarded"),
	Get = function() return ACF and ACF.GenerateLuaSeat end,
	Set = function(f) ACF.GenerateLuaSeat = f end,
	Make = function(orig)
		return function(entityValue, ply, ...)
			if not (IsValid(ply) and ply.IsPlayer and ply:IsPlayer()) then
				G.SeatSkipped = G.SeatSkipped + 1
				return nil
			end
			return orig(entityValue, ply, ...)
		end
	end }, "SeatOriginal", "SeatGuarded"))

-- Install functions by guard (tests, sv_live). Each returns true, or false and why.
function G.Install() return Patch.Install("acf_map_pen") end
function G.InstallCPPI() return Patch.Install("cppi_owner") end
function G.InstallImpact() return Patch.Install("acf_impact") end
function G.InstallSeat() return Patch.Install("acf_seat") end

local LABEL = {
	{ G.Install, "ACF map-penetration loop guard" }, { G.InstallCPPI, "prop-protection owner guard" },
	{ G.InstallImpact, "ACF impact-type guard (TW vehicles take damage)" }, { G.InstallSeat, "ACF seat guard (no seat for an owner that is not a player)" },
}
hook.Add("InitPostEntity", "TW_ACFGuards", function()
	for _, entry in ipairs(LABEL) do
		local ok, why = entry[1]()
		TW.MsgN("[TW] " .. entry[2] .. ": " .. (ok and "installed" or ("skipped: " .. tostring(why))))
	end
end)
if timer and timer.Remove then timer.Remove("TW_ImpactGuardWatch") end -- replaced by the registry's watch
if GAMEMODE then for _, entry in ipairs(LABEL) do entry[1]() end end -- Lua refresh mid-game
