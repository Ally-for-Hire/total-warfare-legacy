-- Spawn spots vehicles cannot leave (owner, bigcity: generation after generation spawned in the same walled-in spots
-- before TW gave up). A vehicle that has wanted to move for 45 s and is still near its spawn reports the spot bad at
-- once (Unit:SpawnEscape), and a spot with that evidence is shunned (Adapt Shunned): the spot search then looks
-- further out instead of offering it again among only five candidates.
return function(check, root)
	local meta = TW.Units.Meta
	local function U()
		local u = setmetatable({ Pos = Vector(0, 0, 0), SpawnPos = Vector(0, 0, 0), WantsMove = true, Spots = {} }, { __index = meta })
		u.ReportSpot = function(self, o) if not self.SpotDone then self.SpotDone = true self.Spots[#self.Spots + 1] = o end end
		return u
	end
	local trapped = U()
	local at
	for t = 1, 90 do
		trapped:SpawnEscape(t)
		if not at and #trapped.Spots > 0 then at = t end
	end
	check(trapped.Spots[1] == 0 and at and at <= 50, "spawn escape: a vehicle that wants to move but stays at its spawn reports the spot bad (at " .. tostring(at) .. " s)")

	local parked = U()
	parked.WantsMove = false
	for t = 1, 120 do parked:SpawnEscape(t) end
	check(#parked.Spots == 0, "spawn escape: a vehicle parked on purpose near its spawn says nothing about the spot")

	local away = U()
	for t = 1, 20 do away.Pos = Vector(t * 100, 0, 0) away:SpawnEscape(t) end
	check(away.Spots[1] == 1, "spawn escape: one that drove away reports the spot good")
	local wet = U()
	wet.InWater = true
	for t = 1, 20 do wet.Pos = Vector(t * 100, 0, 0) wet:SpawnEscape(t) end
	check(#wet.Spots == 0, "spawn escape: 1500 u away in a lake is not a good spot (STATE 228)")
	wet.InWater = false
	wet:SpawnEscape(21)
	check(wet.Spots[1] == 1, "spawn escape: the same vehicle back on dry ground reports it good")

	local s = TW.Adapt.New({ Name = "spot test" })
	check(not s:Shunned("c", "a", 0.9, 0.5), "shunned: a spot with no evidence is not shunned")
	s:Report("c", "a", 0, "unit:1")
	s:Report("c", "a", 0, "unit:2")
	check(s:Shunned("c", "a", 0.9, 0.5), "shunned: a high-prior spot that trapped two vehicles is shunned")
	s:Report("c", "b", 0, "unit:3")
	s:Report("c", "b", 1, "unit:4")
	check(not s:Shunned("c", "b", 0.9, 0.5), "shunned: a spot that also worked is not")

	-- Hot reload: selectors kept across a reload of sv_adapt.lua get the methods the new load adds.
	local kept = TW.Adapt.New({ Name = "kept" })
	local savedShunned = TW.Adapt.Meta.Shunned
	TW.Adapt.Meta.Shunned = nil -- an older load without it
	dofile(root .. "lua/tw/sv_adapt.lua")
	check(kept.Shunned ~= nil, "adapt reload: a selector made before the reload has the methods added by it")
	TW.Adapt.Meta.Shunned = TW.Adapt.Meta.Shunned or savedShunned
end
