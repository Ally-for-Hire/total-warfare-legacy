-- What an act is worth to one man (BUILD_PLAN.md section 4), in exactly four terms through TW.Place.Sum: the harm done
-- to believed enemies, minus self-regard times the summed worth of ours (him and his mates) times the harm each takes,
-- plus what the place is worth, plus what going there would find out. No condition names a situation. Pure: the caller
-- gives the facts (where cells are, how much of a body at one is exposed to another, what weapons do, where the mates
-- will be, how much fire each enemy feels now) and the heat module (sv_infantry_heat.lua) must be loaded.
--
-- Fire spoils aim: the game multiplies a shaken shooter's spread by Heat.Spread(level), so an enemy's hit chance on a body
-- is rated with his spread at the fire level he feels at that time. That level is what he feels now (world.Fire(cell)) plus
-- the rounds the plan already puts on him (each mate who has a line, then the man himself once there), every round
-- weighing what the heat module weighs it and fading with the signal's own half-life. A man who crosses is scored against
-- the level at the time he crosses, so going now costs until rounds have landed, with no rule that waits. The window is
-- the same for what he does and what is done to him: both run from his arrival to two look-aheads from now. Mates who
-- fire are placed in the plan first (the caller lists them in `man.Mates`).
--
-- One enemy is one stream of fire. Over the look-ahead he spends it on the bodies he can reach, each in proportion to
-- what shooting it is worth to him (his own value, one step deep: the worth he would take off that body, plus the harm it
-- would do him that he would stop). So a man's risk from a gun depends on who else the gun is busy with: a mate in its
-- sight who fires on it takes the stream off him, and hiding hands his share to the mates still seen. A body that comes
-- into a gun's sight is not hit until the gunner looks again and turns to it, so a walk far off where his rounds are
-- going is cheap for that long. A life ends once, on both sides: a man's rounds on an enemy are worth what they add to
-- the mates' rounds already planned on him, and an enemy's stream lasts only as long as he does under all of them, which
-- is why a clear shot at a gun from the side is worth more than the gun itself. Rounds a mate stands in front of are
-- never fired.

TW = TW or {}
TW.Choose = TW.Choose or {}
local C = TW.Choose
C.MEN, C.ACTS, C.PASSES, C.NEAR = 32, 64, 8, 8 -- bounds: men planned together, acts one man weighs, passes of the plan, observers one look weighs
C.CALM = 1e-3 -- harm (shares of a man's health, summed) under which a plan needs no rival
C.Seeds = C.Seeds or { Asked = 0, Second = 0, Won = 0 } -- plans made, rivals settled, rivals that won
C.Yield = C.Yield or nil -- optional: called before each value, so a caller with a time budget can pause between acts
local exp, sqrt, max, min, acos, deg, log = math.exp, math.sqrt, math.max, math.min, math.acos, math.deg, math.log

local function Range(world, a, b)
	local x, y, z = world.X[a] - world.X[b], world.Y[a] - world.Y[b], world.Z[a] - world.Z[b]
	return sqrt(x * x + y * y + z * z)
end

-- The chance one round from `range` hits a body `size` wide and tall, with the engine's spread (sv_predict.lua's Below)
-- times `spoil`, the shooter's shake (1: steady).
local function Hit(item, size, range, spoil)
	local below = TW.Predict.Below
	local reach = max(range, 1) * item.Spread * spoil
	local w, h = size.W * 0.5 / reach, size.H * 0.5 / reach
	return (below(w) - below(-w)) * (below(h) - below(-h))
end

-- Shares of a body's health per second that `item`, firing all the time from `from`, takes off a body at `at`.
local function Rate(world, item, size, hp, from, at, spoil)
	local open = world.Exposed(from, at) -- 0: nothing of a body at `at` can be reached from `from`
	if open <= 0 then return 0 end
	return item.Rate * open * Hit(item, size, Range(world, from, at), spoil or 1) * item.Damage / hp
end

-- Our rounds from `from` at `c` with our own spread shaken by `shake`: none when a mate stands where they would land
-- (the soldier holds the shot).
local function Reach(world, item, size, hp, from, c, shake)
	if world.Blocked and world.Blocked(from, c) then return 0 end
	return Rate(world, item, size, hp, from, c, shake)
end

-- Fire felt per second by an enemy squad at `c` from `item` fired from `from`: each round that passes the squad is one
-- signal of strength Heat.Weight(damage / RIFLE_DMG) at the squad's place (Heat.Shot, Heat.Add), so the weight times the
-- rounds a second, when the rounds can land there (a line, nothing a mate stands in front of).
local function Feed(world, item, from, c)
	if (world.Blocked and world.Blocked(from, c)) or world.Exposed(from, c) <= 0 then return 0 end
	local heat = TW.Infantry.Heat
	return heat.Weight(item.Damage / heat.RIFLE_DMG) * item.Rate
end

-- The fire level enemy i feels at `c` at `t` seconds from now: what he feels now fading, plus `feed` a second from the
-- plan, each round fading from the moment it lands (a stream of weight `feed` from 0 to t sums to feed * k * (1 - fade)).
local function Level(fire, feed, t)
	local half = TW.Infantry.Heat.HALF
	return fire * 0.5 ^ (t / half) + feed * half / log(2) * (1 - 0.5 ^ (t / half))
end

-- The shake of our own aim at cell `x` at `t` seconds from now: the game shakes every soldier by the fire his squad feels
-- (tw_soldier.lua's TW_ShakeMul). That is what it feels now (world.Felt(cell): Heat.Level of our squad; nil: none) plus
-- the enemies' rounds, each believed cell weighted by its chance, that can land there.
local function Shake(world, enemies, x, t)
	local feed = 0
	for _, e in ipairs(enemies) do
		for c, p in pairs(e.Belief.P) do feed = feed + p * Feed(world, e.Item, c, x) end
	end
	return TW.Infantry.Heat.Spread(Level(world.Felt and world.Felt(x) or 0, feed, t))
end

-- What shooting `body` at cell `x` is worth per second to enemy `e` at cell `c` (he weighs it as we would: a man like
-- ours, with the same self-regard), and the rate at which he would hurt it, with his spread spoiled by `spoil`.
local function Draw(world, e, c, body, x, regard, horizon, spoil, shake)
	local hurt = Rate(world, e.Item, body.Size, body.HP, c, x, spoil)
	if hurt <= 0 then return 0, 0 end
	local threat = 1 - exp(-Reach(world, body.Item, e.Size, e.HP, x, c, shake) * horizon)
	return hurt * (body.W + regard * e.W * threat), hurt
end

-- Seconds before an enemy at `c` can put rounds on a body that comes into his sight at `x`: until he looks again, then
-- the turn past what his arms reach from where his rounds are going now. Facts he does not show cost no time.
local function Late(world, e, c, x)
	local wait = (e.Look or 0) * 0.5 -- he looks again, on average, half a look from now
	local f = e.Facing
	if not (f and e.Turn and e.Turn > 0) then return wait end
	local dx, dy = world.X[x] - world.X[c], world.Y[x] - world.Y[c]
	local len = sqrt(dx * dx + dy * dy)
	if len <= 0 then return wait end
	local off = deg(acos(min(1, max(-1, (dx * f.x + dy * f.y) / len))))
	return wait + max(0, off - (e.Arc or 0)) / e.Turn
end

-- The share of the look-ahead an enemy is expected to stay alive while `dealt` (shares of his health over it) lands.
local function Alive(dealt)
	if dealt <= 1e-6 then return 1 end
	return (1 - exp(-dealt)) / dealt
end

--- What the plan already holds, per enemy and per cell he may be at: the fire he feels now (Fire) and the plan's mates'
--- fire on him a second (Feed); each mate's draw on his fire and the rate he would hurt that mate (Each), their sum
--- (Pull), and the mates' planned rounds on him over the window (Dealt). The mates' draws are rated with his aim at the
--- middle of the window (one look-ahead from now). world.Fire(cell): the level his squad feels now, Heat.Level(squad)
--- (the sum of hostile "fire" signal on the ground the squad stands on; nil: none).
--- man.Mates: { { At = cell, W, HP, Size, Item }, ... }, where each mate will be.
function C.Field(world, man, enemies, horizon)
	local field, mates, shakes = {}, man.Mates or {}, {}
	for k, m in ipairs(mates) do shakes[k] = not m.Down and Shake(world, enemies, m.At, horizon) or nil end
	for i, e in ipairs(enemies) do
		local each, pull, dealt, fire, feed = {}, {}, {}, {}, {}
		for c in pairs(e.Belief.P) do
			fire[c] = world.Fire and world.Fire(c) or 0
			local f = 0
			for _, m in ipairs(mates) do if not m.Down then f = f + Feed(world, m.Item, m.At, c) end end
			feed[c] = f
			local spoil = TW.Infantry.Heat.Spread(Level(fire[c], f, horizon))
			local list, sum, d = {}, 0, 0
			for k, m in ipairs(mates) do
				if m.Down then -- a man down is not shot at and does not fire
					list[k] = { Q = 0, Hurt = 0 }
				else
					local q, hurt = Draw(world, e, c, m, m.At, man.SelfRegard, horizon, spoil, shakes[k])
					list[k], sum = { Q = q, Hurt = hurt }, sum + q
					d = d + Reach(world, m.Item, e.Size, e.HP, m.At, c, shakes[k]) * 2 * horizon
				end
			end
			each[c], pull[c], dealt[c] = list, sum, d
		end
		field[i] = { Each = each, Pull = pull, Dealt = dealt, Fire = fire, Feed = feed }
	end
	return field
end

-- What going to the act's cell would find out: act.Info (the worth of what it would find out, if the caller knows it) plus
-- world.Knowing(cell, mates, man), the worth of looking from there beyond what the mates' cells already show (sv_belief.lua),
-- counted by the chance he lives through the act (exp(-harm), as the harm term prices his death): a look he does not live
-- to make finds nothing out.
local function Knowing(world, man, act, harm)
	return ((act.Info or 0) + (world.Knowing and world.Knowing(act.To, man.Mates or {}, man) or 0)) * exp(-harm)
end

--- The chance a mate who is down (m.Down = { Left = seconds until he bleeds out, Kneel = seconds a helper needs by him })
--- dies: 1 with nobody coming; with this act ending on his cell in time (`arrive` seconds from now), the chance the man
--- does not live to kneel by him (`harm`, shares of his health taken); 0 when a mate the plan has on his cell is there
--- (what becomes of that mate is that mate's own harm). Two men sent to one are not worth more than one.
function C.Lost(m, mates, act, arrive, harm)
	for _, o in ipairs(mates) do
		if o ~= m and not o.Down and o.At == m.At then return 0 end
	end
	if act and act.To == m.At and arrive + m.Down.Kneel <= m.Down.Left then return 1 - exp(-harm) end
	return 1
end

--- When he is there and for how long: he arrives after the walk and stays to two look-aheads from now, or for act.Stay
--- seconds when the act is one he finishes by that time and leaves (kneeling by a mate).
function C.Window(world, man, act, horizon)
	local spent, at = 0, man.At
	for _, cell in ipairs(act.Path) do spent, at = spent + Range(world, at, cell) / man.Speed, cell end
	local left = max(0, horizon - spent)
	return horizon - left, min(left + horizon, act.Stay or math.huge)
end

--- act: { To = cell, Path = { cells walked through, To last }, Info = worth of what it would find out, Stay = seconds he
--- stays there if he leaves after a fixed time, Gain = what getting there is worth once, however long he stays }. horizon: how
--- far ahead a man looks (seconds). enemies: { { Belief, Item, Size, HP, W, Facing?, Look?, Arc?, Turn? }, ... }.
--- field: C.Field (made here when nil). Returns the value in requisition points, the harm he expects to take (shares
--- of his health) and the first term alone: the worth he takes off the enemy that his mates' planned rounds do not.
function C.Value(world, man, act, enemies, horizon, field)
	field = field or C.Field(world, man, enemies, horizon)
	local regard, mates = man.SelfRegard, man.Mates or {}
	local arrive, window = C.Window(world, man, act, horizon)
	local spent, at
	local shake = Shake(world, enemies, act.To, arrive + window / 2) -- ours, where he ends up, over his window
	local taken, late, shot, alive, own = {}, {}, {}, {}, {}
	for i, e in ipairs(enemies) do
		taken[i], late[i], shot[i], alive[i], own[i] = 0, {}, {}, {}, {}
		for c in pairs(e.Belief.P) do
			if world.Exposed(c, man.At) > 0 then late[i][c] = 0 end -- in his sight already: no grace
			shot[i][c] = Reach(world, man.Item, e.Size, e.HP, act.To, c, shake) * window -- our rounds from where this act ends
			alive[i][c] = Alive(field[i].Dealt[c] + shot[i][c])
			own[i][c] = Feed(world, man.Item, act.To, c)
		end
	end
	-- the enemy's spread at `c` at time t: what he feels, the plan's rounds, and the man's own once he is there
	local function Spoil(i, c, t)
		local f = field[i]
		local level = Level(f.Fire[c], f.Feed[c], t)
		if t > arrive then level = level + Level(0, own[i][c], t - arrive) end
		return TW.Infantry.Heat.Spread(level)
	end
	-- his share of enemy i's stream from cell c over [from, to] at cell x, less the time the gun needs to come to him
	local function Take(i, e, c, x, from, to, q, hurt)
		if not q then q, hurt = Draw(world, e, c, man, x, regard, horizon, Spoil(i, c, (from + to) / 2)) end
		if hurt <= 0 then return 0 end
		local owed = late[i][c] or Late(world, e, c, x)
		late[i][c] = max(0, owed - (to - from))
		return hurt * max(0, to - from - owed) * q / (q + field[i].Pull[c]) * alive[i][c]
	end
	spent, at = 0, man.At
	for _, cell in ipairs(act.Path) do
		local step = min(Range(world, at, cell) / man.Speed, horizon - spent)
		for i, e in ipairs(enemies) do
			for c, p in pairs(e.Belief.P) do taken[i] = taken[i] + p * Take(i, e, c, cell, spent, spent + step) end
		end
		spent, at = spent + step, cell
	end
	local gain, harm, theirs = 0, 0, {}
	for i, e in ipairs(enemies) do
		local f, dealt = field[i], 0
		for c, p in pairs(e.Belief.P) do
			-- where he ends up he goes on being shot at after the look-ahead: the same window as the rounds he fires
			local spoil = Spoil(i, c, arrive + window / 2)
			local mine, hurt = Draw(world, e, c, man, act.To, regard, horizon, spoil, shake)
			local drawNow = Draw(world, e, c, man, man.At, regard, horizon, spoil) -- his draw where he stands now
			taken[i] = taken[i] + p * Take(i, e, c, act.To, arrive, arrive + window, mine, hurt)
			dealt = dealt + p * exp(-f.Dealt[c]) * (1 - exp(-shot[i][c]))
			for k, each in ipairs(f.Each[c]) do
				if each.Q > 0 then -- a mate's share with him where he is now; what this act hands over (or takes back) lands
					-- only once the gun has turned to whoever the stream moves to
					local was, willBe = each.Q / (f.Pull[c] + drawNow), each.Q / (f.Pull[c] + mine)
					local turn = Late(world, e, c, willBe > was and mates[k].At or act.To)
					theirs[k] = (theirs[k] or 0) + p * each.Hurt * (2 * horizon * was + (willBe - was) * max(0, 2 * horizon - turn)) * alive[i][c]
				end
			end
		end
		gain, harm = gain + e.W * dealt, harm + taken[i]
	end
	local harmW = man.W * (1 - exp(-harm)) -- ours: a life ends once, however much is taken
	for k, m in ipairs(mates) do
		if m.Down then
			harmW = harmW + m.W * C.Lost(m, mates, act, arrive, harm)
		else
			harmW = harmW + m.W * (1 - exp(-(theirs[k] or 0)))
		end
	end
	local place = world.Place and world.Place[act.To] or 0
	return TW.Place.Sum(gain, harmW, regard, place * window / horizon + (act.Gain or 0), Knowing(world, man, act, harm)), harm, gain
end

--- The most valuable of `acts`, its value.
function C.Best(world, man, acts, enemies, horizon)
	local field, best, value = C.Field(world, man, enemies, horizon), nil, nil
	for i = 1, math.min(#acts, C.ACTS) do
		local act = acts[i]
		if C.Yield then C.Yield() end
		local v = C.Value(world, man, act, enemies, horizon, field)
		if not value or v > value then best, value = act, v end
	end
	return best, value
end

-- The man as the plan sees him: his mates at `spot`, each on the cell the plan puts him.
local function View(men, spot, i)
	local mates = {}
	for j, o in ipairs(men) do
		if j ~= i then mates[#mates + 1] = { At = spot[j], W = o.W, HP = o.HP, Size = o.Size, Item = o.Item, Down = o.Down } end
	end
	return setmetatable({ Mates = mates }, { __index = men[i] })
end

-- Best responses in turn from the cells in `spot` (the plan so far), passes repeated until no man changes his act. A man
-- who is down acts for nobody; he only stands where he lies.
local function Settle(world, men, actsOf, enemies, horizon, passes, spot)
	local plan = {}
	for _ = 1, passes do
		local moved = false
		for i, m in ipairs(men) do
			if not m.Down then
				local best = C.Best(world, View(men, spot, i), actsOf(i), enemies, horizon)
				if best and (not plan[i] or best.To ~= plan[i].To) then moved = true end
				plan[i] = best
				if best then spot[i] = best.To end
			end
		end
		if not moved then return plan, true end
	end
	return plan, false
end

-- What a plan is worth to the squad, each thing counted once: every man's own harm (a man's value counts his mates' harm
-- too, so summed it would count each seven times), place and knowing, a man down who dies for want of help, and the
-- enemy's worth from the rounds all of them put on each believed enemy place (a man's own value credits him only with
-- the kills his mates leave him).
local function Joint(world, men, plan, spot, enemies, horizon)
	local sum, window, arrive, shake, taken, regard, hurt = 0, {}, {}, {}, {}, 0, 0
	for i, m in ipairs(men) do
		local act = plan[i]
		if act then
			local _, harm = C.Value(world, View(men, spot, i), act, enemies, horizon)
			taken[i], hurt = harm, hurt + harm
			local left
			arrive[i], left = C.Window(world, m, act, horizon)
			window[i], shake[i], regard = left, Shake(world, enemies, spot[i], arrive[i] + left / 2), m.SelfRegard
			sum = sum - regard * m.W * (1 - exp(-harm)) + (world.Place and world.Place[act.To] or 0) * left / horizon + (act.Gain or 0) + Knowing(world, View(men, spot, i), act, harm)
		end
	end
	for _, d in ipairs(men) do
		if d.Down then
			local lost = 1
			for j in pairs(plan) do
				if spot[j] == d.At and arrive[j] + d.Down.Kneel <= d.Down.Left then lost = min(lost, 1 - exp(-taken[j])) end
			end
			sum = sum - regard * d.W * lost
		end
	end
	for _, e in ipairs(enemies) do
		for c, p in pairs(e.Belief.P) do
			local dealt = 0
			for i, m in ipairs(men) do
				if plan[i] then dealt = dealt + Reach(world, m.Item, e.Size, e.HP, spot[i], c, shake[i]) * window[i] end
			end
			sum = sum + e.W * p * (1 - exp(-dealt))
		end
	end
	return sum, hurt
end
--- What a plan (acts by man) is worth to the whole squad, in requisition points, each thing counted once.
function C.Worth(world, men, plan, enemies, horizon)
	local spot = {}
	for i, m in ipairs(men) do spot[i] = plan[i] and plan[i].To or m.At end
	return Joint(world, men, plan, spot, enemies, horizon)
end

--- A squad's plan: each man's best act while his mates stand where the plan puts them. Joint plans of mutual best answers
--- are many (all in the open, all behind the wall). The plan settled from where the men stand is taken when nobody is hurt
--- in it (C.CALM); otherwise the plan in which each man takes his best act on his own is weighed against it and the squad takes the
--- one worth more (C.Worth). men[i] = { At, Speed, HP, W, SelfRegard, Size, Item }, or { At, W, HP, Size, Item, Down = { Left, Kneel } }
--- for a man who is down (he acts for nobody, and a mate who reaches him in time and lives saves him: C.Lost); actsOf(i)
--- lists man i's acts. Returns the acts by man (none for a man down), and whether that plan settled.
local function Choose(world, men, actsOf, enemies, horizon, passes)
	passes = math.min(passes or 3, C.PASSES)
	if #men > C.MEN then men = { unpack(men, 1, C.MEN) } end
	local here, spotA = {}, {}
	for i, m in ipairs(men) do here[i] = m.At end
	local planA, settledA = Settle(world, men, actsOf, enemies, horizon, passes, here)
	for i, m in ipairs(men) do spotA[i] = planA[i] and planA[i].To or m.At end
	local worthA, hurtA = Joint(world, men, planA, spotA, enemies, horizon)
	C.Seeds.Asked = C.Seeds.Asked + 1
	if hurtA < C.CALM then return planA, settledA, spotA end -- nobody is hurt in it: no other plan can be worth more
	local planB, spotB = {}, {}
	for i, m in ipairs(men) do
		planB[i] = not m.Down and C.Best(world, m, actsOf(i), enemies, horizon) or nil
		spotB[i] = planB[i] and planB[i].To or m.At
	end
	C.Seeds.Second = C.Seeds.Second + 1
	if Joint(world, men, planB, spotB, enemies, horizon) > worthA then
		C.Seeds.Won = C.Seeds.Won + 1
		return planB, true, spotB
	end
	return planA, settledA, spotA
end

--- The plan (see Choose above). With C.Prices on, each chosen act also carries the value it was chosen at (act.Price), for
--- the trace that shows why a man was sent.
function C.Plan(world, men, actsOf, enemies, horizon, passes)
	local plan, settled, spot = Choose(world, men, actsOf, enemies, horizon, passes)
	if C.Prices then
		for i, act in pairs(plan) do act.Price = C.Value(world, View(men, spot, i), act, enemies, horizon) end
	end
	return plan, settled
end
