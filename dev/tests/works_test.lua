-- Works (sv_works.lua): one registry of what sides build. It owns the war map's TW_Fort flag, tells TW_WorkBuilt and
-- TW_WorkLost, and is the one way a blast wrecks works, each kind as its builder says.
return function(check, root)
	dofile(root .. "lua/tw/sv_works.lua")
	local w = TW.Works
	local savedKinds = w.Kinds
	w.List, w.ByEnt, w.Kinds = {}, {}, {}

	local function Ent(x)
		local ent = { Valid = true, Flag = nil }
		function ent:GetPos() return Vector(x, 0, 0) end
		function ent:SetNW2Bool(name, on) if name == "TW_Fort" then self.Flag = on end end
		return ent
	end
	local built, lost = {}, {}
	hook.Add("TW_WorkBuilt", "works_test", function(work) built[#built + 1] = work end)
	hook.Add("TW_WorkLost", "works_test", function(work, why) lost[#lost + 1] = { Work = work, Why = why } end)
	local red, site = { Name = "red" }, { Name = "site" }

	check(w.Add("tower", Ent(0), site, red) == nil and w.Add("cover", nil, site, red) == nil and w.Add("cover", { Valid = false }, site, red) == nil,
		"works: an unknown kind or a missing entity is refused")
	local wall, mount, gun = Ent(50), Ent(10), Ent(0)
	local cover = w.Add("cover", wall, site, red)
	check(cover and cover.Kind == "cover" and cover.Site == site and cover.Owner == red and wall.Flag == true and #built == 1 and built[1] == cover,
		"works: a work is registered, flagged for the war map and told as built")
	check(w.Add("cover", wall, site, red) == cover and #w.List == 1 and #built == 1, "works: an entity is registered once")
	local mine = w.Add("mine", Ent(20), site, red)
	check(mine and mine.Ent.Flag == nil, "works: a mine is registered but not flagged (hidden from the war map)")
	local nest = w.Add("nest", gun, site, red, { mount })
	check(gun.Flag == true and mount.Flag == true, "works: a nest's mount shares its flag")
	local farWall = w.Add("cover", Ent(900), site, red)
	local post = w.Add("post", Ent(5), site, red)
	check(post and post.Ent.Flag == nil, "works: a post is registered but its cache carries no fort flag: it is the post itself, placed by the expansion, not a piece of a fort")

	local near = w.Near(Vector(0, 0, 0), 100)
	check(#near == 4 and near[1] == cover, "works: Near finds every work within reach, oldest first")
	local nearCover = w.Near(Vector(0, 0, 0), 100, "cover")
	check(#nearCover == 1 and nearCover[1] == cover, "works: Near can ask for one kind")

	local wrecked = {}
	w.Kind("cover", { Radius = 160, Wreck = function(work, from) wrecked[#wrecked + 1] = { Work = work, From = from } end })
	w.Kind("nest", { Radius = 30, Wreck = function(work) wrecked[#wrecked + 1] = { Work = work } end })
	w.Kind("tower", { Radius = 999, Wreck = function() error("unknown kinds are never registered") end })
	local hits = w.Wreck(Vector(0, 0, 0))
	check(hits == 2 and wrecked[1].Work == cover and wrecked[1].From.x == 0 and wrecked[2].Work == nest,
		"works: a blast wrecks each kind within that kind's own reach")
	check(w.ByEnt[wall] == nil and wall.Flag == false and gun.Flag == false and mount.Flag == false, "works: a wrecked work leaves the registry and its flags go")
	check(#lost == 2 and lost[1].Why == "wrecked" and lost[2].Why == "wrecked", "works: a wrecked work is told as lost, wrecked")
	check(w.ByEnt[mine.Ent] == mine and w.ByEnt[post.Ent] == post and w.ByEnt[farWall.Ent] == farWall,
		"works: mines and posts (no wreck from their builders) and works out of reach stand")
	check(w.Wreck(Vector(0, 0, 0), 1000) == 1 and wrecked[3].Work == farWall, "works: a given radius reaches further than a kind's own")

	check(w.Lose(post.Ent, "retired") == post and lost[#lost].Why == "retired" and post.Ent.Flag == false, "works: a builder can take its work down by its entity")
	local count = #lost
	check(w.Lose(post.Ent, "retired") == nil and w.Lose(post, "retired") == nil and #lost == count, "works: a work is lost once")
	check(w.Lose(Ent(0)) == nil and w.Lose(nil) == nil, "works: losing what was never registered does nothing")

	mine.Ent.Valid = false
	w.Prune()
	check(w.ByEnt[mine.Ent] == nil and lost[#lost].Why == "gone" and #w.List == 0, "works: a work whose entity vanished is pruned as gone")
	local brief = w.Add("cover", Ent(0), site, red)
	hook.Run("EntityRemoved", brief.Ent)
	check(w.ByEnt[brief.Ent] == nil and lost[#lost].Why == "gone", "works: a removed entity's work goes with it")

	local src = io.open(root .. "lua/tw/sv_works.lua", "rb"):read("*a")
	check(not src:find("timer%.%a+%(") , "works: the registry has no timer")

	hook.Remove("TW_WorkBuilt", "works_test")
	hook.Remove("TW_WorkLost", "works_test")
	w.List, w.ByEnt, w.Kinds = {}, {}, savedKinds
end
