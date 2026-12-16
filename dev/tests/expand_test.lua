-- Expansion (sv_expand.lua): resource sites cover the map, valuable ground first; posts go where a side safely holds a site.
return function(check, root)
	local saved = TW.Expand
	TW.Expand = nil
	dofile(root .. "lua/tw/sv_expand.lua")
	if not (TW.Doctrine and TW.Doctrine.Profiles) then dofile(root .. "lua/tw/sh_doctrine.lua") end
	local e = TW.Expand
	check(e.SiteCount(5) == 3 and e.SiteCount(60) == 6 and e.SiteCount(500) == 12 and e.SiteCount(2) == 2, "expand: one site per ten cells, at least three, at most twelve, never more than the map")
	-- a 10 x 1 strip of cells; cell 7 holds a map objective
	local function Center(i) return i * 1000, 0 end
	local function Value(i) return i == 7 and 2 or 1 end
	local sites = e.PickSites(10, 3, Value, Center)
	check(sites[1] == 7, "expand: the valuable cell is a site first")
	local spread = true
	for a = 1, #sites do for b = a + 1, #sites do if math.abs(sites[a] - sites[b]) < 3 then spread = false end end end
	check(#sites == 3 and spread, "expand: the other sites spread across the map")
	-- choosing a post
	local red, blue = {}, {}
	local owner = { [1] = red, [2] = red, [3] = blue }
	local function Owner(i) return owner[i] end
	local function Enemy(i) return i == 2 and 3 or 0 end
	local function Worth(i) return i == 2 and 3 or 1 end
	check(e.Choose(red, 1000, {}, { 1, 2, 3 }, Owner, Enemy, Worth) == 1, "expand: a held site with no enemy near is built on; a contested one is not, however rich")
	check(e.Choose(red, e.POST_COST - 1, {}, { 1, 2, 3 }, Owner, Enemy, Worth) == nil and e.Choose(red, e.POST_COST, {}, { 1, 2, 3 }, Owner, Enemy, Worth) == 1,
		"expand: a first post needs only its cost (it is the economy: no reserve kept back)")
	check(e.Choose(red, e.POST_COST + e.POST_RESERVE - 1, { { Owner = red, Cell = 101 } }, { 1, 2, 3 }, Owner, Enemy, Worth) == nil,
		"expand: no further post without the supply to spare")
	check(e.Choose(red, 1e6, {}, { 1, 2, 3 }, Owner, Enemy, Worth, TW.Doctrine.Profiles.settler) == nil, "expand: a settler (dev/docs/COLONY.md) builds no post, however rich")
	check(e.Choose(red, 1000, { { Owner = red, Cell = 1 } }, { 1, 2, 3 }, Owner, Enemy, Worth) == nil, "expand: a site is built on once")
	-- when it picks none it says why, so a war with no post can be read
	local _, why = e.Choose(red, 1000, {}, { 3 }, Owner, Enemy, Worth)
	check(why == "holds no resource site", "expand: no held site: " .. tostring(why))
	_, why = e.Choose(red, 1000, {}, { 2, 3 }, Owner, Enemy, Worth)
	check(why == "every held resource site has an enemy near", "expand: only contested sites: " .. tostring(why))
	_, why = e.Choose(red, e.POST_COST - 1, {}, { 1 }, Owner, Enemy, Worth)
	check(why == string.format("%d free of the %d a post needs", e.POST_COST - 1, e.POST_COST), "expand: too little free: " .. tostring(why))
	_, why = e.Choose(red, 1000, {}, { 1 }, Owner, Enemy, Worth, TW.Doctrine.Profiles.settler)
	check(why == "its doctrine keeps no posts", "expand: a doctrine with no posts: " .. tostring(why))
	_, why = e.Choose(red, 1000, {}, { 1 }, Owner, Enemy, Worth)
	check(why == nil, "expand: a post chosen needs no reason")
	local many = {}
	for k = 1, e.POSTS_MAX do many[k] = { Owner = red, Cell = 100 + k } end
	check(e.Choose(red, 1000, many, { 1 }, Owner, Enemy, Worth) == nil, "expand: a side holds at most POSTS_MAX posts")
	-- income and production
	e.Posts = { { Owner = red, Pos = "p1" }, { Owner = blue, Pos = "p2" }, { Owner = red, Pos = "p3" } }
	red.TWState = {}
	check(e.Income(red) == 2 * e.POST_INCOME and e.Income({}) == 0, "expand: each post pays its side")
	local order = { e.SpawnAt(red), e.SpawnAt(red), e.SpawnAt(red), e.SpawnAt(red) }
	check(order[1] == nil and order[2] == "p1" and order[3] == "p3" and order[4] == nil, "expand: squads come out of the HQ and each post in turn")
	-- a fallen post is told through the one voice (sv_voice.lua), naming the taker, the owner and the place
	local stash = { Tell = TW.Tell, Fort = TW.Fort, Emplace = TW.Emplace, Regions = TW.Regions }
	local told = {}
	TW.Tell = function(kind, facts) told[#told + 1] = { Kind = kind, Facts = facts } end
	TW.Fort, TW.Emplace = nil, nil
	TW.Regions = { OfCell = function(cell) return cell == 5 and { GetName = function() return "Hill 3" end } or nil end }
	e.Posts = { { Owner = red, Cell = 5, Pos = "p5" } }
	e.Fall(1, blue)
	local fell = told[1]
	check(#told == 1 and fell.Kind == "post_fell" and fell.Facts.Side == blue and fell.Facts.Owner == red and fell.Facts.Place == "Hill 3" and fell.Facts.Pos == "p5",
		"expand: a post overrun is told as post_fell with its taker, owner, place and position")
	e.Posts = { { Owner = red, Cell = 5, Pos = "p5" } }
	e.Fall(1, nil)
	check(#told == 1, "expand: a post cleared by a new layout is not told")
	-- a post is a work (sv_works.lua): its cache leaves the registry when the post falls, taken or retired
	local works = TW.Works
	local lostWhy = {}
	hook.Add("TW_WorkLost", "expand_test", function(work, why) lostWhy[#lostWhy + 1] = why end)
	local function Cache() return { Valid = true, SetNW2Bool = function() end, GetPos = function() return Vector(0, 0, 0) end, Remove = function() end } end
	for _, taker in ipairs({ blue, false }) do
		local cache = Cache()
		e.Posts = { { Owner = red, Cell = 5, Pos = "p5", Cache = cache } }
		works.Add("post", cache, e.Posts[1], red)
		e.Fall(1, taker or nil)
		check(works.ByEnt[cache] == nil and lostWhy[#lostWhy] == (taker and "taken" or "retired"),
			"expand: a post " .. (taker and "overrun" or "cleared by a new layout") .. " leaves the works as " .. (taker and "taken" or "retired"))
	end
	hook.Remove("TW_WorkLost", "expand_test")
	local source = io.open(root .. "lua/tw/sv_expand.lua"):read("*a")
	check(not source:find("TW.Notify(", 1, true), "expand: every announcement goes through TW.Tell, none through TW.Notify")
	check(source:find('Works.Add("post", cache', 1, true) and not source:find('SetNW2Bool("TW_Fort"', 1, true), "expand: a post registers as a work; the works own the war map flag")
	TW.Tell, TW.Fort, TW.Emplace, TW.Regions = stash.Tell, stash.Fort, stash.Emplace, stash.Regions
	e.Posts = {}
	TW.Expand = saved
	-- Owner: "the war has become completely stagnant". Posts pinned half a side's squads for good.
	do
		local keep = { Infantry = TW.Infantry, ActiveBases = TW.ActiveBases, Hostile = TW.BasesHostile, Posts = e.Posts }
		local home = { GetPos = function() return { x = 0, y = 0 } end }
		local foe = { GetPos = function() return { x = 10000, y = 0 } end }
		local squads = {}
		for i = 1, 6 do squads[i] = { Base = home, Members = { {} } } end
		TW.Infantry = { ForBase = function() return squads end }
		TW.ActiveBases = function() return { home, foe } end
		TW.BasesHostile = function(a, b) return a ~= b end
		e.Posts = {}
		for i = 1, 4 do e.Posts[i] = { Owner = home, Pos = { x = i * 1000, y = 0 } } end
		local function Garrisons()
			local n, front = 0, true
			for _, squad in ipairs(squads) do
				local post = e.GarrisonFor(squad)
				if post then n, front = n + 1, front and post.Pos.x >= 3000 end
			end
			return n, front
		end
		local n, front = Garrisons()
		check(n == 2 and front, "expand: of six squads two hold posts, the posts nearest the enemy (" .. n .. ")")
		for i = 6, 3, -1 do squads[i].Members = {} end
		check(Garrisons() == 1, "expand: a worn side keeps one post manned and frees the rest")
		TW.Infantry, TW.ActiveBases, TW.BasesHostile, e.Posts = keep.Infantry, keep.ActiveBases, keep.Hostile, keep.Posts
	end
end
