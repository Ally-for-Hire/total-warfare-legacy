-- An escort that falls ESCORT_LEASH behind its vehicle lets go and takes a spare job (the general's zone or hunt): on a
-- large map a walking squad never catches a driving vehicle. It does not take that vehicle back while it is still out
-- of the leash, but any vehicle in reach (or that one, come back) at once: no rest clock.
return function(check, root)
	local inf = PB.Infantry
	check(inf.ESCORT_LEASH, "escort leash: Inf.ESCORT_LEASH exists")
	if not inf.ESCORT_LEASH then return end
	local savedHunt, savedSpare, savedCV = inf.Hunt, inf.AssignSpare, PB.CV
	local function Num(v) return { GetInt = function() return v end, GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	PB.CV = setmetatable({ ATRange = Num(3000) }, { __index = savedCV })
	inf.Hunt = function() return false end
	local spare = 0
	inf.AssignSpare = function() spare = spare + 1 end
	local base = { GetPos = function() return Vector(0, 0, 0) end }
	local far = { Alive = true, Pos = Vector(inf.ESCORT_LEASH + 500, 0, 0), Activated = true }
	local s = { Pos = Vector(0, 0, 0) }
	inf.Attach(s, far)
	inf.AssignEscorts(base, { s }, {}, nil, 100)
	check(s.Escort == nil and far.Squad == nil and spare == 1, "escort leash: a squad left far behind lets its vehicle go and takes a spare job")
	far.Pos = Vector(inf.ESCORT_LEASH + 200, 0, 0)
	inf.AssignEscorts(base, { s }, { far }, nil, 101)
	check(s.Escort == nil, "escort leash: the vehicle it lost is not taken back while still out of the leash")
	local near = { Alive = true, Pos = Vector(300, 0, 0), Activated = true }
	inf.AssignEscorts(base, { s }, { near }, nil, 102)
	check(s.Escort == near, "escort leash: a vehicle in reach is escorted at once")
	inf.Attach(s, nil)
	far.Pos = Vector(1500, 0, 0)
	inf.AssignEscorts(base, { s }, { far }, nil, 103)
	check(s.Escort == far, "escort leash: the lost vehicle, come back within the leash, can be escorted again")
	check(inf.ESCORT_REST == nil, "escort leash: no rest clock")
	local close = { Alive = true, Pos = Vector(1000, 0, 0), Activated = true }
	local t = { Pos = Vector(0, 0, 0) }
	inf.Attach(t, close)
	inf.AssignEscorts(base, { t }, {}, nil, 100)
	check(t.Escort == close, "escort leash: a squad keeping up stays on")
	-- Carriers first: a squad walks a little further to a Transport or IFV it can ride (sv_infantry_ride.lua).
	local tank = { Alive = true, Activated = true, Role = "MBT", Pos = Vector(1000, 0, 0) }
	local apc = { Alive = true, Activated = true, Role = "Transport", Pos = Vector(1800, 0, 0) }
	local c = { Pos = Vector(0, 0, 0) }
	inf.AssignEscorts(base, { c }, { tank, apc }, nil, 200)
	check(c.Escort == apc, "carriers: a squad picks a nearby carrier over a closer tank")
	inf.Attach(c, nil)
	apc.Pos = Vector(3000, 0, 0)
	inf.AssignEscorts(base, { c }, { tank, apc }, nil, 201)
	check(c.Escort == tank, "carriers: but not one far beyond the tank")
	inf.Attach(c, nil)
	inf.Hunt, inf.AssignSpare, PB.CV = savedHunt, savedSpare, savedCV
end
