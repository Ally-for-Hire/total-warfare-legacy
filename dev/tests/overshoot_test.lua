-- Vehicles overshot infantry (owner). The main gun fired once it pointed within 70 u of the aim point at any range: that
-- is a vehicle's size, and a shell passing 70 u over a soldier's chest clears his head. A soldier is aimed at low (a
-- high miss still hits him, a low one bursts at his feet) and the gun waits until it is on a soldier-sized circle.
return function(check)
	local units = PB.Units
	local function Gun(dirZ)
		local f = Vector(1, 0, dirZ)
		f:Normalize()
		return { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 0) end, GetForward = function() return f end }
	end
	local aim = Vector(2000, 0, 0)
	local high = Gun(60 / 2000) -- passes 60 u above the aim point at 2000 u
	check(units.Aligned(high, 0.6, aim, 2000, nil, units.AimRadius({ Unit = {} })), "overshoot: 60 u off at 2000 u is on a vehicle")
	check(not units.Aligned(high, 0.6, aim, 2000, nil, units.AimRadius({ Npc = {} })), "overshoot: 60 u above a soldier is not on him: the gun waits")
	check(units.Aligned(Gun(15 / 2000), 0.2, aim, 2000, nil, units.AimRadius({ Npc = {} })), "overshoot: 15 u off a soldier is on him")

	local feet = Vector(500, 0, 100)
	local npc = { IsValid = function() return true end, GetPos = function() return feet end, WorldSpaceCenter = function() return Vector(500, 0, 136) end }
	local p = units.AimPointFor({ Diff = {} }, { Npc = npc })
	check(p.z < 136 and p.z >= 110, "overshoot: a soldier is aimed at below the chest, near the knees (z " .. p.z .. ")")
end
