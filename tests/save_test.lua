-- Save files are untrusted (sv_persist.lua P.Clean, sv_brain.lua Brain.Load): random junk never throws, and only
-- well-formed records come through (finite in-world positions, bounded counts and strings).
return function(Check, Root)
	dofile(Root .. "lua/pb/sv_persist.lua")
	local P = PB.Persist
	math.randomseed(99)
	local Junk
	local Atoms = { function() return math.random() * 1e6 - 5e5 end, function() return 0 / 0 end, function() return math.huge end,
		function() return "x" end, function() return string.rep("y", 100) end, function() return true end, function() return nil end }
	function Junk(Depth)
		if Depth > 3 or math.random() < 0.35 then return Atoms[math.random(#Atoms)]() end
		local T, N = {}, math.random(0, 5)
		for I = 1, N do
			local K = math.random() < 0.5 and I or ({ "Bases", "Zones", "Pos", "Cfg", "Yaw", "Name", "Radius", "x", "y", "z", "ID", "Color" })[math.random(12)]
			T[K] = Junk(Depth + 1)
		end
		return T
	end
	local Threw, Bad = 0, 0
	for _ = 1, 3000 do
		local Ok, Out = pcall(P.Clean, Junk(0))
		if not Ok then Threw = Threw + 1 elseif Out then
			for _, B in ipairs(Out.Bases) do
				local Q = B.Pos
				if not (Q.x == Q.x and math.abs(Q.x) < 65536 and math.abs(Q.y) < 65536 and math.abs(Q.z) < 65536 and B.Yaw == B.Yaw) then Bad = Bad + 1 end
			end
			if #Out.Bases > 32 or #Out.Zones > 64 then Bad = Bad + 1 end
		end
	end
	Check(Threw == 0 and Bad == 0, "saves: 3000 junk files never throw and never let a bad record through (" .. Threw .. " threw, " .. Bad .. " bad)")
	local Good = P.Clean({ Bases = { { Pos = { x = 1, y = 2, z = 3 }, Yaw = 90, Cfg = { ID = "b1" } }, { Pos = { x = 0 / 0, y = 0, z = 0 } } },
		Zones = { { Pos = { x = 5, y = 5, z = 0 }, Name = "Alpha", Radius = 99999 }, { Pos = { x = math.huge, y = 0, z = 0 }, Name = "Bad" } } })
	Check(#Good.Bases == 1 and Good.Bases[1].Cfg.ID == "b1" and #Good.Zones == 1 and Good.Zones[1].Radius == 4000,
		"saves: valid records are kept (radius clamped), NaN and infinite positions dropped")
	-- Brains: junk records are skipped, good ones load.
	local SavedFile, SavedJSON = file, util.JSONToTable
	local Payload
	file = { Read = function() return "x" end }
	util.JSONToTable = function() return Payload end
	Payload = { a = 5, b = { c = "x", d = { e = 7, f = { Tries = "nan" }, g = { Tries = 4, Wins = 9 } } }, [7] = {} }
	local Ok = pcall(PB.Brain.Load, "p")
	local G = PB.Brain.Store.b and PB.Brain.Store.b.d and PB.Brain.Store.b.d.g
	Check(Ok and G and G.Tries == 4 and G.Wins == 4 and PB.Brain.Store.b.d.f == nil, "saves: brain records load only when well-formed (wins capped at tries)")
	file, util.JSONToTable = SavedFile, SavedJSON
	PB.Brain.Store.b = nil
end
