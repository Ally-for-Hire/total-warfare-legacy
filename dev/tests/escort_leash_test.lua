-- An escort that falls ESCORT_LEASH behind its vehicle lets go and takes a spare job (the general's zone or hunt), and
-- does not take another escort for ESCORT_REST s: on a large map a walking squad never catches a driving vehicle.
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
	local near = { Alive = true, Pos = Vector(300, 0, 0), Activated = true }
	inf.AssignEscorts(base, { s }, { near }, nil, 110)
	check(s.Escort == nil, "escort leash: it rests from escorting for a while")
	inf.AssignEscorts(base, { s }, { near }, nil, 100 + inf.ESCORT_REST + 1)
	check(s.Escort == near, "escort leash: then escorts again")
	local close = { Alive = true, Pos = Vector(1000, 0, 0), Activated = true }
	local t = { Pos = Vector(0, 0, 0) }
	inf.Attach(t, close)
	inf.AssignEscorts(base, { t }, {}, nil, 100)
	check(t.Escort == close, "escort leash: a squad keeping up stays on")
	inf.Hunt, inf.AssignSpare, PB.CV = savedHunt, savedSpare, savedCV
end
