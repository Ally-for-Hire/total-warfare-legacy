-- A vehicle fights at its base's difficulty now, not at a copy taken when it spawned (review P1-6, owner STATE 154): the
-- automatic difficulty (sv_war.lua) changes a base mid-war, and vehicles already in the field kept the old aim error,
-- reaction and retreat rules until they died. And one way to build a base's PBState (it was written three times, one
-- with a Saving counter nothing read).
return function(check, root)
	local meta = PB.Units.Meta
	check(PB.DiffOf and meta.FollowBase, "diff: PB.DiffOf and Unit:FollowBase exist")
	if not (PB.DiffOf and meta.FollowBase) then return end
	local level = 2
	local base = { Valid = true, GetDifficulty = function() return level end }
	check(PB.DiffOf(base) == PB.Difficulty[2], "diff: a base's difficulty entry")
	level = 9
	check(PB.DiffOf(base) == PB.Difficulty[4], "diff: clamped to the table")
	level = 2
	local u = setmetatable({ Base = base, Diff = PB.DiffOf(base) }, { __index = meta })
	level = 4
	u:FollowBase()
	check(u.Diff == PB.Difficulty[4], "diff: a vehicle follows its base's new difficulty")
	u.Base = NULL
	u:FollowBase()
	check(u.Diff == PB.Difficulty[4], "diff: and keeps the last one when its base is gone")
	local src = io.open(root .. "lua/pb/sv_unit.lua"):read("*a")
	check(src:match("function Unit:SlowRefresh%(now%).-self:FollowBase%(%)") ~= nil, "diff: the slow step follows the base")
	local init = io.open(root .. "lua/entities/pb_base/init.lua"):read("*a")
	local _, literals = init:gsub("Roster = {}, Units = {}", "")
	check(literals == 1 and not init:find("Saving", 1, true), "diff: PBState is built in one place, without Saving (" .. literals .. ")")
end
