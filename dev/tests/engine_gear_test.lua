-- One way to switch a vehicle's engines and put it in first gear (review P1-2, owner STATE 153). Spawn, the drive
-- self-test, shutdown, sleep and wake all did it by hand; the self-test's copy forgot the end and intermediate gearboxes,
-- so a vehicle whose gearbox chain was in neutral failed its test and was refunded.
return function(check, root)
	local meta = PB.Units.Meta
	local function Part()
		local p = { In = {} }
		p.IsValid = function() return true end
		p.TriggerInput = function(_, k, v) p.In[k] = v end
		return p
	end
	local e1, e2, gb, ends, mid = Part(), Part(), Part(), Part(), Part()
	local t = { Engines = { [e1] = true, [e2] = true }, Gearbox = gb, GearboxEnds = { [ends] = true }, GearboxIntermediates = { [mid] = true } }
	local u = setmetatable({ T = t }, { __index = meta })
	check(meta.SetEngines and meta.EngageGear1, "engines: Unit:SetEngines and Unit:EngageGear1 exist")
	if not (meta.SetEngines and meta.EngageGear1) then return end
	u:SetEngines(true)
	check(e1.In.Active == true and e2.In.Active == true, "engines: on switches every engine on")
	u:SetEngines(false)
	check(e1.In.Active == false and e2.In.Active == false, "engines: off switches every engine off")
	u:EngageGear1()
	check(gb.In.Gear == 1 and ends.In.Gear == 1 and mid.In.Gear == 1, "engines: first gear on the gearbox and its end and intermediate boxes")
	local bare = setmetatable({ T = {} }, { __index = meta })
	bare:SetEngines(true) bare:EngageGear1()
	check(true, "engines: a vehicle with no engines or gearboxes is a no-op")
	local src = io.open(root .. "lua/pb/sv_unit.lua"):read("*a") .. io.open(root .. "lua/pb/sv_unit_dormancy.lua"):read("*a")
		.. io.open(root .. "lua/pb/sv_unit_stall.lua"):read("*a") .. io.open(root .. "lua/pb/sv_unit_spawn.lua"):read("*a")
	local _, loops = src:gsub('t%.Engines or {}%) do if IsValid', "")
	check(loops == 0, "engines: no hand-written engine loops left in sv_unit.lua (" .. loops .. ")")
end
