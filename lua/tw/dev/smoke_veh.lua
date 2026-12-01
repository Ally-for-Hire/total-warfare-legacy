-- Dev only: each live unit's drivetrain as the physics sees it. -> tw_live/veh.json
local out = {}
for _, unit in ipairs(TW.Units.All()) do
	local baseplate, parts = unit.Baseplate, unit.T or {}
	local row = { Id = unit.Id, Name = unit.Entry and unit.Entry.Name, Why = unit.Why, Pos = tostring(unit.Pos), Yaw = IsValid(baseplate) and math.floor(baseplate:GetAngles().y),
		Vel = IsValid(baseplate) and math.floor(baseplate:GetVelocity():Length()), Goal = unit.Order and tostring(unit.Order.Pos), Wheels = {}, Engines = 0, Gearboxes = 0,
		Mass = 0, EverMoved = unit.EverMoved }
	for ent in pairs(parts.Engines or {}) do if IsValid(ent) then row.Engines = row.Engines + 1 end end
	for ent in pairs(parts.Gearboxes or {}) do if IsValid(ent) then row.Gearboxes = row.Gearboxes + 1 end end
	if IsValid(baseplate) and baseplate.GetContraption and baseplate:GetContraption() then
		for ent in pairs(baseplate:GetContraption().ents or {}) do local phys = IsValid(ent) and ent:GetPhysicsObject() if IsValid(phys) then row.Mass = row.Mass + phys:GetMass() end end
	end
	for wheel in pairs(parts.Wheels or {}) do
		if IsValid(wheel) then
			local phys = wheel:GetPhysicsObject()
			local trace = util.TraceLine({ start = wheel:GetPos(), endpos = wheel:GetPos() - Vector(0, 0, 200), filter = function(ent) return ent:IsWorld() end })
			row.Wheels[#row.Wheels + 1] = { Model = wheel:GetModel(), Motion = IsValid(phys) and phys:IsMotionEnabled(), Spin = IsValid(phys) and math.floor(phys:GetAngleVelocity():Length()),
				Ground = math.floor(trace.Fraction * 200), Parent = IsValid(wheel:GetParent()), Mass = IsValid(phys) and math.floor(phys:GetMass()) }
		end
	end
	out[#out + 1] = row
end
file.Write("tw_live/veh.json", util.TableToJSON(out, true))
print("[TW smoke] wrote tw_live/veh.json")
