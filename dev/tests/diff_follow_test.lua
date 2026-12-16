-- no difficulty scaling. Every base's crews fight with the same, best skill, whatever its saved level.
-- And one way to build a base's TWState.
return function(check, root)
	local meta = TW.Units.Meta
	local best = TW.Skill
	check(best and best.Flank and best.Weakspot and best.HullDown and best.Angling and best.Reaction <= 0.3, "skill: the one standard is the best the AI has")
	for _, level in ipairs({ 1, 4 }) do
		local base = { Valid = true, GetDifficulty = function() return level end }
		local u = setmetatable({ Base = base }, { __index = meta })
		u:FollowBase()
		check(TW.DiffOf(base) == best and u.Diff == best, "skill: a base saved at level " .. level .. " fights like every other")
	end
	local src = io.open(root .. "lua/tw/sv_unit.lua"):read("*a")
	check(src:match("function Unit:SlowRefresh%(now%).-self:FollowBase%(%)") ~= nil, "skill: the slow step sets it")
	local init = io.open(root .. "lua/entities/tw_base/init.lua"):read("*a")
	local _, literals = init:gsub("Roster = {}, Units = {}", "")
	check(literals == 1 and not init:find("Saving", 1, true), "skill: TWState is built in one place, without Saving (" .. literals .. ")")
end
