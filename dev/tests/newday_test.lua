-- A war with hand-placed bases can be won (sv_campaign.lua): every active side counts, and the new day puts hand-placed
-- bases back as they were instead of deleting the player's setup.
return function(check, root)
	local savedTW, savedCreate, savedSimple = TW, timer.Create, timer.Simple
	local later = {}
	timer.Create, timer.Simple = function() end, function(_, fn) later[#later + 1] = fn end
	TW = { Print = function() end }
	dofile(root .. "lua/tw/sv_campaign.lua")
	local camp = TW.Campaign
	TW.BasesHostile = function(a, b) return a ~= b and not (a.Ally and a.Ally == b.Ally) end
	local function Base(name, made, active, ally)
		local base = { Ally = ally, GetWarMade = function() return made end, GetBaseActive = function() return active ~= false end,
			GetFactionName = function() return name end, GetPos = function() return name .. " pos" end,
			GetAngles = function() return { y = 90 } end, GetConfig = function() return { ID = name } end }
		base.Remove = function() base.Gone = true end
		return base
	end
	local a, b = Base("A", false), Base("B", false)
	check(camp.Counted ~= nil and #camp.Counted({ a, b }) == 2, "new day: two hand-placed sides are a war that can be won")
	check(camp.Counted ~= nil and #camp.Counted({ a }) == 0 and #camp.Counted({ a, Base("C", false, false) }) == 0, "new day: a lone or switched-off side is not")
	check(camp.Counted ~= nil and #camp.Counted({ Base("D", true, true, 1), Base("E", true, true, 1) }) == 0, "new day: allies have nobody to beat")

	local live, restored, ended, started = { a, b }, {}, 0, nil
	TW.ActiveBases = function() return live end
	TW.Persist = { Restore = function(rec) restored[#restored + 1] = rec end }
	TW.War = { End = function() ended = ended + 1 end, Start = function(_, args) started = args end }
	local host = { IsValid = function() return true end }
	if camp.NewDay then camp.NewDay(host) end
	check(a.Gone and b.Gone and #restored == 0, "new day: the old hand-placed bases go first")
	for _, fn in ipairs(later) do fn() end
	check(#restored == 2 and restored[1].Cfg.ID == "A" and restored[1].Yaw == 90 and restored[2].Pos == "B pos", "new day: each comes back where it stood, as it was")
	check(ended == 0 and started == nil, "new day: a hand-placed war starts no extra armies")

	later, restored = {}, {}
	local w = Base("W", true)
	live = { w, Base("H", false) }
	if camp.NewDay then camp.NewDay(host) end
	for _, fn in ipairs(later) do fn() end
	check(ended == 1 and #restored == 1 and started and started.sides == 2 and not w.Gone, "new day: a war made by Start war ends and starts again as before")
	TW, timer.Create, timer.Simple = savedTW, savedCreate, savedSimple
end
