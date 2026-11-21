-- Base supply crates: every PB base is a depot. A vehicle parked within resupply_radius of a base it is not at war with
-- comes back to full health, ammo and fuel, free and without limit, through ACF's own repair path (the one
-- weapons/acf_torch uses: direct heal, then ACF_OnRepaired and ACF.RefreshCondition, never fake negative damage).
-- Never while it is under fire. A PB unit that went home for ammo is rearmed there and rejoins the fight.
PB = PB or {}
local R = PB.Resupply or {}
PB.Resupply = R

local REJOIN = 0.9   -- a returned PB unit with at least this share of its part mass rejoins instead of being recycled
local QUIET_S = 8    -- seconds after the last hit before a contraption may be resupplied
local EVERY_S = 10   -- one contraption is resupplied at most once per this many seconds
local TICK_S = 2

local Buf = {} -- reused list of a contraption's entities

local function On()
	local cv = PB.CV and PB.CV.Resupply
	return not cv or cv:GetBool()
end

--- Repairs and refills every ACF part of a list of entities. Returns how many parts needed work (0 = already full).
function R.Contraption(list)
	local acf = ACF
	if not (acf and acf.Check) then return 0 end
	local damage, refresh = acf.Damage, acf.RefreshCondition
	local fixed = 0
	for i = 1, #list do
		local e = list[i]
		if IsValid(e) and acf.Check(e) then
			local t = e.ACF
			local old = t.Health
			local healed = false
			if e.IsACFEntity then
				if (t.Health or 0) < (t.MaxHealth or 0) then t.Health, healed = t.MaxHealth, true end
			else
				local mesh = e.ACF_Volumetric_Mesh
				if mesh and damage then
					for id, c in ipairs(mesh.Convexes) do
						if c.Health < c.MaxHealth then
							c.Health, healed = c.MaxHealth, true
							damage.NetworkConvex(e, id)
						end
					end
				end
			end
			if healed and e.ACF_OnRepaired then e:ACF_OnRepaired(nil, old, nil, t.Health) end
			local cap = e.Capacity
			local filled = e.SetAmount and cap and (e.Amount or 0) < cap
			if filled then e:SetAmount(cap) end -- ammo crates and fuel tanks (acf_container)
			if healed or filled then
				fixed = fixed + 1
				if refresh then refresh(e) end
			end
		end
	end
	return fixed
end

--- A PB unit home from a retreat: rearms and repairs it when it is still mostly whole. True = it rejoins the fight; false =
--- recycle it as before (parts already destroyed cannot be brought back).
function R.Unit(u)
	if not On() then return false end
	local retreat = u.Diff and u.Diff.Retreat or 0
	if (u.Health or 0) < math.max(REJOIN, retreat + 0.2) then return false end
	R.Contraption(u.Ents)
	u.SupplyAt = CurTime() + EVERY_S
	return true
end

local function Gather(set)
	local n = 0
	for e in pairs(set) do n = n + 1 Buf[n] = e end
	for i = n + 1, #Buf do Buf[i] = nil end
	return Buf
end

local function DepotFor(pos, ply, r2)
	for base in pairs(PB.Bases) do
		if IsValid(base) and pos:DistToSqr(base:GetPos()) <= r2 and not (ply and PB.PlayerHostileTo(ply, base)) then return base end
	end
end

--- Players' vehicles and PB units parked at a depot, quiet for QUIET_S s, each at most once per EVERY_S s.
function R.Step()
	if not On() or not next(PB.Bases) then return end
	local now = CurTime()
	local r = PB.CV.ResupplyRadius:GetFloat()
	local r2 = r * r
	for _, ply in ipairs(player.GetHumans()) do
		local veh = ply:InVehicle() and ply:GetVehicle()
		local con = IsValid(veh) and veh.CFW_GetContraption and veh:CFW_GetContraption()
		if con and con.ents and now >= (con.PB_SupplyAt or 0) and now - (con.PB_HitAt or -99) >= QUIET_S then
			local base = DepotFor(veh:GetPos(), ply, r2)
			if base then
				con.PB_SupplyAt = now + EVERY_S
				local n = R.Contraption(Gather(con.ents))
				for i = #Buf, 1, -1 do Buf[i] = nil end -- drop the references until the next use
				if n > 0 then
					R.Served = (R.Served or 0) + 1
					PB.NotifyPlayer(ply, PB.L("note.resupplied", "%s depot: %d parts repaired, rearmed and refuelled.", base:GetFactionName(), n), Color(0, 208, 255))
				end
			end
		end
	end
	local units = PB.Units and PB.Units.List
	if not units then return end
	for _, u in ipairs(units) do
		if u.Alive and u.AtHome and IsValid(u.Base) and u.Pos and now >= (u.SupplyAt or 0) and now - (u.LastHit or -99) >= QUIET_S
			and u.Pos:DistToSqr(u.Base:GetPos()) <= r2 then
			u.SupplyAt = now + EVERY_S
			R.Contraption(u.Ents)
		end
	end
end

-- Being hit pauses the depot for that contraption (no repairing a tank mid-duel at the gate).
hook.Add("ACF_OnDamageEntity", "PB_ResupplyHit", function(ent)
	local con = IsValid(ent) and ent.CFW_GetContraption and ent:CFW_GetContraption()
	if con then con.PB_HitAt = CurTime() end
end)

if timer and timer.Create then timer.Create("PB_Resupply", TICK_S, 0, R.Step) end
