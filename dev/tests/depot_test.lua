-- Forward depots (sv_resupply.lua, sv_expand.lua): a post answers like a held region, serves while stocked and quiet,
-- and each vehicle served spends its stock. (GMod's IsValid calls the object's IsValid; the test stub does not, so it is called directly.)
return function(check, root)
	local savedR, savedE, savedS = TW.Resupply, TW.Expand, TW.Sectors
	TW.Resupply, TW.Expand = nil, nil
	dofile(root .. "lua/tw/sv_expand.lua")
	dofile(root .. "lua/tw/sv_resupply.lua")
	local r, e = TW.Resupply, TW.Expand

	local red = { Valid = true }
	local enemyOn = 0
	TW.Sectors = { N = 1, EnemyAround = function() return enemyOn end }
	local post = setmetatable({ Owner = red, Cell = 1, Pos = { x = 0, y = 0, z = 0 }, Stock = 100 }, e.PostMeta)
	e.Posts = { post }
	check(post:IsValid() and post:GetOwnerBase() == red and post:GetPos() == post.Pos and post:GetRadius() == e.POST_R and not post:GetContested(),
		"depot: a standing post answers like a held region (valid, owner, where, how far)")
	e.Posts = {}
	check(not post:IsValid(), "depot: a fallen post is no longer a depot")
	e.Posts = { post }

	check(r.IsPost(post) and not r.IsPost(nil) and not r.IsPost(red), "depot: a post is told apart from a region or a base")
	check(r.PostServes(post), "depot: a stocked, quiet post serves")
	enemyOn = 1
	check(not r.PostServes(post), "depot: not while enemies stand on its cell")
	enemyOn = 0
	r.Charge(post)
	check(post.Stock == 100 - r.POST_COST, "depot: each vehicle served spends the post's stock")
	post.Stock = r.POST_COST - 1
	check(not r.PostServes(post), "depot: a post out of stock rearms nobody")
	r.Charge(red)
	check(red.Stock == nil, "depot: the HQ and regions are not charged")

	local function read(path) local f = io.open(root .. path, "r") local s = f:read("*a") f:close() return s end
	check(read("lua/tw/sv_unit.lua"):find("local dry = supply.IsPost(depot) and not supply.PostServes(depot)", 1, true) ~= nil,
		"depot: a unit retreating to a post that ran dry turns for home")
	TW.Resupply, TW.Expand, TW.Sectors = savedR or TW.Resupply, savedE or TW.Expand, savedS
end
