-- One squad on the algorithm (BUILD_PLAN.md section 4): what its men sense becomes a belief per enemy (sv_belief.lua), the
-- squad's men are planned together by value (sv_choose.lua: harm done, harm taken weighted by self-regard, what the place
-- is worth, what going there would find out, what the way it makes toward his squad's order is worth), and each man walks
-- his act. Heaven's wish reaches him only as place value (TW.Place) and as that order. tw_mind (default 64) says how many squads run it; their men take no other movement order (tw_soldier.lua
-- ENT:SetSchedule leaves a TW_Mind man alone).
if not SERVER then return end

TW = TW or {}
TW.Mind = TW.Mind or {}
local M, C, B, S = TW.Mind, TW.Choose, TW.Belief, TW.Signal
local CV = TW.CV.Mind

-- Chosen numbers (the menu's, when it grows one): how far a man looks ahead, how often the squad senses, what a man is
-- worth and how much more his life is to him than a kill, what an enemy is assumed to be, and the budgets.
local SENSE, HORIZON = 0.25, 8 -- s between looks at what the men see; s a man looks ahead
local BUDGET = 0.0005 -- s of each tick all looking and deciding may spend, by turns; each goes on over as many ticks as it needs
local ACT = 2 -- s a squad acts on a plan before it makes the next: in a fight something is always new, and it planned without end
local WORTH, REGARD, KNEEL = 50, 1.5, 5 -- requisition points one man is worth; self-regard; s a helper kneels by a man down
local SPEED, ENEMY_SPEED, SIGHT = 200, 200, 3000 -- u/s a man walks; an enemy is assumed to; u a man sees when his body says no
local SIZE, RIFLE = { W = 26, H = 72 }, { Rate = 4, Spread = 0.03, Damage = 12 } -- an enemy nobody has heard fire
local CELL, PLACES, ENEMIES = 192, 4, 3 -- u a belief cell spans; likeliest cells weighed; enemies weighed (the likeliest)
local RINGS, DIRS, AWAY, TURNS = { 160, 400 }, 6, { 400, 900 }, { -90, 90 } -- where else a man could be; u from an enemy, degrees off our line
local MARCH, STRIDE, NEARBY = 4000, 1200, 300 -- u of way toward the squad's order worth as much as a man (at 2000 men left good cover for it, mind_test 2); u of it one act covers; u from the order that count as there
local CLOSE, MOVED, EAR, WINDOW = 96, 128, 3000, 3 -- u a round passes and counts as fire on a man; u an enemy must move to be news; u a shot is heard; s of shots that make a rate
local GIVE, LEG, ROUTES, FLOORS = 2, 192, 2000, 20000 -- s without 32 u of headway before a spot is given up; u between route points; routes and ground cells kept
local HEIGHTS, EYE = { 30, 64 }, Vector(0, 0, 64)
-- Bounds on every loop and every tick: hops a belief spreads in one look (a stalled server catches up in a few), traces a
-- look may spend, ticks and seconds a decision may take before it is dropped, steps of a straight-walk check, rounds kept
-- of a shooter's rate, and members of a squad weighed.
local HOPS, LOOKS, TICKS, TIME, STRIDES, SHOTS, MEMBERS = 4, 300, 600, 3, 64, 64, 32

M.Squads = M.Squads or {} -- [squad] = { Known = { [enemy] = { Bel, Pos, At, Last, Gone } }, ... }
M.Stats = M.Stats or { Turns = 0, Cost = 0, Worst = 0 }

local Out = {}
local Tr = { mask = MASK_SHOT, output = Out, filter = function(e) return not (e:IsNPC() or e:IsNextBot() or e:IsPlayer()) end }
local function Clear(a, b) Tr.start, Tr.endpos = a, b util.TraceLine(Tr) return not Out.Hit end
local function Living(e) return IsValid(e) and e:Health() > 0 and not e.TW_Down end
local function NewState() return { Known = {}, Landed = setmetatable({}, { __mode = "k" }) } end
local function Count() local n = 0 for _ in pairs(M.Squads) do n = n + 1 end return n end

-- Movement orders, for finding who moves a man (tw_mind_trace): tw_soldier.lua reports each order it is given or refuses,
-- with the file and line that gave it. A man's last LOG_MAX orders are kept on him (TW_MindLog) and in M.Log.
local LOG_MAX = 100
M.Log = M.Log or {}
function M.Trace(man, kind, pos, refused, depth, act, price)
	local cv = TW.CV.MindTrace
	local level = cv and cv:GetInt() or 0
	if level == 0 or not IsValid(man) then return end
	local at = debug.getinfo(depth or 3, "Sl")
	local entry = { T = CurTime(), Kind = kind, To = pos and Vector(pos) or nil, From = man:GetPos(), Refused = refused or nil,
		Mind = man.TW_Mind and true or false, By = at and (at.short_src .. ":" .. at.currentline) or "?", Man = man, Act = act, Price = price }
	man.TW_MindLog = man.TW_MindLog or {}
	for _, list in ipairs({ man.TW_MindLog, M.Log }) do
		local last = list[#list]
		if last and last.Man == man and last.Kind == kind and last.By == entry.By and last.Refused == entry.Refused and last.Act == act then
			last.Count, last.Until, last.To, last.Price = (last.Count or 1) + 1, entry.T, entry.To, price -- the same order again: one entry that counts them
		else
			local own = {}
			for k, v in pairs(entry) do own[k] = v end -- each list keeps its own entry, so a count on one is not a count on both
			list[#list + 1] = own
			if #list > LOG_MAX then table.remove(list, 1) end
		end
	end
end
local function Men(squad)
	local out = {}
	for i = 1, math.min(#squad.Members, MEMBERS) do
		local m = squad.Members[i]
		if Living(m) and not m.TW_Seat then out[#out + 1] = m end -- a gunner stays on his gun
	end
	return out
end

local Deadline = math.huge
local function Pause() if SysTime() > Deadline and coroutine.running() then coroutine.yield() end end
C.Yield = Pause

-- Ground: a straight way is walkable with no wall across it and floor all along it (a mover sent over a drop walks on air).
local HullOut = {}
local Hull = { mins = Vector(-16, -16, 18), maxs = Vector(16, 16, 70), mask = MASK_NPCSOLID, output = HullOut, filter = Tr.filter }
local Ways, WaysUntil = {}, 0
local function Walk(a, b)
	if CurTime() >= WaysUntil then Ways, WaysUntil = {}, CurTime() + 30 end
	local key = string.format("%d,%d,%d>%d,%d,%d", a.x / 16, a.y / 16, a.z / 16, b.x / 16, b.y / 16, b.z / 16)
	local ok = Ways[key]
	if ok == nil then
		Hull.start, Hull.endpos = a, b
		util.TraceHull(Hull)
		ok = not HullOut.Hit
		local n = math.min(math.floor(a:Distance(b) / 32), STRIDES) -- a very long way is checked at wider steps
		for k = 1, ok and n - 1 or 0 do
			local at = a + (b - a) * (k / n)
			Tr.start, Tr.endpos = at + Vector(0, 0, 32), at - Vector(0, 0, 32)
			util.TraceLine(Tr)
			if not Out.Hit then ok = false break end
		end
		Ways[key] = ok
	end
	return ok
end
local function Ground(p)
	Tr.start, Tr.endpos = p + Vector(0, 0, 48), p - Vector(0, 0, 160)
	util.TraceLine(Tr)
	if Out.Hit and not Out.StartSolid and Walk(Out.HitPos, Out.HitPos + Vector(0, 0, 1)) then return Out.HitPos end
end

-- Belief cells: ground squares CELL wide, one for each level of 128 u, each with its walkable ground point and the
-- squares that touch it. Kept while they stay under FLOORS.
-- A cell's ground point is read again when the world changed (a solid prop or wall came or went: Epoch) and, whatever
-- happened, when it is REGROUND s old: what a trace found there is a fact about the world as it was.
local Epoch, Dirty, REGROUND = 0, false, 60
local Recs, RecCount = {}, 0
local function Live(key)
	local rec = Recs[key]
	if not rec then return nil end
	local now = CurTime()
	if rec.E ~= Epoch or now - rec.T > REGROUND then
		rec.At, rec.Near, rec.E, rec.T = Ground(Vector((rec.GX + 0.5) * CELL, (rec.GY + 0.5) * CELL, rec.Z)), nil, Epoch, now
	end
	return rec.At and rec or nil
end
local function Rec(gx, gy, z)
	local key = ((gx + 4096) * 8192 + gy + 4096) * 128 + math.floor(z / 128) % 128
	local rec = Recs[key]
	if rec == nil then
		local at = Ground(Vector((gx + 0.5) * CELL, (gy + 0.5) * CELL, z))
		rec = at and { Key = key, GX = gx, GY = gy, Z = z, At = at, E = Epoch, T = CurTime() } or false
		Recs[key], RecCount = rec, RecCount + 1
		return rec or nil
	end
	return Live(key)
end
local STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local function Near(key)
	local rec = Live(key)
	if not rec then return {} end
	if not rec.Near then
		rec.Near = {}
		for _, d in ipairs(STEPS) do
			Pause()
			local n = Rec(rec.GX + d[1], rec.GY + d[2], rec.At.z)
			if n and Walk(rec.At, n.At) then rec.Near[#rec.Near + 1] = n.Key end
		end
	end
	return rec.Near
end
local function CellAt(p) return Rec(math.floor(p.x / CELL), math.floor(p.y / CELL), p.z) end
M.CellAt = CellAt
function M.Epoch() return Epoch end -- how often the world has been read again (tests)

-- What each shooter has been seen to fire: a gun is priced by its rounds, not by a guess at its kind.
local Heard = setmetatable({}, { __mode = "k" })
local function Shooter(who)
	local h = Heard[who]
	if not h then h = { At = {}, Item = { Rate = RIFLE.Rate, Spread = RIFLE.Spread, Damage = RIFLE.Damage } } Heard[who] = h end
	return h
end
local function Hear(who, data)
	local h = Shooter(who)
	local now, at, item, dir = CurTime(), h.At, h.Item, data.Dir
	local flat = dir and math.sqrt(dir.x * dir.x + dir.y * dir.y) or 0
	if flat > 0 then h.Facing = { x = dir.x / flat, y = dir.y / flat } end -- where his rounds go is where he is turned
	h.Last = now
	at[#at + 1] = now
	for _ = 1, #at do
		if at[1] >= now - WINDOW then break end
		table.remove(at, 1)
	end
	while #at > SHOTS do table.remove(at, 1) end
	item.Rate = math.max(item.Rate, #at / math.max(now - at[1], 1))
	item.Spread = who.TW_AimSpread or data.Spread and data.Spread.x or RIFLE.Spread
	local round = math.max(data.Damage or 0, 1) * (data.Num or 1)
	item.Damage = h.Told and math.max(item.Damage, round) or round -- the most a round of his has been seen to do, not the latest
	h.Told = true
end
local function Item(who) local h = Heard[who] return h and h.Item or RIFLE end
local function Facing(who) local h = Heard[who] return h and h.Last and CurTime() - h.Last < WINDOW and h.Facing or nil end

-- Sensed: an enemy in a man's sights, or a shot heard. All the mass goes to the cell he was sensed on.
local function Note(state, enemy, pos)
	local rec = CellAt(pos)
	if not rec then return end
	local k = state.Known[enemy]
	if not k or k.Pos:DistToSqr(pos) > MOVED * MOVED then state.Changed = true end
	state.Known[enemy] = { Bel = B.New(rec.Key), Pos = Vector(pos), At = CurTime(), Last = CurTime(), Gone = 0 }
end

hook.Add("EntityFireBullets", "TW_Mind", function(ent, data)
	if next(M.Squads) == nil or not data.Src or not IsValid(ent) then return end
	local who = IsValid(data.Attacker) and data.Attacker or ent
	if not (who:IsNPC() or who:IsNextBot() or who:IsPlayer()) then who = who:GetOwner() end
	if not IsValid(who) then return end
	Hear(who, data)
	local dir, now = data.Dir and data.Dir:GetNormalized(), CurTime()
	for squad, state in pairs(M.Squads) do
		local men = Men(squad)
		if men[1] and men[1]:Disposition(who) == D_HT then
			if dir and now >= (state.ShotAt or 0) then -- a round passing close is a new question, asked at most once a second
				for _, near in ipairs(men) do
					local rel = near:GetPos() + EYE - data.Src
					local ahead = rel:Dot(dir)
					if ahead > 0 and (rel - dir * ahead):LengthSqr() < CLOSE * CLOSE then state.ShotAt, state.Changed = now + 1, true break end
				end
			end
			if men[1]:GetPos():DistToSqr(data.Src) < EAR * EAR then Note(state, who, data.Src - EYE) end
		end
	end
end)

-- A man of the squad went down (sv_wounded.lua): the squad saw and heard the shot that did it. It is placed as the squad
-- places any fire it did not see come from (sv_infantry_hear.lua: exactly where one of them sees the spot, else near it),
-- and the gun is priced by what one round of it did to a man.
hook.Add("TW_ManDown", "TW_Mind", function(man, by, damage)
	local squad = IsValid(man) and man.TW_Squad
	local state = squad and M.Squads[squad]
	if squad and not state and not squad.Swarm and Count() < CV:GetInt() and #Men(squad) > 0 then
		state = NewState() -- the squad is taken on at the shot: the next look is up to a quarter second away
		M.Squads[squad] = state
	end
	if not (state and IsValid(by) and (by:IsNPC() or by:IsNextBot() or by:IsPlayer())) or TW.Friendly(by, squad.Base) then return end
	local heat = TW.Infantry and TW.Infantry.Heat
	local from = heat and heat.Believe and squad.Pos and heat.Believe(squad, by, by:GetPos()) or by:GetPos()
	local shooter = Shooter(by)
	local item = shooter.Item
	item.Damage = shooter.Told and math.max(item.Damage, tonumber(damage) or 0) or math.max(tonumber(damage) or 0, 1)
	shooter.Told = true
	Note(state, by, from)
	state.Changed = true
end)

-- Damage our rounds are seen to land on a known enemy who stays up: he has at least that much more life than he seemed to.
hook.Add("EntityTakeDamage", "TW_Mind", function(victim, dmg)
	if next(M.Squads) == nil or not IsValid(victim) then return end
	local by = dmg:GetAttacker()
	local state = IsValid(by) and by.TW_Mind and by.TW_Squad and M.Squads[by.TW_Squad]
	if state and state.Known[victim] then state.Landed[victim] = (state.Landed[victim] or 0) + math.max(dmg:GetDamage(), 0) end
end)

-- The chance one look from `man` finds an enemy on the ground of `key`: in front of him, in his sight, a line to a
-- crouching man's height, and nearer the better (B.Detect).
local Looks = 0 -- traces spent on looking this sense; past LOOKS the rest of the looking waits for the next
local function Detect(man, key)
	Pause() -- reading the cell again (Live) traces too
	local rec = IsValid(man) and Live(key)
	if not rec then return 0 end
	local sight, eye = man.LookDist or SIGHT, man:GetPos() + EYE
	local to = rec.At + Vector(0, 0, HEIGHTS[1])
	local range2 = eye:DistToSqr(to)
	if range2 >= sight * sight then return 0 end
	local ahead = man.GetForward and man:GetForward()
	if ahead and (to - eye):Dot(ahead) <= 0 then return 0 end
	if Looks >= LOOKS then return 0 end
	Looks = Looks + 1
	return Clear(eye, to) and B.Detect(math.sqrt(range2), sight) or 0
end

-- Time passes and eyes look: the doubt spreads at an enemy's walking pace, and what the squad sees empty is cleared.
-- A look pauses between ticks (Pause): it walks the enemies known when it began, and a record a new sighting replaced
-- meanwhile is left to that sighting.
local function Believe(state, men)
	local now, list = CurTime(), {}
	for enemy in pairs(state.Known) do list[#list + 1] = enemy end
	for _, enemy in ipairs(list) do
		local k = state.Known[enemy]
		if not k then -- dropped since the look began
		elseif not Living(enemy) then
			state.Known[enemy], state.Changed = nil, true
		elseif now - k.At > 0.3 then
			k.Gone, k.Last = k.Gone + ENEMY_SPEED * (now - k.Last), now
			for _ = 1, HOPS do
				if k.Gone < CELL then break end
				k.Gone = k.Gone - CELL
				B.Spread(k.Bel, Near)
				state.Changed = true
			end
			k.Gone = math.min(k.Gone, CELL) -- a stalled server does not owe the doubt the hops it missed
			local before = B.Mass(k.Bel)
			B.Look(k.Bel, men, Detect)
			local mass = B.Mass(k.Bel)
			if state.Known[enemy] ~= k then -- sensed again while this look paused: the new sighting stands
			elseif mass <= 0 then state.Known[enemy], state.Changed = nil, true elseif mass < before * 0.9 then state.Changed = true end
		end
	end
end

local function Sense(state, men)
	for _, man in ipairs(men) do
		local e = man.Enemy
		if Living(e) and Clear(man:GetPos() + EYE, e:WorldSpaceCenter()) then Note(state, e, e:GetPos()) end
	end
	for e in pairs(state.Known) do
		for _, man in ipairs(men) do -- a known enemy in any man's plain view is where he is seen to be, locked on to or not
			if Living(e) and man:GetPos():DistToSqr(e:GetPos()) < EAR * EAR and Clear(man:GetPos() + EYE, e:WorldSpaceCenter()) then Note(state, e, e:GetPos()) break end
		end
	end
end

-- The world one decision reads: points (a body could stand there), what of a body at one a line from another reaches, and
-- the place value heaven wrote for each (TW.Place, by time). Heaven writes for a whole side what it wants of the group it
-- sends: a squad with an order (Goal, its place) is paid only on that place's cell, not for standing where others wait.
local Seen = {}
local function Spot(p) return math.floor(p.x / 32) .. "," .. math.floor(p.y / 32) .. "," .. math.floor(p.z / 32) end
local function World(points, side, goal)
	local w = { X = {}, Y = {}, Z = {}, Place = {} }
	local names, memo = {}, {}
	local sent = goal and TW.Know and TW.Know.CellAt and TW.Know.CellAt(goal.x, goal.y, goal.z + 8)
	local function Name(i) local n = names[i] if not n then n = Spot(points[i]) names[i] = n end return n end
	w.Exposed = function(from, to)
		local key = from * 65536 + to
		local known = memo[key]
		if known then return known end
		local pair = Name(from) .. ">" .. Name(to)
		local v = Seen[pair]
		if not v then
			v = 0
			for _, h in ipairs(HEIGHTS) do
				Pause()
				if Clear(points[from] + EYE, points[to] + Vector(0, 0, h)) then v = v + 1 / #HEIGHTS end
			end
			Seen[pair] = v
		end
		memo[key] = v
		return v
	end
	w.Add = function(p)
		local n = #points + 1
		points[n], w.X[n], w.Y[n], w.Z[n] = p, p.x, p.y, p.z
		local know = TW.Know
		local cell = know and know.CellAt and know.CellAt(p.x, p.y, p.z + 8)
		local v = cell and side and (not goal or cell == sent) and TW.Place.Value(side, cell, CurTime()) or 0
		if v ~= 0 then w.Place[n] = v end
		return n
	end
	return w
end

-- Rounds from one spot at another are held when a mate stands where they can land (tw_soldier.lua's friendly cone).
local function Cone(points, mates, spread)
	local half = TW.ConeHalf
	if not half or #mates == 0 then return nil end
	local seen = {}
	return function(from, to)
		local key = from * 65536 + to
		if seen[key] ~= nil then return seen[key] end
		local held, a, b = false, points[from], points[to]
		local lx, ly, lz = b.x - a.x, b.y - a.y, b.z - a.z
		local len = math.sqrt(lx * lx + ly * ly + lz * lz)
		if len >= 1 then
			lx, ly, lz = lx / len, ly / len, lz / len
			for _, p in ipairs(mates) do
				local rx, ry, rz = p.x - a.x, p.y - a.y, p.z - a.z
				local along = rx * lx + ry * ly + rz * lz
				if along > 0 and along <= len and rx * rx + ry * ry >= 1 then
					local ox, oy, oz = rx - lx * along, ry - ly * along, rz - lz * along
					local room = half(spread, along) + SIZE.W * 0.5
					if ox * ox + oy * oy + oz * oz < room * room then held = true break end
				end
			end
		end
		seen[key] = held
		return held
	end
end

-- The believed enemies as the value core takes them: their likeliest places (as point numbers), what they fire, what
-- they weigh, how soon a gun comes round to a body that steps into his sight.
local function Enemies(state, men, world, points)
	local list = {}
	for enemy, k in pairs(state.Known) do list[#list + 1] = { Who = enemy, K = k } end
	table.sort(list, function(a, b) return a.K.At > b.K.At end)
	local out = {}
	for i = 1, math.min(#list, ENEMIES) do
		local enemy, pValue = list[i].Who, {}
		for key, p in pairs(B.Top(list[i].K.Bel, PLACES)) do local rec = Live(key) if rec then pValue[world.Add(rec.At)] = p end end
		local turn = enemy.loco and enemy.loco.GetMaxYawRate and enemy.loco:GetMaxYawRate() or nil
		out[#out + 1] = { Belief = { P = pValue }, Who = enemy, Item = Item(enemy), Size = SIZE, W = WORTH, Facing = Facing(enemy),
			HP = (men[1] and men[1]:GetMaxHealth() or 100) + (state.Landed[enemy] or 0), Look = enemy.LookEvery, Arc = enemy.AimYawMax, Turn = turn }
	end
	return out
end

-- The soldiers' own route to a place no straight walk reaches, as legs short enough to judge what each is seen from.
-- Asked through the router's queue (never TW.Ways.Find with a pause: its search shares tables); until the answer is in,
-- there is no route, and a later decision finds it here.
local Routed, RoutedN = {}, 0
local function Route(from, to)
	local wValue = TW.Ways
	if not (wValue and wValue.Ready and wValue.Request) then return end
	local key = string.format("%d,%d,%d>%d,%d,%d", from.x / 64, from.y / 64, from.z / 64, to.x / 64, to.y / 64, to.z / 64)
	if Routed.Gen ~= wValue.Gen or RoutedN > ROUTES then Routed, RoutedN = { Gen = wValue.Gen }, 0 end
	local store = Routed
	if store[key] == nil then
		store[key], RoutedN = false, RoutedN + 1
		local start = Vector(from)
		wValue.Request(start, to, function(steps)
			if not steps or #steps < 2 then return end
			local legs, last = {}, start
			for i, step in ipairs(steps) do
				local v = Vector(step.x, step.y, step.z)
				if i == #steps or last:DistToSqr(v) >= LEG * LEG then legs[#legs + 1], last = v, v end
			end
			store[key] = legs
		end)
	end
	return store[key] or nil
end

-- A walk from `from` to `p` as the cells it passes through: straight, or round one corner of an open spot, or the router's.
local function Way(world, points, from, p, open)
	if Walk(from, p) then return { world.Add(p) } end
	for _, via in ipairs(open) do
		Pause()
		if Walk(points[via], p) then return { via, world.Add(p) } end
	end
	local legs = Route(from, p)
	if legs then
		local path = {}
		for k, v in ipairs(legs) do path[k] = world.Add(v) end
		return path
	end
end

-- Where the squad's order wants it, a player who leads it being an order that moves (sv_escort.lua); nil with none, or
-- with a vehicle to stay with.
local function Goal(squad) return not squad.Escort and squad.Order and squad.Order.Pos or nil end

-- The way left to the squad's order: Left(p) is u from p to it along the squad's route (straight when there is none), and
-- Legs(i) the route's points. The route is asked for once and kept until the order moves or ROUTE_S pass. nil: nowhere
-- to go, or the squad is there.
local ROUTE_S = 30
local function March(state, squad)
	local goal = Goal(squad)
	if not (goal and squad.Pos) or squad.Pos:DistToSqr(goal) < NEARBY * NEARBY then state.March = nil return nil end
	local now, kept = CurTime(), state.March
	if not kept or now >= kept.Till or kept.Goal:DistToSqr(goal) > NEARBY * NEARBY then
		kept = { Goal = Vector(goal), From = Vector(squad.Pos), Till = now + ROUTE_S }
		state.March = kept
	end
	if not kept.Legs then
		local legs = Route(kept.From, kept.Goal)
		if legs then
			local rest = { [#legs] = legs[#legs]:Distance(kept.Goal) }
			for i = #legs - 1, 1, -1 do rest[i] = rest[i + 1] + legs[i]:Distance(legs[i + 1]) end
			kept.Legs, kept.Rest = legs, rest
		end
	end
	local legs, rest = kept.Legs, kept.Rest
	local function Left(p)
		local best, at = nil, nil
		for i = 1, legs and #legs or 0 do
			local d = legs[i]:Distance(p)
			if not best or d < best then best, at = d, i end
		end
		-- the leg after the nearest: a man between two of them is not sent back to the first
		return math.max(at and (at < #legs and math.min(rest[at] + best, rest[at + 1] + legs[at + 1]:Distance(p)) or rest[at] + best) or kept.Goal:Distance(p), NEARBY), at
	end
	return { Left = Left, Legs = legs, Goal = kept.Goal }
end

-- The points of the next STRIDE u toward the order from `from`, each walked to straight from the one before.
local function Ahead(march, from)
	local out, last, gone = {}, from, 0
	local _, at = march.Left(from)
	if at then
		for i = at, #march.Legs do
			local leg = march.Legs[i]
			local step = last:Distance(leg)
			if gone + step > STRIDE then break end
			if step >= LEG * 0.5 and (i > at or march.Left(leg) < march.Left(from)) then
				-- the first leg is taken as the route gives it: his body finds its own way there (a climb, a drop, a gap)
				if out[1] and not Walk(last, leg) then break end
				out[#out + 1], last, gone = leg, leg, gone + step
			end
		end
	else
		local dir = march.Goal - from
		dir.z = 0
		dir = dir:GetNormalized()
		for _ = 1, 3 do
			local p = Ground(last + dir * (STRIDE / 3))
			if not (p and Walk(last, p)) then break end
			out[#out + 1], last = p, p
		end
	end
	return out
end

-- What one man could do: stay, walk to a spot on a ring round him or round where an enemy likely is, or go to a mate
-- who is down, to something he wants, or on toward his squad's order. What the ground there makes him feel is in each.
local function Acts(world, points, man, at, enemies, downs, march, base)
	local from, acts, open = man:GetPos(), { { To = at, Path = { at }, Name = "stay" } }, {}
	local spots = {}
	for _, r in ipairs(RINGS) do
		for i = 0, DIRS - 1 do
			local a = (i + (r == RINGS[1] and 0 or 0.5)) / DIRS * math.pi * 2
			local p = Ground(from + Vector(math.cos(a), math.sin(a), 0) * r)
			if p then spots[#spots + 1] = p end
		end
	end
	for _, e in ipairs(enemies) do
		local at, most
		for c, p in pairs(e.Belief.P) do if not most or p > most then at, most = c, p end end
		local base = at and points[at] and math.atan2(from.y - points[at].y, from.x - points[at].x) -- nil: no believed cell to ring
		for _, r in ipairs(base and AWAY or {}) do
			for _, turn in ipairs(TURNS) do
				local a = base + math.rad(turn)
				local p = Ground(points[at] + Vector(math.cos(a), math.sin(a), 0) * r)
				if p then spots[#spots + 1] = p end
			end
		end
	end
	for _, p in ipairs(spots) do
		if Walk(from, p) then
			local n = world.Add(p)
			open[#open + 1] = n
			acts[#acts + 1] = { To = n, Path = { n }, Name = "spot" }
		end
	end
	for _, p in ipairs(spots) do
		if not Walk(from, p) then
			local path = Way(world, points, from, p, open)
			if path then acts[#acts + 1] = { To = path[#path], Path = path, Name = "route" } end
		end
	end
	for _, d in ipairs(downs) do
		local path = Way(world, points, from, d.Pos, open)
		if path then acts[#acts + 1] = { To = d.At, Path = path, Stay = KNEEL, Mate = d.Ent, Name = "rescue" } end
	end
	if march then
		local path = {}
		for k, p in ipairs(Ahead(march, from)) do path[k] = world.Add(p) end
		if path[1] then acts[#acts + 1] = { To = path[#path], Path = path, Name = "march" } end
		local left = march.Left(from)
		for i = 2, #acts do acts[i].Gain = WORTH * (left - march.Left(points[acts[i].To])) / MARCH end
	end
	for _, pull in ipairs(S.Pulls(man, from)) do
		local path = Walk(from, pull.Pos) and { world.Add(pull.Pos) } or Way(world, points, from, pull.Pos, open)
		if path then acts[#acts + 1] = { To = path[#path], Path = path, Gain = pull.Gain, Name = "fetch" } end
	end
	for _, act in ipairs(acts) do
		local felt = S.Value("Worth", points[act.To], base, CurTime(), man)
		if felt ~= 0 then act.Gain = (act.Gain or 0) + felt end
	end
	return acts
end

local function Go(man, pos, act)
	M.Trace(man, "MindGo", pos, nil, 3, act and act.Name or "leg", act and act.Price)
	man.Goal, man.GoalRun, man.GoalChanged, man.TWGoalPos = pos, true, true, pos
	man:NextThink(CurTime())
end

-- One decision for the squad: sense -> believe -> plan every man together -> start each man on his act.
local function Decide(state, squad, men)
	local base = squad.Base
	local side = IsValid(base) and base:GetFactionName() or nil -- place rows are written under the faction name (TW.General.Wish)
	local points = {}
	local world = World(points, side, Goal(squad))
	local enemies = Enemies(state, men, world, points)
	local now = CurTime()
	local pm, actors, downs = {}, {}, {}
	for _, mate in ipairs(squad.Members) do
		local down = IsValid(mate) and mate.TW_Down
		if down and down.Wounded and not down.Kneel then
			local pos = mate:GetPos()
			local d = { Ent = mate, Pos = pos, At = world.Add(pos) }
			downs[#downs + 1] = d
			pm[#pm + 1] = { At = d.At, W = WORTH, HP = mate:GetMaxHealth(), Size = SIZE, Item = Item(mate), Down = { Left = down.Until - now, Kneel = KNEEL } }
		end
	end
	local near = downs[1] and downs[1].Pos
	table.sort(men, function(a, b) -- the man nearest a mate down decides first
		if near then return a:GetPos():DistToSqr(near) < b:GetPos():DistToSqr(near) end
		return a:EntIndex() < b:EntIndex()
	end)
	local spots = {}
	for _, man in ipairs(men) do
		man.TW_Mind = true
		local at = world.Add(man:GetPos())
		spots[#spots + 1] = man:GetPos()
		actors[#pm + 1] = man
		pm[#pm + 1] = { At = at, Speed = SPEED, HP = man:GetMaxHealth(), W = WORTH, SelfRegard = man.SelfRegard or REGARD, Size = SIZE, Item = Item(man), Ent = man }
	end
	local acts, march = {}, March(state, squad)
	for i, man in pairs(actors) do
		local kneeling = false
		for _, d in ipairs(downs) do
			local down = IsValid(d.Ent) and d.Ent.TW_Down
			kneeling = kneeling or (down and down.Helper == man and down.Kneel)
		end
		-- planning takes several ticks, and he can die in any of them
		acts[i] = IsValid(man) and Acts(world, points, man, pm[i].At, enemies, kneeling and {} or downs, march, base)
			or { { To = pm[i].At, Path = { pm[i].At }, Name = "stay" } }
	end
	world.Blocked = Cone(points, spots, RIFLE.Spread)
	-- looking from a spot finds out what no mate's spot already shows: the chance of finding an enemy in a cell, times what
	-- finding him is worth (his worth, less what the belief already says)
	world.Knowing = function(to, mates, man)
		local sum, others = 0, {}
		for _, m in ipairs(mates) do if not m.Down then others[#others + 1] = m.At end end
		for _, e in ipairs(enemies) do
			local pValue = e.Belief.P
			sum = sum + B.Knowing(e.Belief, to, others, function(spot, cell)
				local see = world.Exposed(spot, cell)
				return see > 0 and see * B.Detect(math.sqrt((world.X[spot] - world.X[cell]) ^ 2 + (world.Y[spot] - world.Y[cell]) ^ 2 + (world.Z[spot] - world.Z[cell]) ^ 2), man.LookDist or SIGHT) or 0
			end, function(cell) return e.W * (1 - pValue[cell]) end)
		end
		return sum
	end
	C.Prices = (TW.CV.MindTrace and TW.CV.MindTrace:GetInt() or 0) > 0 -- the price each chosen act was chosen at is kept for the trace
	local plan = C.Plan(world, pm, function(i) return acts[i] end, enemies, HORIZON, 2)
	for _, d in ipairs(downs) do -- a mate down is the helper's who goes to him, and nobody's when nobody does
		local down = IsValid(d.Ent) and d.Ent.TW_Down
		if down and IsValid(down.Helper) and down.Helper.TW_Mind then down.Helper = nil end
	end
	for i, man in pairs(actors) do
		local act = plan[i]
		if IsValid(man) then
			man.TW_MindPath = {}
			if act and act.To ~= pm[i].At then
				for k, n in ipairs(act.Path) do man.TW_MindPath[k] = points[n] end
				local down = act.Mate and IsValid(act.Mate) and act.Mate.TW_Down
				if down then down.Helper = man end
				Go(man, man.TW_MindPath[1], act)
			else
				M.Trace(man, "MindStay", nil, nil, 3, "stay", act and act.Price)
				man.Goal = nil
			end
			-- rounds go to where he most likely is, when this spot can reach it and nobody is in the man's own sights
			local likely, most, mark
			for _, e in ipairs(enemies) do
				for c, p in pairs(e.Belief.P) do
					if not likely or p > most then likely, most = points[c], p end
					if act and world.Exposed(act.To, c) > 0 and (not mark or p > mark.P) then mark = { P = p, At = points[c] } end
				end
			end
			man.TW_IdleLook = likely
			if mark and not Living(man.Enemy) then man.TW_SupAt, man.TW_SupUntil = mark.At, now + 2 end
		end
	end
end

-- A walk's next leg when the last is reached; a spot he makes no ground toward is given up, and not chosen by him again.
local function Follow(man)
	local path = man.TW_MindPath
	if not (path and path[1]) then return end
	local now, left = CurTime(), man:GetPos():Distance(path[1])
	if left >= 40 then
		if man.TW_MindGoal ~= path[1] or left < man.TW_MindLeft - 32 then
			man.TW_MindGoal, man.TW_MindLeft, man.TW_MindBy = path[1], left, now + GIVE
		elseif now >= man.TW_MindBy then
			man.TW_MindPath, man.Goal, man.TW_MindAsk = nil, nil, true
		end
		return
	end
	table.remove(path, 1)
	if path[1] then Go(man, path[1]) else man.TW_MindAsk = true end -- arrived: his act ended, what is best for him is new
end

-- The mind takes a man: from here no other order moves him, and a walk some other order began stops where he is.
local function Take(man)
	if man.TW_Mind then return end
	man.TW_Mind = true
	if not (man.TW_MindPath and man.TW_MindPath[1]) and man.StopGoal then man:StopGoal() end
end

-- A solid that is not a body came or went (a prop, a door, a wall): what the caches read off the world is read again.
local function Solid(ent)
	if not IsValid(ent) then return end
	local class = ent:GetClass()
	if class ~= "prop_ragdoll" and (class:sub(1, 5) == "prop_" or class:sub(1, 5) == "func_") then Dirty = true end
end
hook.Add("OnEntityCreated", "TW_Mind", Solid)
hook.Add("EntityRemoved", "TW_Mind", Solid)

local function Release(men)
	for i = 1, math.min(#men, MEMBERS) do
		local man = men[i]
		if IsValid(man) then man.TW_Mind, man.TW_IdleLook, man.TW_MindPath = nil, nil, nil end
	end
end

-- A decision, and a look, runs as a coroutine a slice of each tick, so no tick pays for all of it: one BUDGET slice each.
local function Slice(co)
	local began = SysTime()
	Deadline = began + BUDGET
	local ok, err = coroutine.resume(co)
	Deadline = math.huge
	if not ok then ErrorNoHaltWithStack("TW mind: " .. tostring(err) .. "\n") end
	return ok and coroutine.status(co) ~= "dead", SysTime() - began
end
local Running
local function Alive(men)
	for i = 1, math.min(#men, MEMBERS) do if Living(men[i]) then return true end end
end
-- One squad is planned at a time: of those with an open question (AskAt), the one that has waited longest.
local function Start()
	local first, state, now = nil, nil, CurTime()
	for squad, st in pairs(M.Squads) do
		if st.AskAt and now >= (st.ActUntil or 0) and (not state or st.AskAt < state.AskAt) then first, state = squad, st end
	end
	if not first then return end
	state.AskAt, state.ActUntil = nil, now + ACT
	local men = Men(first)
	Running = { Co = coroutine.create(function() Decide(state, first, men) end), Spent = 0, Men = men, Squad = first }
end
local function Step()
	if not Running then Start() end
	if not Running then return end
	Running.Ticks = (Running.Ticks or 0) + 1
	-- a decision whose men are all gone or called away, or that has taken too many ticks or too long, is dropped
	if not Alive(Running.Men) or Running.Squad.Behind or Running.Ticks > TICKS or Running.Spent > TIME then Running = nil return end
	local going, took = Slice(Running.Co)
	local st = M.Stats
	Running.Spent, st.Worst = Running.Spent + took, math.max(st.Worst, took)
	if not going then
		st.Turns, st.Cost = st.Turns + #Running.Men, st.Cost + Running.Spent
		Running = nil
	end
end

-- A look: what each squad's men sense and believe, squad by squad. Its traces pause it (Pause), so a look that
-- costs more than a tick's BUDGET goes on over the next ticks, and the next look starts SENSE s after this one began
-- or when it ends, whichever is later.
local function Look(squads)
	for _, squad in ipairs(squads) do
		local state = M.Squads[squad]
		if state then
			local men = Men(squad)
			Sense(state, men)
			Believe(state, men)
			men = Men(squad) -- who still stands, after any pause
			if squad.Behind or next(state.Known) == nil and (state.Stirred or 0) < CurTime() then
				state.AskAt = nil
				Release(men) -- nothing believed, or its player is walking off (sv_escort.lua): the war's ordinary orders
				for _, mate in ipairs(squad.Members) do -- a helper the mind chose goes back to being anyone's to find
					local down = IsValid(mate) and mate.TW_Down
					if down and down.Helper and IsValid(down.Helper) and down.Helper.TW_Squad == squad then down.Helper = nil end
				end
			else
				local ask, goal = state.Changed, Goal(squad)
				if goal and not (state.Sent and state.Sent:DistToSqr(goal) < NEARBY * NEARBY) then state.Sent, ask = Vector(goal), true end -- sent somewhere else
				for _, man in ipairs(men) do
					Take(man) -- from the moment something is believed, no other order moves him (the decision takes ticks)
					ask = ask or man.TW_MindAsk
					man.TW_MindAsk = nil
				end
				for _, mate in ipairs(squad.Members) do -- a man down is the mind's to send help to, not sv_wounded.lua's
					if IsValid(mate) and mate.TW_Down and not mate.TW_Down.Helper then ask = ask or mate.TW_Down.Wounded end
				end
				state.Changed = false
				if ask then state.AskAt = state.AskAt or CurTime() end -- open until it is answered (Start)
			end
		end
	end
end

-- Something landed on a squad's ground that a man of it cares about: the question is open again, and with a kind that
-- wakes, it is asked though no enemy is known.
local FEEL_S, STIR_S = 1, 3 -- s before a squad is asked again for what it feels; s a waking kind keeps it deciding
local WAKE_S, REST_S = 15, 45 -- s it may be kept at that; s from the first before it may be woken again (a kit out of reach)
TW.Cascade.On("signal", "mind", function(ev, now)
	local row, woke = S.Kinds[ev.Kind], false
	if not (row.Worth or row.Pull) then return end
	for squad, state in pairs(M.Squads) do
		local felt = squad.Pos and now >= (state.FeltAt or 0) and S.Covers(ev.Kind, ev.Pos, squad.Pos) and S.At(ev.Kind, squad.Pos, squad.Base, now) or 0
		if felt > 0 then
			for _, man in ipairs(Men(squad)) do
				if S.Of(row, "Worth", man, felt) ~= 0 or S.Of(row, "Pull", man, felt) ~= 0 then
					state.Changed, state.FeltAt, woke = true, now + FEEL_S, true
					if now - (state.WokenAt or -REST_S) >= REST_S and row.Wakes then state.WokenAt = now end
					if row.Wakes and now - state.WokenAt < WAKE_S then state.Stirred = now + STIR_S end
					break
				end
			end
		end
	end
	return woke
end)

local Next, Sensing = 0, nil
local function Think()
	local now = CurTime()
	if now < Next then return end
	Next = now + SENSE
	for squad in pairs(M.Squads) do for _, man in ipairs(Men(squad)) do Follow(man) end end
	if Sensing then return end
	Looks = 0
	local want, have = CV:GetInt(), 0
	for squad, state in pairs(M.Squads) do
		if want == 0 or #Men(squad) == 0 then
			M.Squads[squad] = nil -- dropped first: nothing after this can keep a dead squad registered and fail again on the next tick
			Release(squad.Members)
		else
			have = have + 1
		end
	end
	if RecCount > FLOORS then Recs, RecCount = {}, 0 for _, state in pairs(M.Squads) do state.Known = {} end end
	if Dirty or now >= (M.CacheUntil or 0) then
		if Dirty then Epoch, Ways, WaysUntil, Routed, RoutedN = Epoch + 1, {}, 0, {}, 0 end
		Dirty, Seen, M.CacheUntil = false, {}, now + 10 -- a prop or wall came or went, or ten seconds passed: what a line reached is asked again
	end
	local all = TW.Infantry and TW.Infantry.Squads or {}
	for i = 1, math.min(#all, 1024) do
		local squad = all[i]
		if have >= want then break end
		if not (M.Squads[squad] or squad.Swarm) and #Men(squad) > 0 then
			M.Squads[squad], have = NewState(), have + 1
		end
	end
	local squads = {}
	for squad in pairs(M.Squads) do squads[#squads + 1] = squad end
	Sensing = coroutine.create(function() Look(squads) end)
end

-- Looking and deciding take turns, a slice a tick; with nothing to do they cost the time check.
local Looked
hook.Add("Think", "TW_Mind", function()
	if CV:GetInt() == 0 and next(M.Squads) == nil then return end
	Think()
	Looked = Sensing ~= nil and not Looked
	if not Looked then Step() elseif not Slice(Sensing) then Sensing = nil end
end)
