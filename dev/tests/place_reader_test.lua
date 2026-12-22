-- Who reads place value (BUILD_PLAN.md section 4, "Heaven and earth"). Heaven writes rows under a side's faction name
-- (the general's Name, the war plan's SideNames); the general and the war plan never read them back, so their orders are
-- the same with or without rows (heaven_write_test.lua). A body is the reader: a man of the side that wrote a row must
-- find it on the cells he weighs, and go where it is worth going. The real writer (TW.General.Wish), the real side of a
-- base (TW.SideKey, sv_factions.lua) and the real squad mind (sv_mind.lua), on a fake engine of flat open ground.
return function(check, root)
	local gen = TW.General
	if not (gen and gen.Wish and gen.Wish.Set) then check(false, "place reader: TW.General.Wish is loaded (sv_general.lua)") return end
	local names = { "TW", "SERVER", "Vector", "IsValid", "CurTime", "hook", "MASK_SHOT", "MASK_NPCSOLID", "util", "timer", "SysTime", "engine", "player",
		"CreateConVar", "FCVAR_ARCHIVE", "D_HT", "ErrorNoHaltWithStack" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = _G[name] end
	local wishOf = gen.Wish.Of
	local now, hooks, errors = 0, {}, {}
	SERVER, MASK_SHOT, MASK_NPCSOLID, FCVAR_ARCHIVE, D_HT = true, 1, 2, 1, 1
	local vValue = {}
	vValue.__index = vValue
	local function Vec(x, y, z) if type(x) == "table" then return setmetatable({ x = x.x, y = x.y, z = x.z }, vValue) end return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vValue) end
	vValue.__add = function(a, b) return Vec(a.x + b.x, a.y + b.y, a.z + b.z) end
	vValue.__sub = function(a, b) return Vec(a.x - b.x, a.y - b.y, a.z - b.z) end
	vValue.__mul = function(a, b) if type(a) == "number" then a, b = b, a end return Vec(a.x * b, a.y * b, a.z * b) end
	function vValue:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
	function vValue:LengthSqr() return self:Dot(self) end
	function vValue:DistToSqr(o) return (self - o):LengthSqr() end
	function vValue:Distance(o) return math.sqrt(self:DistToSqr(o)) end
	function vValue:GetNormalized() local l = math.sqrt(self:LengthSqr()) return Vec(self.x / l, self.y / l, self.z / l) end
	Vector = Vec
	IsValid = function(e) return e ~= nil end
	CurTime = function() return now end
	SysTime = os.clock
	timer, engine, player = { Create = function() end, Remove = function() end }, { TickInterval = function() return 1 / 66 end }, { GetHumans = function() return {} end }
	ErrorNoHaltWithStack = function(text) errors[#errors + 1] = text end
	util = { -- open ground: the plane z = 0 and nothing standing on it
		TraceLine = function(tr)
			local out, a, b = tr.output, tr.start, tr.endpos
			out.Hit, out.StartSolid, out.HitPos = false, false, nil
			if b.z < 0 and a.z > 0 then
				local k = a.z / (a.z - b.z)
				out.Hit, out.HitPos = true, Vec(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, 0)
			end
		end,
		TraceHull = function(tr) tr.output.Hit = false end,
	}
	TW = { Infantry = {}, General = gen, Predict = { Below = function(x) if x <= -1 then return 0 elseif x >= 1 then return 1 end
		if x < 0 then return (x + 1) ^ 2 / 2 end return 1 - (1 - x) ^ 2 / 2 end }, Friendly = function() return false end }
	hook = { Add = function() end, Remove = function() end } -- sv_factions.lua's own hooks are not part of this test
	dofile(root .. "lua/tw/sv_factions.lua")
	hook = { Add = function(event, id, f) hooks[event] = hooks[event] or {} hooks[event][id] = f end, Remove = function() end }
	TW.Friendly = function() return false end
	TW.Infantry.Alarm, TW.Infantry.ATVisible = function() end, function() return true end
	TW.CV = { Mind = { GetInt = function() return 2 end }, MindTrace = { GetInt = function() return 0 end } }
	for _, f in ipairs({ "sv_cascade", "sv_field", "sv_signal", "sv_infantry_heat", "sv_infantry_hear", "sv_place", "sv_choose", "sv_belief", "sv_mind" }) do
		dofile(root .. "lua/tw/" .. f .. ".lua")
	end
	local m, place = TW.Mind, TW.Place
	local cellValue = 256 -- small enough that the spots a man weighs around him lie in different cells
	TW.Know = { CellAt = function(x, y) return (math.floor(x / cellValue) + 100) * 1000 + math.floor(y / cellValue) + 100 end }

	local serial = 0
	local function Body(x, y)
		serial = serial + 1
		local e = { Pos = Vec(x, y, 0), Id = serial }
		function e:GetPos() return Vec(self.Pos) end
		function e:Health() return 100 end
		function e:GetMaxHealth() return 100 end
		function e:EntIndex() return self.Id end
		function e:NextThink() end
		function e:GetClass() return "tw_soldier" end
		function e:StopGoal() self.Goal, self.TWGoalPos = nil, nil end
		function e:IsNPC() return true end
		function e:IsNextBot() return false end
		function e:IsPlayer() return false end
		function e:WorldSpaceCenter() return self.Pos + Vec(0, 0, 40) end
		function e:Disposition() return D_HT end
		function e:GetForward() return Vec(1, 0, 0) end
		function e:GetOwner() return nil end
		return e
	end
	local function Base(faction, alliance)
		return { GetFactionName = function() return faction end, GetAlliance = function() return alliance end, GetPersistID = function() return "00000001abcdef" end }
	end
	local function Tick(seconds, walker) -- Walker walks toward his goal at a man's pace (sv_mind.lua's SPEED, 200 u/s)
		for _ = 1, math.floor(seconds / 0.05 + 1e-6) do
			now = now + 0.05
			local goal = walker and walker.Goal
			if goal then
				local d = Vec(goal.x - walker.Pos.x, goal.y - walker.Pos.y, 0)
				local len = math.sqrt(d:LengthSqr())
				walker.Pos = len <= 10 and Vec(goal.x, goal.y, 0) or walker.Pos + d * (10 / len)
			end
			for _, f in pairs(hooks.Think or {}) do f() end
		end
	end
	-- One man of Base's side; a gun heard far off along +x; Write puts heaven's rows down. Returns the cell he ends up in.
	local wantedValue = Vec(-346, -200, 0) -- a spot he weighs (400 u out, 210 degrees), in a cell no other spot of his lies in
	local function Run(base, write, goal) -- Goal: where his squad is ordered to
		for k in pairs(m.Squads) do m.Squads[k] = nil end
		for k in pairs(place.Rows) do place.Rows[k] = nil end
		gen.Wish.Of = {}
		local man, gun = Body(0, 0), Body(2000, 0)
		local squad = { Members = { man }, Base = base, Id = 1, Pos = Vec(0, 0, 0), Order = goal and { Type = "capture", Pos = goal } or nil }
		man.TW_Squad, man.Enemy = squad, gun
		TW.Infantry.Squads = { squad }
		Tick(0.3)
		write()
		for _, f in pairs(hooks.EntityFireBullets or {}) do
			f(gun, { Src = gun.Pos + Vec(0, 0, 64), Dir = Vec(-1, 0, 0), Attacker = gun, Damage = 15, Num = 1, Spread = Vec(0.03) })
		end
		Tick(4, man)
		return TW.Know.CellAt(man.Pos.x, man.Pos.y), man.TW_Mind
	end
	local function Wish(side) -- as the general's G:WishPlace and the war plan write: rows under the side's faction name
		return function()
			local rows = {}
			gen.Wish.Row(rows, wantedValue, place.MAX_VALUE, now, now + 600)
			gen.Wish.Set(side, "test", rows, now)
		end
	end
	local wanted = TW.Know.CellAt(wantedValue.x, wantedValue.y)

	local rebels = Base("Rebels", 0)
	local cell, minded = Run(rebels, Wish("Rebels"))
	check(minded and place.Value("Rebels", wanted, now) > 0, "place reader: the man decides by the mind and his faction's row is held")
	check(cell == wanted, "place reader: a man goes to the cell his own faction's heaven values (" .. tostring(cell) .. ", wanted " .. wanted .. ")")
	cell = Run(Base("Rebels", 3), Wish("Rebels"))
	check(cell == wanted, "place reader: an allied side's man reads his faction's rows too (" .. tostring(cell) .. ")")
	-- the opposites: the same row for another side, or no row at all (the judge's arm with every write refused), draws nobody
	cell = Run(rebels, Wish("Combine"))
	check(cell ~= wanted, "place reader: another side's row does not move him (" .. tostring(cell) .. ")")
	local write = place.Write
	place.Write = function() return false end
	cell = Run(rebels, Wish("Rebels"))
	place.Write = write
	check(cell ~= wanted, "place reader: with every place write refused he does not go there (" .. tostring(cell) .. ")")
	-- the wish is for those it sent: a squad ordered elsewhere is not paid for standing where others wait
	cell = Run(rebels, Wish("Rebels"), Vec(200, 6000, 0))
	check(cell ~= wanted, "place reader: a squad ordered elsewhere is not held by a place others are wanted at (" .. tostring(cell) .. ")")
	cell = Run(rebels, Wish("Rebels"), Vec(wantedValue))
	check(cell == wanted, "place reader: a squad ordered to the wanted place goes there (" .. tostring(cell) .. ")")
	check(#errors == 0, "place reader: no error thrown while deciding (" .. tostring(errors[1]) .. ")")

	for k in pairs(m.Squads) do m.Squads[k] = nil end
	gen.Wish.Of = wishOf
	for _, name in ipairs(names) do _G[name] = saved[name] end
end
