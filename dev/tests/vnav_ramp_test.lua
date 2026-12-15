-- Vehicle lanes on slopes (sv_vnav.lua): a level clearance box 28 u up hit the ramp under its own uphill edge, so any
-- ramp steeper than 28 / half-width was closed to that hull (gm_genesis: the tunnel down took only the narrowest class).
-- A ramp must pass wide hulls; a ledge of the same total height must stay closed to them.
return function(check, root)
	if not TW.VNav or not TW.VNav.Build then dofile(root .. "lua/tw/sv_vnav.lua") end
	local vn = TW.VNav
	local savedNav, savedSave, savedFrom, savedTrust, savedTrace, savedSize, savedPC = TW.Nav, vn.Save, vn.FromArrays, vn.Trust, TestTrace, file.Size, util.PointContents
	local heightValue -- ground height at x (the world does not vary in y)
	local function Highest(x, r) -- highest ground under a box reaching r either side, and where
		local best, at = heightValue(x - r), x - r
		for sx = x - r, x + r, 8 do if heightValue(sx) > best then best, at = heightValue(sx), sx end end
		if heightValue(x + r) > best then best, at = heightValue(x + r), x + r end
		return best, at
	end
	local function Normal(x)
		local g = (heightValue(x + 1) - heightValue(x - 1)) / 2
		if math.abs(g) > 2 then g = 0 end -- a ledge's face: its top is flat
		local len = math.sqrt(g * g + 1)
		return Vector(-g / len, 0, 1 / len)
	end
	TestTrace = function(t, o)
		local s, e = t.start, t.endpos
		o.Hit, o.StartSolid, o.HitWorld, o.Fraction, o.Entity, o.HitPos, o.HitNormal = false, false, false, 1, nil, e, nil
		if t.mins then
			local r = t.maxs.x
			for i = 0, 20 do
				local f = i / 20
				local x, z = s.x + (e.x - s.x) * f, s.z + (e.z - s.z) * f
				local top, at = Highest(x, r)
				if z < top - 0.01 then
					o.Hit, o.StartSolid, o.Fraction = true, i == 0, f
					o.HitPos, o.HitNormal = Vector(x, s.y, top), Normal(at)
					break
				end
			end
			return o
		end
		local g = heightValue(s.x)
		if s.z > g and e.z <= g then
			o.Hit, o.HitWorld, o.HitPos, o.HitNormal = true, true, Vector(s.x, s.y, g), Normal(s.x)
		elseif s.z <= g then o.Hit, o.StartSolid, o.HitPos, o.HitNormal = true, true, Vector(s.x, s.y, g), Vector(0, 0, 1) end
		return o
	end
	util.PointContents = function() return 0 end
	file.Size = function() return 1234 end

	--- Builds the world and answers whether hull class Need can get from x = -600 to x = 1800 over linked floors.
	local function Crosses(height, need)
		heightValue = height
		local pos = {}
		for x = -800, 2000, 200 do for y = -400, 400, 200 do pos[#pos + 1] = Vector(x, y, height(x)) end end
		TW.Nav = { Ready = true, Count = #pos, Pos = pos, InWorld = function(p) return p.x > -1200 and p.x < 2400 and math.abs(p.y) < 800 end }
		local built
		vn.Save = function(t) built = t end
		vn.FromArrays = function() end
		local co = coroutine.create(vn.Build)
		for _ = 1, 100000 do
			local ok, err = coroutine.resume(co)
			assert(ok, err)
			if coroutine.status(co) == "dead" then break end
		end
		savedFrom(built)
		local from, to = vn.Nearest(Vector(-600, 0, height(-600)), need), vn.Nearest(Vector(1800, 0, height(1800)), need)
		return from ~= nil and to ~= nil and vn.Search(from, to, need) ~= nil
	end

	local savedState = {}
	for _, k in ipairs({ "Step", "X0", "Y0", "W", "H", "Start", "Z", "Cl", "E", "L", "Col", "N", "Off", "Built", "Layout", "Ready", "RoomyCache", "Gen" }) do savedState[k] = vn[k] end
	local function Ramp(x) return x < 0 and 0 or (x > 1200 and 396 or x * 0.33) end
	local function Ledge(x) return x < 600 and 0 or 60 end
	check(Crosses(Ramp, 2), "vnav ramp: an 18 degree ramp is a lane for the 90 u class")
	check(Crosses(Ramp, 4), "vnav ramp: an 18 degree ramp is a lane for a tank (168 u class)")
	check(not Crosses(Ledge, 2), "vnav ramp: a 60 u ledge stays closed to the 90 u class")
	-- gm_genesis's deep caves: a 40 degree dirt face was a lane and tanks slid back down it for minutes.
	local function Cliff(x) return x < 0 and 0 or (x > 480 and 400 or x * 0.833) end
	check(not Crosses(Cliff, 2), "vnav ramp: a 40 degree face is not a lane")
	-- gm_genesis: a howitzer drove into its own side's barriers. No leg may cross a standing solid (a flat avoid circle),
	-- measured from where the hull is, not from the nearest lane square beside it.
	Crosses(function() return 0 end, 2)
	local cells = vn.Search(vn.Nearest(Vector(-600, 0, 0), 2), vn.Nearest(Vector(1800, 0, 0), 2), 2)
	local from, wall = Vector(-600, 300, 0), { { Vector(-400, 200, 0), 70 * 70, 40, true } }
	check(vn.Crosses(from.x, from.y, 600, 0, wall) and not vn.Crosses(-600, 0, 600, 0, wall), "vnav walls: a leg through a standing wall is seen")
	check(not vn.Crosses(from.x, from.y, 600, 0, { { Vector(-400, 200, 0), 70 * 70, 40 } }), "vnav walls: a danger area is not a wall")
	local first = vn.Smooth(cells, 2, nil, wall, from)[1]
	check(not vn.Crosses(from.x, from.y, first.x, first.y, wall), "vnav walls: the first leg from the hull goes round the wall beside it " .. tostring(first.x) .. "," .. tostring(first.y) .. " of " .. #cells)
	check(TW.Fort.COVER_AVOID_W >= 40, "vnav walls: driving through a barrier costs far more than the way round it")
	for k, v in pairs(savedState) do vn[k] = v end
	TW.Nav, vn.Save, vn.FromArrays, vn.Trust, TestTrace, file.Size, util.PointContents = savedNav, savedSave, savedFrom, savedTrust, savedTrace, savedSize, savedPC
end
