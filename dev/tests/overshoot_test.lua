-- Vehicles overshot infantry (owner). The main gun fired once it pointed within 70 u of the aim point at any range: that
-- is a vehicle's size, and a shell passing 70 u over a soldier's chest clears his head. A soldier is aimed at low (a
-- high miss still hits him, a low one bursts at his feet) and the gun waits until it is on a soldier-sized circle.
return function(check)
	local units = TW.Units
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

	-- Main guns miss. Live on gm_genesis fights run at 10 000 to 14 000 u: the gun fired 0.6 degrees
	-- off (136 u at 13 000) and the crew's wobble never fell under 0.56 degrees (127 u), twice a tank's half height.
	local far = Vector(13000, 0, 0)
	check(not units.Aligned(Gun(100 / 13000), units.MAIN_GATE, far, 13000, nil, 70), "gunnery: 100 u off at 13000 u is not laid")
	check(units.Aligned(Gun(50 / 13000), units.MAIN_GATE, far, 13000, nil, 70), "gunnery: 50 u off at 13000 u is laid")
	local regular = { AimError = 1.6, Settle = 3 }
	check(units.AimSpread and units.AimSpread(regular, 30, 13000) < 60, "gunnery: a settled crew's wobble fits a tank at range")
	check(units.AimSpread and units.AimSpread(regular, 0, 13000) > 250, "gunnery: the first look is still rough")
	-- A turret computer lays the barrel above the aim point: the gate judges the point the turret was told, or a long shot
	-- is only ever "laid" while the barrel is still on its way up (it falls short).
	local fc = setmetatable({ Ctrl = { GetTable = function() return { Drop = 120, TravelTime = 0.5 } end, GetEnableFCS = function() return false end },
		Vel = Vector(40, 0, 0), UsesFCS = true }, { __index = units.Meta })
	local laid = fc.LaidPoint and fc:LaidPoint(far)
	check(laid and math.abs(laid.z - 120) < 1 and math.abs(laid.x - 12980) < 1, "gunnery: the gate follows the computer's drop and drift")

	local function Ent(map) return { IsValid = function() return true end, CreatedByMap = function() return map end } end
	check(units.MapSolid(Ent(true)) and not units.MapSolid(Ent(false)) and not units.MapSolid(nil),
		"gunnery: a map door in the way blocks the shot like the world; a spawned thing does not")

	check(units.Wasted(1 - 523 / 12588, 12588) and not units.Wasted(1 - 120 / 12588, 12588),
		"gunnery: a shot stopped 500 u short is held; one that lands beside the target is not")

	local feet = Vector(500, 0, 100)
	local npc = { IsValid = function() return true end, GetPos = function() return feet end, WorldSpaceCenter = function() return Vector(500, 0, 136) end }
	local p = units.AimPointFor({ Diff = {} }, { Npc = npc })
	check(p.z < 136 and p.z >= 110, "overshoot: a soldier is aimed at below the chest, near the knees (z " .. p.z .. ")")
end
