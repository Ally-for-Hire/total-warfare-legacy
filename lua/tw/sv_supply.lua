-- Supply runs (TOTAL_WARFARE.md section 0, stroke A): a forward post's income is goods at the post, not money at home.
-- Each post stocks expand.POST_INCOME supply a second (up to STOCK_MAX); once it holds RUN_AT, a rifleman of its
-- garrison carries the stock to his HQ with a crate on his back (tw_soldier ENT:Seat pins his route). Delivered, it is
-- the side's supply; if he is killed on the way, the killer's side takes PLUNDER of it and the rest is lost. A post
-- nobody holds stocks until full and waits; a horde's post (creatures carry nothing) pays its side directly.
-- Physical only: every point a post earns walks home through the map and can be cut on the way.
-- Raiders (sv_infantry.lua Inf.Guerrilla): once a side's soldier has seen a runner, that side knows the post's route
-- home for ROUTE_MEMORY s; its raid squads lie in ambush AMBUSH_FRAC of the way from the post to the enemy HQ, one
-- squad per route, until the route is forgotten or the post falls.
-- Cost: one 2 s timer over the posts and runs; no entity queries.
TW = TW or {}
local Sup = TW.Supply or {}
TW.Supply = Sup

Sup.RUN_AT, Sup.STOCK_MAX = 60, 240
Sup.HOME_R = 450        -- a runner this close to his HQ has delivered
Sup.RUN_MAX = 240       -- s: a runner who has not arrived by then gives the stock back to the post and rejoins
Sup.PLUNDER = 0.5
Sup.EVERY = 2
Sup.CRATE_MODEL = "models/items/item_item_crate.mdl"
Sup.Runs = Sup.Runs or {} -- { Post, Side, Runner, Cargo, Started, Crate }
Sup.ROUTE_MEMORY, Sup.AMBUSH_FRAC = 300, 0.4
Sup.Stats = Sup.Stats or { Delivered = 0, Cut = 0, Lost = 0 } -- supply delivered, plundered and lost this server run

--- Stock after Dt seconds at Rate, never above Max (STOCK_MAX when nil).
function Sup.Accrue(stock, rate, dt, max) return math.min(max or Sup.STOCK_MAX, (stock or 0) + rate * dt) end

--- The garrison member to carry the stock home: a living rifleman (no creature, no anti-armour soldier) not manning an
--- emplacement and not already running, with at least one comrade left to hold the post. Nil: none.
function Sup.PickRunner(members)
	local alive, pick = 0, nil
	for _, member in ipairs(members or {}) do
		if IsValid(member) and member:Health() > 0 then
			alive = alive + 1
			if not pick and member.Seat and not member.Arch and not member.TW_AT and not member.TW_Seat and not member.TW_Cargo then pick = member end
		end
	end
	return alive >= 2 and pick or nil
end

--- True when Pos is within HOME_R of Home (2D).
function Sup.Home(pos, home)
	local dx, dy = pos.x - home.x, pos.y - home.y
	return dx * dx + dy * dy < Sup.HOME_R * Sup.HOME_R
end

--- The side that killed a runner (a soldier, a TW vehicle, a player on a side), or nil.
function Sup.KillerSide(attacker)
	if not IsValid(attacker) then return nil end
	if IsValid(attacker.TW_Base) then return attacker.TW_Base end
	local owner = TW.TWOwner and TW.TWOwner(attacker)
	if IsValid(owner) then return owner end
	if attacker:IsPlayer() and TW.PlayerBase then return TW.PlayerBase(attacker) end
end

--- The ambush spot on a route from a post at From to its HQ at To: AMBUSH_FRAC of the way, on the post's side.
function Sup.AmbushSpot(from, to)
	local frac = Sup.AMBUSH_FRAC
	return from.x + (to.x - from.x) * frac, from.y + (to.y - from.y) * frac
end

--- The post whose route Side's raid squad at Pos should ambush: an enemy post whose route Side saw within
--- ROUTE_MEMORY of Now and no other squad holds (Claimed: { [post] = true }), nearest ambush spot first. Hostile(a, b).
--- Returns the post and the spot's x, y, or nil.
function Sup.PickAmbush(side, pos, posts, claimed, now, hostile)
	local best, bestX, bestY, bestDist
	for _, post in ipairs(posts) do
		local seen = post.SeenBy and post.SeenBy[side]
		if seen and now - seen < Sup.ROUTE_MEMORY and not claimed[post] and post.Owner ~= side and hostile(post.Owner, side) then
			local home = post.Owner:GetPos()
			local x, y = Sup.AmbushSpot(post.Pos, home)
			local dist = (x - pos.x) ^ 2 + (y - pos.y) ^ 2
			if not bestDist or dist < bestDist then best, bestX, bestY, bestDist = post, x, y, dist end
		end
	end
	if best then return best, bestX, bestY end
end

--- True while an ambush order on Post still stands for Side: the post stands and its route is remembered.
function Sup.AmbushHolds(side, post, posts, now)
	local seen = post.SeenBy and post.SeenBy[side]
	if not (seen and now - seen < Sup.ROUTE_MEMORY) then return false end
	for _, other in ipairs(posts) do if other == post then return true end end
	return false
end

-- Each run's runner: a soldier of another side who has him as his enemy has seen him, and his side learns the route.
local function Sightings(now)
	if #Sup.Runs == 0 then return end
	local carrying = {}
	for _, run in ipairs(Sup.Runs) do if IsValid(run.Runner) then carrying[run.Runner] = run end end
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		for _, member in ipairs(squad.Members or {}) do
			local run = IsValid(member) and member.Enemy and carrying[member.Enemy]
			if run and run.Side ~= squad.Base then
				local post = run.Post
				post.SeenBy = post.SeenBy or {}
				post.SeenBy[squad.Base] = now
			end
		end
	end
end

local function Name(side) return IsValid(side) and side:GetFactionName() or "?" end

--- Puts a supply crate on Soldier's back (the tell of a carrier: supply runners, colony carriers). Returns the crate,
--- or nil when none could be made; it is kept on the soldier as TW_Crate.
function Sup.Crate(soldier)
	local crate = ents.Create("prop_dynamic")
	if not IsValid(crate) then return nil end
	crate:SetModel(Sup.CRATE_MODEL)
	crate:SetModelScale(0.45)
	crate:SetPos(soldier:GetPos() + soldier:GetForward() * -10 + Vector(0, 0, 46))
	crate:SetAngles(soldier:GetAngles())
	crate:SetParent(soldier)
	crate:Spawn()
	soldier.TW_Crate = crate
	return crate
end

--- Takes the crate off Soldier (Crate given: that one, even when the soldier is gone).
function Sup.Uncrate(soldier, crate)
	crate = crate or (IsValid(soldier) and soldier.TW_Crate)
	if IsValid(soldier) then soldier.TW_Crate = nil end
	if IsValid(crate) then crate:Remove() end
end

local function End(index)
	local run = table.remove(Sup.Runs, index)
	local runner = run.Runner
	if IsValid(runner) then runner.TW_Cargo = nil if runner.Seat then runner:Seat(nil) end end
	Sup.Uncrate(runner, run.Crate)
	return run
end

local function Start(post, runner)
	local side = post.Owner
	local cargo = math.floor(post.Stock)
	post.Stock = post.Stock - cargo
	local run = { Post = post, Side = side, Runner = runner, Cargo = cargo, Started = CurTime() }
	runner.TW_Cargo = run
	runner:Seat(side:GetPos())
	run.Crate = Sup.Crate(runner)
	Sup.Runs[#Sup.Runs + 1] = run
end

--- One pass: posts stock, full posts send a runner, runners home deliver.
function Sup.Think(dt)
	local expand = TW.Expand
	if not expand then return end
	local extract = TW.Extract
	for _, post in ipairs(expand.Posts) do
		local side = post.Owner
		if IsValid(side) then
			-- a post's rig (sv_extract.lua) raises its rate, and its store with it so one runner can keep up
			local rate = extract and extract.Rate(post) or expand.POST_INCOME
			local paid = rate * (expand.Scale and expand.Scale(side) or 1) -- the side's income stays on the scale
			post.Stock = Sup.Accrue(post.Stock, paid, dt, Sup.STOCK_MAX * math.max(1, rate / expand.POST_INCOME))
			local members = post.Keeper and post.Keeper.Members
			local first = members and members[1]
			if IsValid(first) and first.Arch then -- creatures carry nothing: the horde's post pays at once
				side:SetPoints(side:GetPoints() + post.Stock)
				post.Stock = 0
			elseif post.Stock >= Sup.RUN_AT and not post.Running then
				local runner = Sup.PickRunner(members)
				if runner then post.Running = true Start(post, runner) end
			end
		end
	end
	local now = CurTime()
	Sightings(now)
	for i = #Sup.Runs, 1, -1 do
		local run = Sup.Runs[i]
		local runner, side = run.Runner, run.Side
		if not (IsValid(runner) and runner:Health() > 0 and IsValid(side)) then
			run.Post.Running = nil
			End(i) -- died without the hook (removed, side gone): the stock is lost
			Sup.Stats.Lost = Sup.Stats.Lost + run.Cargo
		elseif Sup.Home(runner:GetPos(), side:GetPos()) then
			run.Post.Running = nil
			End(i)
			side:SetPoints(side:GetPoints() + run.Cargo)
			Sup.Stats.Delivered = Sup.Stats.Delivered + run.Cargo
		elseif now - run.Started > Sup.RUN_MAX then
			run.Post.Running = nil
			End(i)
			run.Post.Stock = Sup.Accrue(run.Post.Stock, run.Cargo, 1) -- stuck: the goods go back to the post
		end
	end
end

--- A runner killed on the way: the killer's side plunders PLUNDER of his load, the rest is lost.
function Sup.Killed(npc, attacker)
	local run = npc.TW_Cargo
	if not run then return end
	for i, other in ipairs(Sup.Runs) do
		if other == run then
			run.Post.Running = nil
			End(i)
			local taker = Sup.KillerSide(attacker)
			local share = math.floor(run.Cargo * Sup.PLUNDER)
			if IsValid(taker) and taker ~= run.Side and share > 0 then
				taker:SetPoints(taker:GetPoints() + share)
				Sup.Stats.Cut = Sup.Stats.Cut + share
				TW.Notify(string.format("%s cuts a %s supply run and takes %d supply.", Name(taker), Name(run.Side), share))
			else
				TW.Notify(string.format("A %s supply run is lost.", Name(run.Side)))
			end
			return
		end
	end
end

if timer and timer.Create then
	timer.Create("TW_Supply", Sup.EVERY, 0, function() if TW.CV.Enabled:GetBool() then Sup.Think(Sup.EVERY) end end)
end
if hook and hook.Add then hook.Add("TW_NPCKilled", "TW_Supply", function(npc, attacker) Sup.Killed(npc, attacker) end) end
if hook and hook.Add then hook.Add("InitPostEntity", "TW_SupplyModels", function() -- spawned once: a first spawn loads more than the model
	local crate = ents.Create("prop_physics")
	if IsValid(crate) then crate:SetModel(Sup.CRATE_MODEL) crate:Spawn() crate:Remove() end
end) end
