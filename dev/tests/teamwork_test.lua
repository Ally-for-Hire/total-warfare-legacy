-- Order timing (sv_ripple.lua) and arms working together (sv_combined.lua).
return function(check, root)
	local savedTW, savedCreate = TW, timer.Create
	timer.Create = function() end
	TW = { Units = { Commandable = function(u) return not u.Errand end } }
	dofile(root .. "lua/tw/sv_ripple.lua")
	dofile(root .. "lua/tw/sv_combined.lua")
	local r, c = TW.Ripple, TW.Combined
	r.Rand = function() return 0.5 end

	local function Unit(x) return { Alive = true, Pos = Vector(x, 0, 0), SetOrder = function(self, o) self.Order = o end } end
	local near, far = Unit(100), Unit(6000)
	local move = { Type = "attack", Task = "assault", Pos = Vector(9000, 0, 0) }
	r.Order(near, move, Vector(0, 0, 0), 0)
	r.Order(far, move, Vector(0, 0, 0), 0)
	check(near.Order == nil and far.Order == nil, "ripple: nobody obeys at once")
	r.Think(1.2)
	check(near.Order == move and far.Order == nil, "ripple: the near one goes first")
	r.Think(10)
	check(far.Order == move, "ripple: the far one follows")
	local back = { Type = "retreat", Pos = Vector(0, 0, 0) }
	r.Order(far, back, Vector(0, 0, 0), 10)
	check(far.Order == back, "ripple: a retreat is obeyed at once")

	local late = Unit(100)
	c.Prep("base", 0)
	r.Order(late, move, Vector(0, 0, 0), 0, c.NotBefore("base", move, 0))
	r.Order(late, move, Vector(0, 0, 0), 4, c.NotBefore("base", move, 4))
	r.Think(c.PREP - 1)
	check(late.Order == nil, "barrage: the wave waits for H-hour")
	r.Think(c.PREP + 3)
	check(late.Order == move, "barrage: replanning does not postpone it")
	check(c.NotBefore("base", { Task = "defend" }, 0) == nil, "barrage: only the assault waits")

	local sent = {}
	local function Move(man, pos) man.TW_Goal = pos sent[#sent + 1] = man end
	local function Man(x, enemy) return { GetPos = function() return Vector(x, 0, 0) end, GetEnemy = function() return enemy end } end
	local squad = { Members = {}, RippleN = 1 }
	local lead, last, busy = Man(0), Man(900), Man(300, {})
	squad.Members = { lead, last, busy }
	lead.TW_Squad, last.TW_Squad, busy.TW_Squad = squad, squad, squad
	local goal = Vector(5000, 0, 0)
	check(r.Hold(lead, goal, true, Move, 0) and r.Hold(last, goal, true, Move, 0), "ripple: soldiers take a moment")
	check(not r.Hold(busy, goal, true, Move, 0), "ripple: a man fighting moves at once")
	r.Think(1)
	check(#sent == 1 and sent[1] == lead, "ripple: the word passes from the first man")
	r.Think(8)
	check(#sent == 2 and not r.Hold(last, Vector(9000, 0, 0), true, Move, 8), "ripple: the next step of the same move is not waited for")

	local foe, guard = c.Pressing({ { Cls = "inf", Pos = Vector(100, 0, 0) }, { Cls = "armor", Pos = Vector(4000, 0, 0) } }, { Vector(0, 0, 0) })
	check(foe and foe.x == 4000 and guard.x == 0, "AT cover: armour near our ground, not infantry")
	local x, y = c.AmbushSpot(foe, guard, 1)
	check(x > 0 and x < 4000 and y == 0, "AT cover: the team waits between the two")
	TW, timer.Create = savedTW, savedCreate
end
