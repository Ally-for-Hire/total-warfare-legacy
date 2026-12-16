-- Assaults: the war's big moments. Most of the war is raids and manoeuvre on the frontier (sv_sectors.lua guerrilla
-- orders, the general's pressure groups); now and then a general gathers its main body until it beats the enemy known
-- around one region and has the supply to replace what it expects to lose (sv_general_think.lua PhaseMain), and
-- launches it. That launch is announced to everyone, the region is worth VALUE times as much to every general while it
-- lasts (attackers commit, defenders rally), and a supply cache lands in it (sv_drop.lua). The commander reports each
-- general's assault target every think (Assault.Note); only changes do anything.
--
-- Hooks: TW_AssaultLaunched(base, region), TW_AssaultEnded(base, region, taken). Every client sees the latest live
-- assault: Global2 vector TW_AssaultPos (zero: none), string TW_AssaultName, entity TW_AssaultBy.

TW.Assault = TW.Assault or {}
local A = TW.Assault

A.VALUE = 2
A.Active = A.Active or setmetatable({}, { __mode = "k" }) -- base -> { Target = region, Since = seconds }

local function Name(region) return region.GetName and region:GetName() or TW.L("voice.a_region", "a region") end

--- Shows the latest live assault to every client.
function A.Publish()
	local latest, latestBase
	for base, assault in pairs(A.Active) do
		if IsValid(base) and IsValid(assault.Target) and (not latest or assault.Since > latest.Since) then latest, latestBase = assault, base end
	end
	if not SetGlobal2Vector then return end
	SetGlobal2Vector("TW_AssaultPos", latest and latest.Target:GetPos() or vector_origin)
	SetGlobal2String("TW_AssaultName", latest and Name(latest.Target) or "")
	SetGlobal2Entity("TW_AssaultBy", latestBase or NULL)
end

-- Told through the one voice (sv_voice.lua), in the attacker's colour; Memory records an ended assault from its own hook.
local function Tell(kind, base, region)
	if TW.Tell then TW.Tell(kind, { Side = base, Place = Name(region), Pos = region:GetPos() }) end
end

--- Base's main body is going at Target (a region), or at nothing: announces a new assault, ends the last one.
function A.Note(base, target, now)
	local current = A.Active[base]
	if current and current.Target == target then return end
	if current then
		A.Active[base] = nil
		local region = current.Target
		local taken = IsValid(region) and region:GetOwnerBase() == base
		if hook and hook.Run then hook.Run("TW_AssaultEnded", base, region, taken) end
		if IsValid(region) then
			Tell(taken and "assault_taken" or "assault_over", base, region)
		end
	end
	if target and IsValid(target) then
		A.Active[base] = { Target = target, Since = now }
		if hook and hook.Run then hook.Run("TW_AssaultLaunched", base, target) end
		Tell("assault_launched", base, target)
	end
	A.Publish()
end

--- How much more Region is worth to every general while an assault on it lasts: VALUE, else 1.
function A.Value(region)
	for base, assault in pairs(A.Active) do if assault.Target == region and IsValid(base) then return A.VALUE end end
	return 1
end

if hook and hook.Add then
	hook.Add("TW_BaseRemoved", "TW_Assault", function(base)
		if A.Active[base] then A.Active[base] = nil A.Publish() end
	end)
end
