-- Save files are untrusted (sv_persist.lua P.Clean, sv_brain.lua Brain.Load): random junk never throws, and only
-- well-formed records come through (finite in-world positions, bounded counts and strings).
return function(check, root)
	dofile(root .. "lua/pb/sv_persist.lua")
	local p = PB.Persist
	math.randomseed(99)
	local junk
	local atoms = { function() return math.random() * 1e6 - 5e5 end, function() return 0 / 0 end, function() return math.huge end,
		function() return "x" end, function() return string.rep("y", 100) end, function() return true end, function() return nil end }
	function junk(depth)
		if depth > 3 or math.random() < 0.35 then return atoms[math.random(#atoms)]() end
		local t, n = {}, math.random(0, 5)
		for i = 1, n do
			local k = math.random() < 0.5 and i or ({ "Bases", "Zones", "Pos", "Cfg", "Yaw", "Name", "Radius", "x", "y", "z", "ID", "Color" })[math.random(12)]
			t[k] = junk(depth + 1)
		end
		return t
	end
	local threw, bad = 0, 0
	for _ = 1, 3000 do
		local ok, out = pcall(p.Clean, junk(0))
		if not ok then threw = threw + 1 elseif out then
			for _, b in ipairs(out.Bases) do
				local q = b.Pos
				if not (q.x == q.x and math.abs(q.x) < 65536 and math.abs(q.y) < 65536 and math.abs(q.z) < 65536 and b.Yaw == b.Yaw) then bad = bad + 1 end
			end
			if #out.Bases > 32 or #out.Zones > 64 then bad = bad + 1 end
		end
	end
	check(threw == 0 and bad == 0, "saves: 3000 junk files never throw and never let a bad record through (" .. threw .. " threw, " .. bad .. " bad)")
	local good = p.Clean({ Bases = { { Pos = { x = 1, y = 2, z = 3 }, Yaw = 90, Cfg = { ID = "b1" } }, { Pos = { x = 0 / 0, y = 0, z = 0 } } },
		Zones = { { Pos = { x = 5, y = 5, z = 0 }, Name = "Alpha", Radius = 99999 }, { Pos = { x = math.huge, y = 0, z = 0 }, Name = "Bad" } } })
	check(#good.Bases == 1 and good.Bases[1].Cfg.ID == "b1" and #good.Zones == 1 and good.Zones[1].Radius == 4000,
		"saves: valid records are kept (radius clamped), NaN and infinite positions dropped")
	-- Brains: junk records are skipped, good ones load.
	local savedFile, savedJSON = file, util.JSONToTable
	local payload
	file = { Read = function() return "x" end }
	util.JSONToTable = function() return payload end
	payload = { a = 5, b = { c = "x", d = { e = 7, f = { Tries = "nan" }, g = { Tries = 4, Wins = 9 } } }, [7] = {} }
	local ok = pcall(PB.Brain.Load, "p")
	local g = PB.Brain.Store.b and PB.Brain.Store.b.d and PB.Brain.Store.b.d.g
	check(ok and g and g.Tries == 4 and g.Wins == 4 and PB.Brain.Store.b.d.f == nil, "saves: brain records load only when well-formed (wins capped at tries)")
	file, util.JSONToTable = savedFile, savedJSON
	PB.Brain.Store.b = nil
end
