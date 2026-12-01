-- Expansion (sv_expand.lua): resource sites cover the map, valuable ground first; posts go where a side safely holds a site.
return function(check, root)
	local saved = TW.Expand
	TW.Expand = nil
	dofile(root .. "lua/tw/sv_expand.lua")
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
	check(e.Choose(red, 100, {}, { 1, 2, 3 }, Owner, Enemy, Worth) == nil, "expand: no post without the supply to spare")
	check(e.Choose(red, 1000, { { Owner = red, Cell = 1 } }, { 1, 2, 3 }, Owner, Enemy, Worth) == nil, "expand: a site is built on once")
	local many = {}
	for k = 1, e.POSTS_MAX do many[k] = { Owner = red, Cell = 100 + k } end
	check(e.Choose(red, 1000, many, { 1 }, Owner, Enemy, Worth) == nil, "expand: a side holds at most POSTS_MAX posts")
	-- income and production
	e.Posts = { { Owner = red, Pos = "p1" }, { Owner = blue, Pos = "p2" }, { Owner = red, Pos = "p3" } }
	red.TWState = {}
	check(e.Income(red) == 2 * e.POST_INCOME and e.Income({}) == 0, "expand: each post pays its side")
	local order = { e.SpawnAt(red), e.SpawnAt(red), e.SpawnAt(red), e.SpawnAt(red) }
	check(order[1] == nil and order[2] == "p1" and order[3] == "p3" and order[4] == nil, "expand: squads come out of the HQ and each post in turn")
	e.Posts = {}
	TW.Expand = saved
end
