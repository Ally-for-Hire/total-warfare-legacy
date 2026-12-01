-- Expansion (the living war, dev/PLAN.md; TOTAL_WARFARE.md section 0): resource sites and forward posts, the StarCraft
-- half of the war. Each map gets SITES resource sites: its most valuable cells (map objectives, buildings, hills; sv_sectors.lua
-- S.Value) first, then cells spread across the ground, so every map has places worth owning. A site cell is worth
-- SITE_VALUE more, so territory, raids, forts and income (all read S.Value) fight over it with no new orders.
-- A side that holds a site, with no enemy in or around it and supply to spare, builds a forward post there: a supply
-- cache in the world (POST_MODEL), POST_COST up front. A post pays POST_INCOME a second, its side's new squads come out
-- of its HQ and posts in turn (the front is fed from the front), and the side's work crews fortify it like any ground
-- (sv_fort.lua). It falls the moment its cell passes to an enemy, cache and cover with it. Every build and loss is
-- announced, so a watcher sees the map being taken and lost.
TW = TW or {}
local E = TW.Expand or {}
TW.Expand = E
E.SITES_MIN, E.SITES_MAX, E.CELLS_PER_SITE = 3, 12, 10
E.SITE_VALUE = 1
E.POST_COST, E.POST_RESERVE, E.POST_INCOME = 120, 80, 1.5
E.POSTS_MAX = 4 -- per side
E.EVERY = 10
E.POST_MODEL = "models/items/ammocrate_smg1.mdl"
E.POST_R, E.PER_POST = 500, 6 -- fort ring and pieces around a post
E.Sites = E.Sites or {}     -- cell indices
E.IsSite = E.IsSite or {}   -- [cell] = true
E.Posts = E.Posts or {}     -- { Owner, Cell, Pos, Cache }
E.Gen = E.Gen or -1

--- Count resource sites for a map of N cells: one per CELLS_PER_SITE, within SITES_MIN..SITES_MAX (never more than N).
function E.SiteCount(n) return math.min(n, math.Clamp(math.floor(n / E.CELLS_PER_SITE), E.SITES_MIN, E.SITES_MAX)) end

--- Picks Count sites from N cells: Value(i) and Center(i) -> x, y. Valuable cells first, then the cell farthest from every
--- site so far, ties to value, so sites cover the map. Returns cell indices.
function E.PickSites(n, count, value, center)
	local picked, isPicked = {}, {}
	local function Gap(i)
		local x, y = center(i)
		local best = math.huge
		for _, j in ipairs(picked) do
			local px, py = center(j)
			best = math.min(best, (x - px) ^ 2 + (y - py) ^ 2)
		end
		return best
	end
	while #picked < count do
		local bestI, bestScore
		for i = 1, n do
			if not isPicked[i] then
				local score = value(i) > 1 and 1e18 * value(i) + Gap(i) or (#picked == 0 and -i or Gap(i) * value(i))
				if not bestScore or score > bestScore then bestI, bestScore = i, score end
			end
		end
		if not bestI then break end
		picked[#picked + 1], isPicked[bestI] = bestI, true
	end
	return picked
end

--- The site Side should build a post on now, or nil: one it holds, with no enemy in or around it, no post on it, worth
--- the most. Side needs POST_COST + its reserve in supply and fewer posts than its doctrine keeps (Profile, sh_doctrine.lua;
--- nil: POST_RESERVE and POSTS_MAX).
--- Owner(i) is the cell's holder, Enemy(i) the hostile presence around it, Value(i) its worth.
function E.Choose(side, points, posts, sites, owner, enemy, value, profile)
	local postsMax, reserve = profile and profile.Posts or E.POSTS_MAX, profile and profile.PostReserve or E.POST_RESERVE
	if postsMax <= 0 or points < E.POST_COST + reserve then return nil end
	local mine, taken = 0, {}
	for _, post in ipairs(posts) do
		taken[post.Cell] = true
		if post.Owner == side then mine = mine + 1 end
	end
	if mine >= postsMax then return nil end
	local best
	for _, i in ipairs(sites) do
		if owner(i) == side and not taken[i] and enemy(i) == 0 and (not best or value(i) > value(best)) then best = i end
	end
	return best
end

--- Supply a second Side's posts stock (carried home by runners, sv_supply.lua).
function E.Income(side)
	local n = 0
	for _, post in ipairs(E.Posts) do if post.Owner == side then n = n + 1 end end
	return n * E.POST_INCOME
end

--- Where Side's next squad comes out: its HQ and its posts in turn (nil = the HQ's own spot).
function E.SpawnAt(side)
	local spots = {}
	for _, post in ipairs(E.Posts) do if post.Owner == side then spots[#spots + 1] = post.Pos end end
	if #spots == 0 then return nil end
	local state = side.TWState
	local turn = ((state and state.SpawnTurn) or 0) % (#spots + 1) + 1
	if state then state.SpawnTurn = turn end
	return spots[turn - 1] -- turn 1 is the HQ
end

local function Name(side) return IsValid(side) and side:GetFactionName() or "?" end

-- Lays the sites over a new sector layout, raising each site cell's worth.
local function Layout(s)
	if E.Gen == s.Gen then return end
	for i = #E.Posts, 1, -1 do E.Fall(i, nil) end
	E.Gen = s.Gen
	E.Sites = E.PickSites(s.N, E.SiteCount(s.N), function(i) return s.Value[i] end, s.Center)
	E.IsSite = {}
	for _, i in ipairs(E.Sites) do
		E.IsSite[i] = true
		s.Total = s.Total - s.Value[i]
		s.Value[i] = math.min(s.VALUE_MAX + E.SITE_VALUE, s.Value[i] + E.SITE_VALUE)
		s.Total = s.Total + s.Value[i]
	end
	print(string.format("[TW] expansion: %d resource sites over %d cells", #E.Sites, s.N))
end

-- A post is also its side's forward depot (sv_resupply.lua) and answers what a held region did: where it is, who
-- holds it, how far it serves, and whether enemies stand on its cell. What it can hand out is its stock (sv_supply.lua).
local PostMeta = {}
PostMeta.__index = PostMeta
function PostMeta:IsValid() for _, post in ipairs(E.Posts) do if post == self then return true end end return false end
function PostMeta:GetPos() return self.Pos end
function PostMeta:GetOwnerBase() return self.Owner end
function PostMeta:GetRadius() return E.POST_R end
function PostMeta:GetName() return "forward post" end
function PostMeta:GetContested() local s = TW.Sectors return s ~= nil and s.N > 0 and s.EnemyAround(self.Cell, self.Owner) > 0 end
E.PostMeta = PostMeta

function E.Build(side, i)
	local s = TW.Sectors
	local spot = s.Spot[i]
	local cache = ents.Create("prop_physics")
	if not IsValid(cache) then return end
	cache:SetModel(E.POST_MODEL)
	cache:SetPos(spot + Vector(0, 0, 4))
	cache:SetAngles(Angle(0, math.random(0, 359), 0))
	cache:Spawn()
	local ph = cache:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	cache:SetNW2Bool("TW_Fort", true) -- the war map draws it with the forts (cl_warmap.lua)
	cache:SetColor(TW.FactionData and TW.FactionData.Tint(side) or color_white) -- none for a faction in its own colours
	cache.TW_Post = true
	side:SetPoints(side:GetPoints() - E.POST_COST)
	E.Posts[#E.Posts + 1] = setmetatable({ Owner = side, Cell = i, Pos = spot, Cache = cache }, PostMeta)
	TW.Notify(string.format("%s builds a forward post.", Name(side)))
end

--- Post Index falls (Taker took its ground; nil when the layout changed): its cache and cover go.
function E.Fall(index, taker)
	local post = table.remove(E.Posts, index)
	if not post then return end
	if IsValid(post.Cache) then post.Cache:Remove() end
	if TW.Fort and TW.Fort.SiteRemoved then TW.Fort.SiteRemoved(post) end
	if TW.Emplace then TW.Emplace.PostGone(post) end -- its nests and mortar pits (sv_emplace.lua)
	if taker then
		TW.Notify(string.format("%s overruns a %s forward post.", Name(taker), Name(post.Owner)))
		if hook and hook.Run then hook.Run("TW_PostFell", post, taker) end
	end
end

--- The post Squad should hold: its own while that post stands, else a post of its side with no live garrison (it takes
--- it). Nil: free for other work. One rifle squad holds each post until the post falls or the squad dies.
function E.GarrisonFor(squad)
	local held = squad.Garrison
	if held then
		for _, post in ipairs(E.Posts) do if post == held then return post end end
		squad.Garrison = nil
	end
	if squad.Role == "at" then return nil end
	for _, post in ipairs(E.Posts) do
		local keeper = post.Keeper
		if post.Owner == squad.Base and not (keeper and keeper.Members and #keeper.Members > 0) then
			post.Keeper, squad.Garrison = squad, post
			return post
		end
	end
end

function E.Think()
	local s = TW.Sectors
	if not (s and s.N and s.N > 0) then return end
	Layout(s)
	for i = #E.Posts, 1, -1 do
		local post = E.Posts[i]
		local holder = s.Owner[post.Cell]
		if not IsValid(post.Owner) then E.Fall(i, nil)
		elseif holder and holder ~= post.Owner and TW.BasesHostile(holder, post.Owner) then E.Fall(i, holder) end
	end
	for _, side in ipairs(TW.ActiveBases()) do
		local cell = E.Choose(side, side:GetPoints(), E.Posts, E.Sites, function(i) return s.Owner[i] end,
			function(i) return s.EnemyAround(i, side) end, function(i) return s.Value[i] end, TW.Doctrine and TW.Doctrine.Of(side))
		if cell then E.Build(side, cell) end
	end
end

if timer and timer.Create then
	timer.Create("TW_Expand", E.EVERY, 0, function() if TW.CV.Enabled:GetBool() then E.Think() end end)
end
if hook and hook.Add then
	hook.Add("EntityRemoved", "TW_Expand", function(ent)
		if not ent.TW_Post then return end
		for i, post in ipairs(E.Posts) do if post.Cache == ent then table.remove(E.Posts, i) return end end
	end)
end
