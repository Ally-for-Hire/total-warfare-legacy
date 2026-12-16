-- The ripple briefs as a list, for drawing: the base, then each requirement changed alone.
local R = dofile("dev/tools/vehsolve/ripple_briefs.lua")
local list = { R.base }
for _, change in ipairs(R.changes) do
	if change.name ~= "must cross rivers" then
		local brief = {}
		for k, v in pairs(R.base) do brief[k] = v end
		for k, v in pairs(change.set) do brief[k] = v end
		brief.name, brief.fights = change.name, "the base tank, with only this changed"
		list[#list + 1] = brief
	end
end
return list
