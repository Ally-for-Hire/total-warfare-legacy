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
E.POST_COST, E.POST_RESERVE, E.POST_INCOME = 20, 40, 0.25 -- a post is cheap: the war's upkeep keeps treasuries low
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
--- the most. Second result when none: why. Side needs POST_COST (+ its reserve once it has a post) in supply and fewer posts than its doctrine keeps (Profile, sh_doctrine.lua;
--- nil: POST_RESERVE and POSTS_MAX).
--- Owner(i) is the cell's holder, Enemy(i) the hostile presence around it, Value(i) its worth.
function E.Choose(side, points, posts, sites, owner, enemy, value, profile)
	local postsMax, reserve = profile and profile.Posts or E.POSTS_MAX, profile and profile.PostReserve or E.POST_RESERVE
	if postsMax <= 0 then return nil, "its doctrine keeps no posts" end
	local mine, taken = 0, {}
	for _, post in ipairs(posts) do
		taken[post.Cell] = true
		if post.Owner == side then mine = mine + 1 end
	end
	if mine >= postsMax then return nil, "at its limit of posts" end
	-- a side's first post is its economy (sv_extract.lua rigs): it keeps no reserve back for it
	local need = E.POST_COST + (mine > 0 and reserve or 0)
	if points < need then return nil, string.format("%d free of the %d a post needs", points, need) end
	local best, held = nil, 0
	for _, i in ipairs(sites) do
		if owner(i) == side and not taken[i] then
			held = held + 1
			if enemy(i) == 0 then
				if not best or value(i) > value(best) then best = i end
			end
		end
	end
	if not best then return nil, held == 0 and "holds no resource site" or "every held resource site has an enemy near" end
	return best
end

--- Supply a second Side's posts stock (carried home by runners, sv_supply.lua), each at its rig's rate (sv_extract.lua).
function E.Income(side)
	local n = 0
	for _, post in ipairs(E.Posts) do if post.Owner == side then n = n + (TW.Extract and TW.Extract.Rate(post) or E.POST_INCOME) end end
	return n
end

--- The share of their rigs' rates Side's posts stock: its whole income never passes twice tw_req_income a minute (what
--- holding the whole map gives, the AAS scale), so posts fill what the ground it holds leaves of that.
function E.Scale(side)
	local raw = E.Income(side)
	if raw <= 0 then return 1 end
	local mult = side.GetIncomeMult and side:GetIncomeMult() or 1
	local room = 2 * TW.CV.BaseIncome:GetFloat() / 60 * mult - (TW.BaseIncome and TW.BaseIncome(side) or 0)
	return math.Clamp(room / raw, 0, 1)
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

-- The name of the region holding Cell, for the voice (nil: the voice says "the front").
local function PlaceOf(cell)
	local region = TW.Regions and TW.Regions.OfCell and TW.Regions.OfCell(cell)
	return region and region.GetName and region:GetName() or nil
end
local function Tell(kind, facts) if TW.Tell then TW.Tell(kind, facts) end end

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
	TW.Print(string.format("[TW] expansion: %d resource sites over %d cells", #E.Sites, s.N))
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
	if TW.Extract and TW.Extract.SeatAt then TW.Extract.SeatAt(cache, spot) end -- on the ground, not at the cell's spot height
	cache:SetColor(TW.FactionData and TW.FactionData.Tint(side) or color_white) -- none for a faction in its own colours
	cache.TW_Post = true
	side:SetPoints(side:GetPoints() - E.POST_COST)
	local post = setmetatable({ Owner = side, Cell = i, Pos = spot, Cache = cache }, PostMeta)
	E.Posts[#E.Posts + 1] = post
	if TW.Works then TW.Works.Add("post", cache, post, side) end -- the works flag it for the war map (sv_works.lua)
	Tell("post_built", { Side = side, Place = PlaceOf(i), Pos = spot })
end

--- Post Index falls (Taker took its ground; nil when the layout changed): its cache and cover go.
function E.Fall(index, taker)
	local post = table.remove(E.Posts, index)
	if not post then return end
	if TW.Works then TW.Works.Lose(post.Cache, taker and "taken" or "retired") end
	if IsValid(post.Cache) then post.Cache:Remove() end
	if TW.Fort and TW.Fort.SiteRemoved then TW.Fort.SiteRemoved(post) end
	if TW.Emplace then TW.Emplace.PostGone(post) end -- its nests and mortar pits (sv_emplace.lua)
	if TW.Extract then TW.Extract.PostGone(post) end -- its rig burns (sv_extract.lua)
	if taker then
		Tell("post_fell", { Side = taker, Owner = post.Owner, Place = PlaceOf(post.Cell), Pos = post.Pos })
		if hook and hook.Run then hook.Run("TW_PostFell", post, taker) end
	end
end

E.GARRISON_SHARE = 1 / 3 -- of a side's rifle squads: the rest are for fighting

--- Side's posts that get a squad: the ones nearest an enemy, as many as GARRISON_SHARE of its rifle squads (one at
--- least). Live: four posts by one headquarters held 18 of 36 soldiers for good, and that side stopped attacking.
function E.Manned(side)
	local mine = {}
	for _, post in ipairs(E.Posts) do if post.Owner == side then mine[#mine + 1] = post end end
	local inf = TW.Infantry
	if #mine == 0 or not (inf and inf.ForBase and TW.ActiveBases) then return mine end
	local rifles, foes = 0, {}
	for _, squad in ipairs(inf.ForBase(side)) do if squad.Role ~= "at" and #squad.Members > 0 then rifles = rifles + 1 end end
	for _, base in ipairs(TW.ActiveBases()) do if TW.BasesHostile(side, base) then foes[#foes + 1] = base:GetPos() end end
	local function Front(post)
		local best = math.huge
		for _, p in ipairs(foes) do best = math.min(best, (post.Pos.x - p.x) ^ 2 + (post.Pos.y - p.y) ^ 2) end
		return best
	end
	table.sort(mine, function(a, b) return Front(a) < Front(b) end)
	for i = #mine, math.max(1, math.floor(rifles * E.GARRISON_SHARE)) + 1, -1 do mine[i] = nil end
	return mine
end

--- The post Squad should hold: its own while that post is still one to man, else one with no live garrison (it takes
--- it). Nil: free for other work. One rifle squad holds a manned post until it falls or the squad dies.
function E.GarrisonFor(squad)
	local held = squad.Garrison
	local posts = (held or squad.Role ~= "at") and E.Manned(squad.Base) or {}
	if held then
		for _, post in ipairs(posts) do if post == held then return post end end
		if held.Keeper == squad then held.Keeper = nil end
		squad.Garrison = nil
	end
	if squad.Role == "at" then return nil end
	for _, post in ipairs(posts) do
		local keeper = post.Keeper
		if not (keeper and keeper.Members and #keeper.Members > 0) then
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
		-- a post is an investment: what one more bare post would stock, on the side's income scale (sv_supply.lua)
		local gain = (TW.Extract and TW.Extract.Rate({ Owner = side }) or E.POST_INCOME) * E.Scale(side)
		local cell, why = E.Choose(side, (TW.Quota and TW.Quota.Free and TW.Quota.Free(side, E.POST_COST, gain) or side:GetPoints()), E.Posts, E.Sites, function(i) return s.Owner[i] end,
			function(i) return s.EnemyAround(i, side) end, function(i) return s.Value[i] end, TW.Doctrine and TW.Doctrine.Of(side))
		if side.TWState then side.TWState.PostWhy = why end -- why the last pass built no post (nil after one)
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
if hook and hook.Add then hook.Add("InitPostEntity", "TW_ExpandModels", function() util.PrecacheModel(E.POST_MODEL) end) end
