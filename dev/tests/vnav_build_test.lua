-- The vehicle-lane build in stages (owner STATE 155, review P1-9; sv_vnav.lua VN.Build): lattice bounds, floor flood,
-- node order, edges, pack. A characterization test: a small synthetic world (flat ground, a raised shelf a ramp-height
-- up, a pillar narrower hulls pass) must build exactly the lattice the single-function build made (Golden).
local GOLDEN = "178:4090:687796944" -- the single-function build on this world (178 floors at z 0 and 80); re-pinned for the 90 u class (STATE 852)
return function(check, root)
	if not TW.VNav or not TW.VNav.Build then dofile(root .. "lua/tw/sv_vnav.lua") end
	local vn = TW.VNav
	local savedNav, savedSave, savedFrom, savedTrust, savedTrace, savedSize, savedPC = TW.Nav, vn.Save, vn.FromArrays, vn.Trust, TestTrace, file.Size, util.PointContents
	local function GroundZ(x, y) return x > 400 and 80 or 0 end
	local function InPillar(x, y, r) return x + r > 200 and x - r < 260 and y + r > -30 and y - r < 30 end
	TestTrace = function(t, o)
		local s, e = t.start, t.endpos
		o.Hit, o.StartSolid, o.HitWorld, o.Fraction, o.Entity = false, false, false, 1, nil
		if t.mins then -- hull: blocked when the box at either end or the midpoint overlaps the pillar (64 u tall at z 0)
			local r = t.maxs.x
			for f = 0, 1, 0.5 do
				local x, y, z = s.x + (e.x - s.x) * f, s.y + (e.y - s.y) * f, s.z + (e.z - s.z) * f
				if z < 64 and InPillar(x, y, r) then o.Hit = true break end
			end
			return o
		end
		local g = GroundZ(s.x, s.y)
		if s.z > g and e.z <= g then
			o.Hit, o.HitWorld, o.Fraction = true, true, (s.z - g) / (s.z - e.z)
			o.HitPos, o.HitNormal = Vector(s.x, s.y, g), Vector(0, 0, 1)
		elseif s.z <= g then o.Hit, o.StartSolid, o.HitPos, o.HitNormal = true, true, Vector(s.x, s.y, g), Vector(0, 0, 1) end
		return o
	end
	util.PointContents = function() return 0 end
	file.Size = function() return 1234 end
	local pos = {}
	for x = -600, 1000, 200 do for y = -600, 600, 200 do pos[#pos + 1] = Vector(x, y, GroundZ(x, y)) end end
	TW.Nav = { Ready = true, Count = #pos, Pos = pos, InWorld = function() return true end }
	local built
	vn.Save = function(t) built = t end
	vn.FromArrays = function() end
	local co = coroutine.create(vn.Build)
	local ok, err
	for _ = 1, 100000 do
		ok, err = coroutine.resume(co)
		if not ok or coroutine.status(co) == "dead" then break end
	end
	local sig
	if built then
		local parts = { built.Step, built.X0, built.Y0, built.W, built.H, #built.Z, table.concat(built.Start, ","), table.concat(built.Z, ","), built.Cl, built.E, built.L }
		local s = table.concat(parts, "|")
		local hsh = 0
		for i = 1, #s do hsh = (hsh * 31 + s:byte(i)) % 2147483647 end
		sig = string.format("%d:%d:%d", #built.Z, #s, hsh)
	end
	check(ok and built, "vnav build: the staged build finishes on the synthetic world (" .. tostring(err) .. ")")
	if GOLDEN then check(sig == GOLDEN, "vnav build: the same lattice as the single-function build (" .. tostring(sig) .. ")")
	else print("vnav build signature: " .. tostring(sig)) end
	TW.Nav, vn.Save, vn.FromArrays, vn.Trust, TestTrace, file.Size, util.PointContents = savedNav, savedSave, savedFrom, savedTrust, savedTrace, savedSize, savedPC
end
