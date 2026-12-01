-- The ACF provider: registers ACF-3 with the provider registry (sv_providers.lua) and answers the operations the engine asks
-- of providers. Repair is ACF's own repair path (the one weapons/acf_torch uses: direct heal, then ACF_OnRepaired and
-- ACF.RefreshCondition, never fake negative damage).
TW = TW or {}

local function Repair(list)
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

TW.Providers.Register("acf", { Available = function() return ACF ~= nil end, Repair = Repair, Blast = Blast, Smoke = Smoke, Measure = Measure, Contraption = Contraption, Mounted = Mounted })

-- Being hit pauses the depot for that contraption (no repairing a tank mid-duel at the gate; sv_resupply.lua reads TW_HitAt).
hook.Add("ACF_OnDamageEntity", "TW_ResupplyHit", function(ent)
	local con = IsValid(ent) and ent.CFW_GetContraption and ent:CFW_GetContraption()
	if con then con.TW_HitAt = CurTime() end
end)
