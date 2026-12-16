-- Contact probing: a side that has known no enemy for Inf.PROBE_BLIND s sends its raiders toward the nearest hostile
-- base, so two sides growing apart on a small or broken map still meet.
return function(check, root)
	local inf = TW.Infantry
	check(type(inf.Blind) == "function" and type(inf.ProbeTarget) == "function", "probe: Inf.Blind and Inf.ProbeTarget exist")
	if type(inf.Blind) ~= "function" or type(inf.ProbeTarget) ~= "function" then return end

	local state = {}
	check(inf.Blind(state, false, 100) == false, "probe: not blind the moment contact is lost")
	check(inf.Blind(state, false, 100 + inf.PROBE_BLIND - 1) == false, "probe: not blind just under the limit")
	check(inf.Blind(state, false, 100 + inf.PROBE_BLIND) == true, "probe: blind after PROBE_BLIND s without a known enemy")
	check(inf.Blind(state, true, 200) == false and state.BlindSince == nil, "probe: any known enemy resets the clock")
	check(inf.Blind(state, false, 201) == false, "probe: the clock restarts after contact")

	local function Base(name, x, team)
		return { Name = name, Team = team, Valid = true, IsValid = function() return true end,
			GetPos = function() return Vector(x, 0, 0) end }
	end
	local me, ally, far, near = Base("me", 0, 1), Base("ally", 100, 1), Base("far", 9000, 2), Base("near", 4000, 2)
	local function Hostile(a, b) return a.Team ~= b.Team end
	local pos = Vector(0, 0, 0)
	check(inf.ProbeTarget(me, pos, { me, ally, far, near }, Hostile) == near, "probe: the nearest hostile base, never an ally or itself")
	check(inf.ProbeTarget(me, pos, { me, ally }, Hostile) == nil, "probe: no hostile base, no target")

	local nav = TW.Nav
	TW.Nav = { Ready = true, Comp = { 1, 2 }, Nearest = function(p) return p.x == 4000 and 2 or 1 end } -- near is on another level
	check(inf.ProbeTarget(me, pos, { me, near, far }, Hostile) == far, "probe: a base with no walking route is passed over")
	TW.Nav = nav
	local squads = inf.Squads
	local side, man = Base("side", 0, 1), { IsValid = function() return true end }
	inf.Squads = { { Base = side, Members = { man } } }
	check(inf.InContact(side) == false, "probe: nobody with an enemy in front of him is no contact")
	man.Enemy = { IsValid = function() return true end }
	check(inf.InContact(side) == true, "probe: one soldier fighting is contact for the side")
	inf.Squads = squads

	local savedWatched, savedCorpses, seen = TW.SoldierWatched, inf.Corpses, true
	TW.SoldierWatched = function() return seen end
	local rag = { TW_DiedAt = 0, Gone = false, GetPos = function() return Vector(0, 0, 0) end }
	rag.IsValid = function() return not rag.Gone end
	rag.Remove = function() rag.Gone, rag.Valid = true, false end
	inf.Corpses = { rag }
	inf.SweepCorpses(100)
	check(not rag.Gone, "corpses: an old body stays while someone can see it")
	seen = false
	inf.SweepCorpses(101)
	check(rag.Gone and #inf.Corpses == 0, "corpses: it goes once nobody can")
	TW.SoldierWatched, inf.Corpses = savedWatched, savedCorpses

	local f = io.open(root .. "lua/tw/sv_infantry.lua", "rb")
	local src = f:read("*a") f:close()
	check(src:find("Inf.Blind(base.TWState", 1, true) ~= nil and src:find("Probe = target", 1, true) ~= nil,
		"probe: blind raiders are sent toward the target in Inf.Guerrilla")
end
