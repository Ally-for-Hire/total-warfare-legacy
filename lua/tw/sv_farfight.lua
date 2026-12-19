-- Two levels of simulation for the legion (sv_legion.lua). Near a player a unit is a real entity fighting a real fight. Far
-- from every player it is a marker: its provider, entry, side, health and place, kept in a table at no entity cost. A marker
-- advances toward its side's target at the unit's real speed (never faster, never teleporting), and when markers of hostile
-- sides meet, the fight is resolved here from their measured strengths by a square law (the stronger side wins, losses fall
-- on both) over the time it would really take. Markers turn real again, at their place and health, when a player nears.
-- Rules that keep it honest (dev/docs/TOTAL_WARFARE.md section 4): travel times are real, anything a player can see is real,
-- only legion units are ever markers (our soldiers and vehicles stay entities), and a far fight cannot end in a way its real
-- version could not (strength decides; nobody is created or healed).
TW = TW or {}
TW.FarFight = TW.FarFight or { Markers = {} }
local FF = TW.FarFight
FF.FAR, FF.NEAR = 5200, 3600     -- u: beyond FAR from every player a unit may become a marker; within NEAR a marker is made real
FF.SEEN = 12000                  -- u: a unit in clear view this close stays real
FF.MEET = 700                    -- u: markers of hostile sides this close are fighting
FF.RATE = 0.06                   -- the square-law rate: a marker's damage per second per unit of enemy strength opposing it
FF.DETOUR = 1.35                 -- route length over straight line, for a marker with no route (pending, or the map has none)
FF.ROUTE_REQUESTS = 4            -- new route requests a step at most (hundreds of markers must not flood the solver)
FF.REROUTE = 500                 -- u: a goal that moved this far is a new goal (the old route is dropped)
FF.SPEED = 140                   -- u/s when a unit does not report its own

--- A marker's strength: health times how much each point of it is worth (the unit's weight; 1 until the ledger knows better).
function FF.Strength(marker) return math.max(marker.Hp, 0) * (marker.Weight or 1) end

--- Resolves a fight of two lists of markers for `seconds` of game time, one second at a time. Damage to a side each second is
--- the other side's total strength times RATE, spread over its markers by their share of health. Markers at 0 health are
--- dead. Returns the number lost by each side.
function FF.Resolve(sideA, sideB, seconds)
	local function Total(list) local sum = 0 for _, m in ipairs(list) do sum = sum + FF.Strength(m) end return sum end
	local function Hurt(list, damage)
		local hp = 0
		for _, m in ipairs(list) do hp = hp + math.max(m.Hp, 0) end
		if hp <= 0 then return end
		for _, m in ipairs(list) do if m.Hp > 0 then m.Hp = m.Hp - damage * (m.Hp / hp) end end
	end
	for _ = 1, math.floor(seconds) do
		local a, b = Total(sideA), Total(sideB)
		if a <= 0 or b <= 0 then break end
		Hurt(sideA, b * FF.RATE)
		Hurt(sideB, a * FF.RATE)
	end
	local function Dead(list) local n = 0 for _, m in ipairs(list) do if m.Hp <= 0 then n = n + 1 end end return n end
	return Dead(sideA), Dead(sideB)
end

--- The marker with the most strength in a list (it gets the credit for the other side's deaths).
function FF.Strongest(list)
	local best, bestStrength = nil, -1
	for _, m in ipairs(list) do
		local strength = FF.Strength(m)
		if strength > bestStrength then best, bestStrength = m, strength end
	end
	return best
end

--- Tells the ledger about markers of `list` that just died (once each), credited to the other side's strongest marker.
function FF.Report(list, killer)
	if not TW.Ledger then return end
	for _, m in ipairs(list) do
		if m.Hp <= 0 and not m.Reported then
			m.Reported = true
			TW.Ledger.Died(m.Provider .. ":" .. tostring(m.Entry), TW.Legion and TW.Legion.PRICE or 40, killer and (killer.Provider .. ":" .. tostring(killer.Entry)) or nil)
		end
	end
end

local function Dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

--- The nearest human to a point, in units (huge when there are none).
function FF.NearestHuman(pos)
	local best = math.huge
	for _, ply in ipairs(player.GetHumans()) do
		if IsValid(ply) then best = math.min(best, Dist(ply:GetPos(), pos)) end
	end
	return best
end

--- Turns a legion unit into a marker (the entity is removed). Returns the marker.
function FF.Freeze(base, unit, provider, entry)
	local marker = { Base = base, Provider = provider, Entry = entry, Pos = unit:GetPos(), Hp = unit:Health(), Max = unit:GetMaxHealth(),
		Speed = unit.GetMaxSpeed and unit:GetMaxSpeed() or FF.SPEED, Weight = unit.TW_Weight or 1 }
	marker.Immobile = unit.TW_Immobile or nil -- set down by a carrier: it holds its place as a marker too
	if marker.Immobile then marker.Speed = 0 elseif marker.Speed <= 0 then marker.Speed = FF.SPEED end
	unit:Remove()
	local list = FF.Markers[base]
	if not list then list = {} FF.Markers[base] = list end
	list[#list + 1] = marker
	if not FF.Announced then FF.Announced = true TW.Print("[TW] far fight: " .. entry .. " of " .. tostring(IsValid(base) and base.GetFactionName and base:GetFactionName() or "?") .. " is a marker while no player is near") end
	return marker
end

--- Makes a marker a real entity again at its place with its health. Returns the entity or nil.
function FF.Thaw(marker)
	local provider = TW.Providers.Get(marker.Provider)
	local unit = provider and provider.Spawn and provider.Spawn(marker.Entry, marker.Pos)
	if not IsValid(unit) then return nil end
	unit.TW_Base, unit.TW_Legion, unit.TW_Provider, unit.TW_Entry, unit.TW_Immobile = marker.Base, true, marker.Provider, marker.Entry, marker.Immobile
	if unit.SetHealth then unit:SetHealth(math.max(1, math.floor(marker.Hp))) end
	return unit
end

--- Moves a marker toward a point at its speed for dt seconds. With a route (marker.Route, waypoints from the navigation
--- graph) it walks the waypoints at full speed, the distance left at a corner carried on to the next; without one, it goes
--- straight at speed / DETOUR (the route it would really take is that much longer).
function FF.Advance(marker, target, dt)
	local route = marker.Route
	if not route then
		local dx, dy = target.x - marker.Pos.x, target.y - marker.Pos.y
		local len = math.sqrt(dx * dx + dy * dy)
		if len < 1 then return end
		local step = math.min(len, marker.Speed / FF.DETOUR * dt)
		marker.Pos = Vector(marker.Pos.x + dx / len * step, marker.Pos.y + dy / len * step, marker.Pos.z)
		return
	end
	local budget = marker.Speed * dt
	while budget > 0 do
		local point = route[marker.RouteAt]
		if not point then marker.Route = nil return end -- arrived: the goal's last leg is the route's end
		local dx, dy, dz = point.x - marker.Pos.x, point.y - marker.Pos.y, point.z - marker.Pos.z
		local len = math.sqrt(dx * dx + dy * dy)
		if len <= budget then
			marker.Pos = Vector(point.x, point.y, point.z)
			marker.RouteAt = marker.RouteAt + 1
			budget = budget - len
		else
			local part = budget / len
			marker.Pos = Vector(marker.Pos.x + dx * part, marker.Pos.y + dy * part, marker.Pos.z + dz * part)
			budget = 0
		end
	end
end

--- Asks the navigation graph for Marker's route to Goal when it has none for that goal (held until the goal changes).
--- Returns true when a request was made. A failed search is remembered for that goal: the marker goes straight.
function FF.Plan(marker, goal)
	local asked = marker.RouteGoal
	if asked and (asked.x - goal.x) ^ 2 + (asked.y - goal.y) ^ 2 < FF.REROUTE * FF.REROUTE then return false end
	local nav = TW.Nav
	if not (nav and nav.Ready and nav.Request) then return false end -- asked again once the graph is built
	local wanted = Vector(goal.x, goal.y, goal.z)
	marker.RouteGoal, marker.Route, marker.RouteAt = wanted, nil, 1
	nav.Request(marker, marker.Pos, goal, nil, function(path)
		if path and marker.RouteGoal == wanted and marker.Hp > 0 then marker.Route, marker.RouteAt = path, 1 end
	end)
	return true
end

--- One step (dt seconds): freeze far units, advance and fight markers, thaw those near a player. `target` gives a base's
--- objective position or nil: function(base) -> Vector.
local function Seen(unit)
	local at = unit:GetPos()
	return TW.HumanSees and TW.HumanSees(at.x, at.y, at.z + 40, FF.NEAR * FF.NEAR, FF.SEEN * FF.SEEN, -1, 0)
end

function FF.Step(dt, target)
	local legion = TW.Legion
	if not legion then return end
	-- far real units become markers, and so do the farthest ones while more than tw_legion_real exist (the entity budget)
	local real = {}
	for base, list in pairs(legion.Units) do
		if IsValid(base) then
			for i = #list, 1, -1 do
				local unit = list[i]
				if IsValid(unit) and not (unit.GetEnemy and IsValid(unit:GetEnemy())) then
					real[#real + 1] = { Base = base, List = list, Unit = unit, Far = FF.NearestHuman(unit:GetPos()) }
				end
			end
		end
	end
	table.sort(real, function(a, b) return a.Far > b.Far end)
	local budget = TW.CV and TW.CV.LegionReal and TW.CV.LegionReal:GetInt() or math.huge
	local live = 0
	for _, row in pairs(legion.Units) do live = live + #row end
	for pass = 1, #real do
		local row = real[pass]
		if live > budget or row.Far > FF.FAR and not Seen(row.Unit) then -- far is not enough: never vanish in front of anyone
			for i = #row.List, 1, -1 do
				if row.List[i] == row.Unit then table.remove(row.List, i) break end
			end
			FF.Freeze(row.Base, row.Unit, row.Unit.TW_Provider or "spawnmenu", row.Unit.TW_Entry or row.Unit:GetClass())
			live = live - 1
		end
	end
	-- markers ask for routes (a few a step) and advance
	local requests = 0
	for base, list in pairs(FF.Markers) do
		local goal = IsValid(base) and target and target(base)
		if goal then
			for _, marker in ipairs(list) do
				if requests < FF.ROUTE_REQUESTS and FF.Plan(marker, goal) then requests = requests + 1 end
				FF.Advance(marker, goal, dt)
			end
		end
	end
	-- hostile markers that meet fight (each marker is in at most one pairing a step: the first hostile side near it)
	local bases = {}
	for base in pairs(FF.Markers) do if IsValid(base) then bases[#bases + 1] = base end end
	for i = 1, #bases do
		for j = i + 1, #bases do
			local a, b = bases[i], bases[j]
			if TW.BasesHostile(a, b) then
				local near = { {}, {} }
				for _, ma in ipairs(FF.Markers[a]) do
					for _, mb in ipairs(FF.Markers[b]) do
						if Dist(ma.Pos, mb.Pos) <= FF.MEET then near[1][ma] = true near[2][mb] = true end
					end
				end
				local sideA, sideB = {}, {}
				for m in pairs(near[1]) do sideA[#sideA + 1] = m end
				for m in pairs(near[2]) do sideB[#sideB + 1] = m end
				if #sideA > 0 and #sideB > 0 then
					local topA, topB = FF.Strongest(sideA), FF.Strongest(sideB)
					FF.Resolve(sideA, sideB, dt)
					FF.Report(sideA, topB)
					FF.Report(sideB, topA)
				end
			end
		end
	end
	-- the dead go; markers near a player become real
	for base, list in pairs(FF.Markers) do
		for i = #list, 1, -1 do
			local marker = list[i]
			if marker.Hp <= 0 then
				table.remove(list, i)
			elseif IsValid(base) and live < budget and (FF.NearestHuman(marker.Pos) <= FF.NEAR or TW.CamSees and TW.CamSees(marker.Pos.x, marker.Pos.y, marker.Pos.z)) then
				local unit = FF.Thaw(marker)
				if unit then
					table.remove(list, i)
					local units = legion.Of(base)
					units[#units + 1] = unit
					if legion.Provoke then legion.Provoke(unit, base) end -- a unit made real again is put on its side afresh
					live = live + 1
				end
			end
		end
	end
end

--- How many markers a base has (for the menu and the war's numbers).
function FF.Count(base) return #(FF.Markers[base] or {}) end

hook.Add("TW_BaseRemoved", "TW_FarFight", function(base) FF.Markers[base] = nil end)

-- The legion's markers step every STEP_S seconds; a base's target is the one its commander last gave the legion.
local STEP_S = 2
if timer and timer.Create then
	timer.Create("TW_FarFight", STEP_S, 0, function()
		FF.Step(STEP_S, function(base) return base.TWState and base.TWState.LegionTarget end)
	end)
end
