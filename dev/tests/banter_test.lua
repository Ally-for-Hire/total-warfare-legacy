-- General banter (lua/pb/sv_banter.lua): every line is filled, never repeats back to back, is rate-limited, and is
-- raised by the general's real decisions (sv_general.lua G:Tell).
return function(check, root)
	local savedCV = CreateConVar
	CreateConVar = function(_, def) return { GetBool = function() return def ~= "0" end, GetFloat = function() return tonumber(def) end } end
	dofile(root .. "lua/pb/sv_banter.lua")
	CreateConVar = savedCV
	local b = PB.Banter

	local kinds, filled = 0, true
	for kind, lines in pairs(b.LINES) do
		kinds = kinds + 1
		for _, l in ipairs(lines) do
			local f = b.Fill(l, "Azure Legion", "Crimson Guard", "Alpha")
			if f:find("{", 1, true) or not f:find("Alpha", 1, true) then filled = false end
		end
		check(b.REPLIES[kind] and #b.REPLIES[kind] > 0, "banter: intent '" .. kind .. "' has a rival reply")
		for _, l in ipairs(b.REPLIES[kind] or {}) do
			if b.Fill(l, "A", "B", "Z"):find("{", 1, true) then filled = false end
		end
	end
	check(kinds == 9 and filled, "banter: all 9 intents have lines, every placeholder fills and every line names the zone")

	local same = b.Pick(b.LINES, "took", nil, function() return 1 end)
	check(b.Pick(b.LINES, "took", same, function() return 1 end) ~= same, "banter: a speaker never repeats the same line back to back")

	b.LastAny = nil
	local me, other = {}, {}
	check(b.MayTalk(me, "objective", 100, 20) == true, "banter: a general may talk")
	check(b.MayTalk(other, "objective", 103, 20) == false, "banter: nobody talks within 6 s of the last line")
	check(b.MayTalk(me, "objective", 110, 20) == false, "banter: the same general waits its gap for a routine intent")
	check(b.MayTalk(me, "took", 110, 20) == true, "banter: an important intent (took) speaks after 8 s")

	-- The general raises its decisions as intents; a hunt raises "hunt" once, naming what is hunted.
	local said = {}
	local g = PB.General.New({ Intent = function(kind, zone) said[#said + 1] = kind .. ":" .. tostring(zone) end })
	g:Tell("objective", { Name = "Bravo" })
	g:Tell("objective", { Name = "hunt arty", Hunt = true, EnemyCls = { arty = 300 } })
	g:Tell("assault", { Name = "hunt arty", Hunt = true, EnemyCls = { arty = 300 } })
	check(#said == 2 and said[1] == "objective:Bravo" and said[2] == "hunt:your artillery",
		"banter: the general tells its objective, and a hunt once by what it hunts")
	local old = setmetatable({}, getmetatable(g))
	old:Tell("took", { Name = "C" }) -- a general made before banter existed: no Intent field, no error
	check(true, "banter: an older general without an intent callback stays silent")

	-- A forward rearm (sv_resupply.lua R.Rearmed) is a true signal too: that zone now feeds the speaker's army.
	if not PB.Resupply then dofile(root .. "lua/pb/sv_resupply.lua") end
	local savedIntent, heard = b.Intent, nil
	b.Intent = function(base, kind, zone) heard = kind .. ":" .. tostring(zone) end
	local base = { IsValid = function() return true end }
	PB.Resupply.Rearmed({ Base = base }, { IsValid = function() return true end, GetZoneName = function() return "Echo" end })
	check(heard == "rearm:Echo", "banter: a unit rearmed at a held zone says so, naming the zone")
	heard = nil
	PB.Resupply.Rearmed({ Base = base }, nil)
	check(heard == nil, "banter: a rearm at home is routine and says nothing")
	b.Intent = savedIntent
end
