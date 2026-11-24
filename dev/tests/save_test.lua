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
	-- Zones: a file naming one zone twice restores it once.
	local dup = p.Clean({ Zones = { { Pos = { x = 1, y = 1, z = 0 }, Name = "Alpha" }, { Pos = { x = 9, y = 9, z = 0 }, Name = "Alpha" }, { Pos = { x = 2, y = 2, z = 0 }, Name = "Bravo" } } })
	check(#dup.Zones == 2 and dup.Zones[1].Pos.x == 1 and dup.Zones[2].Name == "Bravo", "saves: a zone named twice in the file is restored once")
	-- A saved base with no colour keeps the base's own default (it used to be painted black), and the colour goes to
	-- ApplyConfig as saved: that is where every field is typed and bounded.
	local src = io.open(root .. "lua/pb/sv_persist.lua", "rb"):read("*a")
	check(not src:find("TVec(cfg.Color", 1, true), "saves: the loader does not rebuild a base's colour itself")
	-- An unreadable save is moved aside once: an older .bad file is replaced, so the rename cannot fail and leave the
	-- bad save to be read again at every map load.
	do
		local savedFile, savedJSON, savedGame, savedPrint, ops = file, util.JSONToTable, game, print, {}
		file = { Read = function() return "not json" end, Delete = function(f) ops[#ops + 1] = "delete " .. f end,
			Rename = function(a, b) ops[#ops + 1] = "rename " .. a .. " " .. b return true end }
		util.JSONToTable = function() return nil end
		game = setmetatable({ GetMap = function() return "gm_test" end }, { __index = savedGame })
		print = function() end
		local okL = pcall(p.Load)
		print = savedPrint
		check(okL and ops[1] == "delete pb_bases/maps/gm_test.json.bad" and ops[2] == "rename pb_bases/maps/gm_test.json pb_bases/maps/gm_test.json.bad",
			"saves: quarantine replaces an older .bad file (" .. table.concat(ops, "; ") .. ")")
		file, util.JSONToTable, game = savedFile, savedJSON, savedGame
	end
	-- The vehicle library (data/pb_bases/vehicles.json) is read at boot and every entry is used by code that expects a
	-- table of plain fields: junk never throws and never comes through, a real entry comes through whole.
	local packs, roots = PB.Packs, { "pb_vehicles", "advdupe2" }
	threw, bad = 0, 0
	for _ = 1, 2000 do
		local ok, out = pcall(packs.CleanLibrary, junk(0), roots)
		if not ok or type(out) ~= "table" then threw = threw + 1 else
			for id, e in pairs(out) do
				if type(id) ~= "string" or type(e) ~= "table" or e.ID ~= id or type(e.File) ~= "string" or (e.Root ~= "DATA" and e.Root ~= "GAME") then bad = bad + 1 end
			end
		end
	end
	check(threw == 0 and bad == 0, "library: 2000 junk files never throw and never let a malformed entry through (" .. threw .. " threw, " .. bad .. " bad)")
	local real = { ID = "acf:norinco_ground/ifv10030", File = "data_static/acf_public_dupes/norinco_ground/ifv10030.txt", Root = "GAME", Bundled = true,
		Enabled = false, Role = "IFV", CostOverride = 120, Name = "IFV", MetaCost = 311.5, Profile = { Cost = 300.25, Crew = 3, AutoType = "IFV", Deep = { x = 1 } },
		Junk = function() end, Bad = 0 / 0 }
	local lib = packs.CleanLibrary({
		["acf:norinco_ground/ifv10030"] = real,
		["advdupe2/mine.txt"] = { File = "advdupe2/mine.txt", Root = "DATA", Enabled = true },
		["pb_vehicles/enlisted/1_1.txt"] = { File = "pb_vehicles/enlisted/1_1.txt", Root = "DATA", EnlistedSID = "1" },
		sneaky = { File = "cfg/server.cfg", Root = "GAME" }, other = { File = "ulx/bans.txt", Root = "DATA" }, up = { File = "advdupe2/../x.txt", Root = "DATA" },
		mod = { File = "data_static/a.txt", Root = "MOD" }, num = 5, str = "x", [7] = { File = "advdupe2/a.txt", Root = "DATA" },
	}, roots)
	local e = lib["acf:norinco_ground/ifv10030"]
	check(e and e.Enabled == false and e.Role == "IFV" and e.CostOverride == 120 and e.MetaCost == 311.5 and e.Profile.Cost == 300.25 and e.Profile.Crew == 3
		and e.Profile.AutoType == "IFV" and e.Profile.Deep == nil and e.Junk == nil and e.Bad == nil, "library: a real entry keeps its fields and its profile; functions, NaN and deeper tables go")
	check(lib["advdupe2/mine.txt"] and lib["pb_vehicles/enlisted/1_1.txt"] and lib["pb_vehicles/enlisted/1_1.txt"].EnlistedSID == "1", "library: a custom dupe and an enlisted design are kept")
	local n = 0
	for _ in pairs(lib) do n = n + 1 end
	check(n == 3 and not lib.sneaky and not lib.other and not lib.up and not lib.mod, "library: an entry pointing outside the dupe folders or ACF's packs is dropped (" .. n .. " kept)")
	check(io.open(root .. "lua/pb/sv_vehicles.lua", "rb"):read("*a"):find("PB.Packs.CleanLibrary(", 1, true) ~= nil, "library: the loader cleans what it reads")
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
