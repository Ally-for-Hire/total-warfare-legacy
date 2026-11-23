-- Dev only: each live unit's drivetrain as the physics sees it. -> pb_live/veh.json
local out = {}
for _, u in ipairs(PB.Units.All()) do
	local bp, t = u.Baseplate, u.T or {}
	local r = { Id = u.Id, Name = u.Entry and u.Entry.Name, Why = u.Why, Pos = tostring(u.Pos), Yaw = IsValid(bp) and math.floor(bp:GetAngles().y),
		Vel = IsValid(bp) and math.floor(bp:GetVelocity():Length()), Goal = u.Order and tostring(u.Order.Pos), Wheels = {}, Engines = 0, Gearboxes = 0,
		Mass = 0, EverMoved = u.EverMoved }
	for e in pairs(t.Engines or {}) do if IsValid(e) then r.Engines = r.Engines + 1 end end
	for e in pairs(t.Gearboxes or {}) do if IsValid(e) then r.Gearboxes = r.Gearboxes + 1 end end
	if IsValid(bp) and bp.GetContraption and bp:GetContraption() then
		for e in pairs(bp:GetContraption().ents or {}) do local p = IsValid(e) and e:GetPhysicsObject() if IsValid(p) then r.Mass = r.Mass + p:GetMass() end end
	end
	for w in pairs(t.Wheels or {}) do
		if IsValid(w) then
			local p = w:GetPhysicsObject()
			local tr = util.TraceLine({ start = w:GetPos(), endpos = w:GetPos() - Vector(0, 0, 200), filter = function(e) return e:IsWorld() end })
			r.Wheels[#r.Wheels + 1] = { Model = w:GetModel(), Motion = IsValid(p) and p:IsMotionEnabled(), Spin = IsValid(p) and math.floor(p:GetAngleVelocity():Length()),
				Ground = math.floor(tr.Fraction * 200), Parent = IsValid(w:GetParent()), Mass = IsValid(p) and math.floor(p:GetMass()) }
		end
	end
	out[#out + 1] = r
end
file.Write("pb_live/veh.json", util.TableToJSON(out, true))
print("[PB smoke] wrote pb_live/veh.json")
