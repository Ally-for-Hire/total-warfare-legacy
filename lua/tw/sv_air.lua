-- Air traffic: scripted flights of a Combine dropship and gunship, seen and heard only (cl_air.lua draws them). The war
-- sends none: aircraft that do nothing read as fake. Air.Assault and Air.Patrol stay for aircraft that take part.
TW = TW or {}
TW.Air = TW.Air or {}
local Air = TW.Air

Air.KIND = { Dropship = 0, Gunship = 1 }
Air.GAP, Air.PATROL = 40, 150
local NextFlight = setmetatable({}, { __mode = "k" })

if util and util.AddNetworkString and TW.Net and TW.Net.Air then util.AddNetworkString(TW.Net.Air) end

--- True when Base's side flies (its faction's look is Combine).
function Air.Flies(base)
	local faction = TW.FactionData and TW.FactionData.OfBase and TW.FactionData.OfBase(base)
	return faction ~= nil and faction.Look == "combine"
end

--- Sends one flight of Kind from From over Over to every player, starting Delay s from now.
function Air.Fly(kind, from, over, delay)
	net.Start(TW.Net.Air)
	net.WriteUInt(kind, 2)
	net.WriteVector(from)
	net.WriteVector(over)
	net.WriteFloat(delay or 0)
	net.Broadcast()
end

--- An assault by Base on Region: the dropship and its escort, unless Base flew one within GAP s. True when sent.
function Air.Assault(base, region, now)
	if not (IsValid(base) and IsValid(region) and Air.Flies(base)) then return false end
	now = now or CurTime()
	if now < (NextFlight[base] or 0) then return false end
	NextFlight[base] = now + Air.GAP
	local from, over = base:GetPos(), region:GetPos()
	Air.Fly(Air.KIND.Dropship, from, over, 0)
	Air.Fly(Air.KIND.Gunship, from + Vector(0, 0, 250), over, 3)
	return true
end

--- A gunship over every zone a flying side is assaulting now.
function Air.Patrol()
	local assaults = TW.Assault and TW.Assault.Active or {}
	for base, assault in pairs(assaults) do
		if IsValid(base) and IsValid(assault.Target) and Air.Flies(base) then
			Air.Fly(Air.KIND.Gunship, base:GetPos() + Vector(0, 0, 250), assault.Target:GetPos(), math.random() * 20)
		end
	end
end

-- removed by name so a hot reload stops flights already scheduled
hook.Remove("TW_AssaultLaunched", "TW_Air")
timer.Remove("TW_AirPatrol")
