-- Carriers: units that cannot move on their own (a provider entry whose entities offer no way to be sent anywhere,
-- sv_caps.lua) arrive by a visible carrier that physically flies from their base to the objective, lands, and sets them
-- down. Nothing appears out of nowhere: the carrier takes the time the trip takes, it can be shot down on the way (the
-- cargo is lost and the ledger told), and only units that cannot travel use it; everything that can travel still travels.
-- This is both the compatibility shortcut for unknown mods and a Half-Life 2 set piece (a Combine dropship).
-- Pure movement and cargo logic here; the visual is one stock-model entity that follows it.
TW = TW or {}
TW.Carrier = TW.Carrier or { Flying = {}, Mobile = {} }
local C = TW.Carrier
C.MODEL = "models/combine_dropship.mdl"
C.SPEED, C.CRUISE, C.LAND_R, C.HEALTH = 420, 700, 220, 600 -- u/s, cruise height over the higher end, landing radius, hit points
C.MAX_CARGO, C.WAIT = 4, 25                               -- cargo per carrier; seconds a base waits to fill one

--- Remembers whether a provider entry's entities can be sent anywhere (learned from the first one made).
function C.Learn(key, moves) if C.Mobile[key] == nil then C.Mobile[key] = moves and true or false end end

--- True when the entry is known not to move (the legion sends it by carrier).
function C.Immobile(key) return C.Mobile[key] == false end

--- Adds a unit to a base's waiting load: { Provider, Entry }.
function C.Load(base, provider, entry)
	local state = base.TWState
	state.CarrierLoad = state.CarrierLoad or {}
	state.CarrierWaitSince = state.CarrierWaitSince or CurTime()
	state.CarrierLoad[#state.CarrierLoad + 1] = { Provider = provider, Entry = entry }
end

--- Whether a base's load should go now: full, or some and the wait is over, and no carrier of its own is already out.
function C.Ready(base, now)
	local state = base.TWState
	local load = state.CarrierLoad
	if not load or #load == 0 or C.InFlight(base) then return false end
	return #load >= C.MAX_CARGO or now - (state.CarrierWaitSince or now) >= C.WAIT
end

function C.InFlight(base)
	for _, carrier in ipairs(C.Flying) do if carrier.Base == base then return true end end
	return false
end

--- Launches a base's waiting load toward a point. Returns the carrier.
function C.Launch(base, target, now)
	local state = base.TWState
	local cargo = {}
	for i = 1, math.min(#state.CarrierLoad, C.MAX_CARGO) do cargo[i] = table.remove(state.CarrierLoad, 1) end
	state.CarrierWaitSince = nil
	if util and util.TraceLine then -- land on the ground, not the objective's centre height
		local tr = util.TraceLine({ start = target + Vector(0, 0, 3000), endpos = target - Vector(0, 0, 3000), mask = MASK_SOLID_BRUSHONLY })
		if tr and tr.Hit then target = tr.HitPos end
	end
	local from = base:GetPos()
	local height = math.max(from.z, target.z) + C.CRUISE
	local carrier = { Base = base, Cargo = cargo, Pos = Vector(from.x, from.y, from.z + 120), Target = Vector(target.x, target.y, target.z), Height = height,
		Hp = C.HEALTH, Phase = "climb", Launched = now }
	C.Flying[#C.Flying + 1] = carrier
	if C.MakeEntity then C.MakeEntity(carrier) end
	return carrier
end

--- Advances one carrier dt seconds. Phases: climb to cruise height, cruise to above the landing point, land, release, leave.
--- Returns true when it is finished and should be dropped.
function C.Advance(carrier, dt)
	local speed = C.SPEED * dt
	local pos = carrier.Pos
	if carrier.Phase == "climb" then
		pos.z = math.min(carrier.Height, pos.z + speed)
		if pos.z >= carrier.Height then carrier.Phase = "cruise" end
	elseif carrier.Phase == "cruise" then
		local dx, dy = carrier.Target.x - pos.x, carrier.Target.y - pos.y
		local len = math.sqrt(dx * dx + dy * dy)
		if len <= C.LAND_R then
			carrier.Phase = "land"
		else
			local step = math.min(len, speed)
			pos.x, pos.y = pos.x + dx / len * step, pos.y + dy / len * step
		end
	elseif carrier.Phase == "land" then
		pos.z = math.max(carrier.Target.z + 90, pos.z - speed)
		if pos.z <= carrier.Target.z + 90 then
			carrier.Phase = "leave"
			if C.Release then C.Release(carrier) end
		end
	elseif carrier.Phase == "leave" then
		pos.z = pos.z + speed
		if pos.z >= carrier.Height then return true end
	end
	if carrier.Ent and C.Place then C.Place(carrier) end
	return false
end

--- Damage to a carrier. At zero it is shot down: nothing is released, every cargo unit is a loss in the ledger.
--- Returns true when it went down.
function C.Hit(carrier, damage)
	if carrier.Phase == "down" then return false end
	carrier.Hp = carrier.Hp - damage
	if carrier.Hp > 0 then return false end
	carrier.Phase = "down"
	for _, row in ipairs(carrier.Cargo) do
		if TW.Ledger then TW.Ledger.Died(row.Provider .. ":" .. tostring(row.Entry), TW.Legion and TW.Legion.PRICE or 40, nil) end
	end
	carrier.Cargo = {}
	if C.Destroy then C.Destroy(carrier) end
	return true
end

--- One step of every carrier (timer).
function C.Step(dt)
	for i = #C.Flying, 1, -1 do
		local carrier = C.Flying[i]
		if carrier.Phase == "down" or C.Advance(carrier, dt) then
			if carrier.Ent and IsValid(carrier.Ent) then carrier.Ent:Remove() end
			table.remove(C.Flying, i)
		end
	end
end

-- The visual and the set-down: the entity follows the carrier; release spawns the cargo around the landing point.
function C.MakeEntity(carrier)
	local ent = ents.Create("prop_dynamic")
	if not IsValid(ent) then return end
	ent:SetModel(C.MODEL)
	ent:SetPos(carrier.Pos)
	ent:Spawn()
	ent.TW_Carrier = carrier
	carrier.Ent = ent
end

function C.Place(carrier)
	local ent = carrier.Ent
	if not IsValid(ent) then return end
	ent:SetPos(carrier.Pos)
	local dx, dy = carrier.Target.x - carrier.Pos.x, carrier.Target.y - carrier.Pos.y
	if dx * dx + dy * dy > 1 then ent:SetAngles(Angle(0, math.deg(math.atan2(dy, dx)), 0)) end
end

function C.Destroy(carrier)
	local ent = carrier.Ent
	if IsValid(ent) then
		if TW.Blast then TW.Blast(ent:GetPos(), 40, game.GetWorld()) end
		ent:Remove()
	end
	carrier.Ent = nil
end

function C.Release(carrier)
	local legion = TW.Legion
	if not legion then return end
	for i, row in ipairs(carrier.Cargo) do
		local provider = TW.Providers.Get(row.Provider)
		local a = (i / math.max(#carrier.Cargo, 1)) * math.pi * 2
		local pos = carrier.Target + Vector(math.cos(a) * 110, math.sin(a) * 110, 30)
		local unit = provider and provider.Spawn and provider.Spawn(row.Entry, pos)
		if IsValid(unit) then
			unit.TW_Base, unit.TW_Legion, unit.TW_Provider, unit.TW_Entry, unit.TW_Immobile = carrier.Base, true, row.Provider, row.Entry, true
			local list = legion.Of(carrier.Base)
			list[#list + 1] = unit
			legion.Provoke(unit, carrier.Base)
			hook.Run("TW_LegionFielded", unit)
		end
	end
	carrier.Cargo = {}
end

hook.Add("EntityTakeDamage", "TW_Carrier", function(ent, dmg)
	local carrier = ent.TW_Carrier
	if carrier then C.Hit(carrier, dmg:GetDamage()) return true end
end)

hook.Add("TW_BaseRemoved", "TW_Carrier", function(base)
	for i = #C.Flying, 1, -1 do
		local carrier = C.Flying[i]
		if carrier.Base == base then
			if carrier.Ent and IsValid(carrier.Ent) then carrier.Ent:Remove() end
			table.remove(C.Flying, i)
		end
	end
end)

if timer and timer.Create then timer.Create("TW_Carrier", 0.2, 0, function() C.Step(0.2) end) end
