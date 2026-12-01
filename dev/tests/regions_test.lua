-- Regions (sv_regions.lua): blocks of sector cells a general fights over, held by the side holding over half their
-- worth, contested while sides meet in them, swept cell by cell (AimFor).
return function(check, root)
	local saved = { AB = PB.ActiveBases, Net = net }
	net = nil
	dofile(root .. "lua/pb/sv_sectors.lua")
	dofile(root .. "lua/pb/sv_regions.lua")
	local sectors, regions = PB.Sectors, PB.Regions
	PB.ActiveBases = function() return {} end
	-- 6 x 6 cells of 1500 u, two nodes each: 2 x 2 regions of 3 x 3 cells. Cell (1, 1) holds an objective.
	local nodes = {}
	for gx = 0, 5 do
		for gy = 0, 5 do
			nodes[#nodes + 1] = Vector(gx * 1500 + 600, gy * 1500 + 600, 0)
			nodes[#nodes + 1] = Vector(gx * 1500 + 900, gy * 1500 + 900, 0)
		end
	end
	sectors.Build(nodes, { { X = 2250, Y = 2250, Kind = "objective" } })
	check(regions.N == 4, "regions: laying cells groups them into 3 x 3 blocks (" .. regions.N .. " regions)")
	local a1 = regions.At(700, 700)
	check(a1 and a1.Name == "A1" and regions.At(8000, 8000).Name == "B2", "regions: named by column letter and row number")
	check(a1.Worth == 10 and math.abs(regions.Weight(a1) - 10 / 9.25) < 1e-9, "regions: worth sums its cells; weight is over the average region")
	local heart = sectors.At(a1:GetPos().x, a1:GetPos().y)
	check(sectors.Value[heart] == 2, "regions: the heart is the most valuable cell")
	check(a1:IsValid() and a1:GetRadius() == sectors.Size and a1:GetName() == "A1", "regions: answer as an objective")

	local x, y = { Valid = true }, { Valid = true }
	local taken, lost = {}, {}
	hook.Add("PB_RegionTaken", "regions_test", function(r, b) taken[#taken + 1] = { r, b } end)
	hook.Add("PB_RegionLost", "regions_test", function(r, b) lost[#lost + 1] = { r, b } end)
	local cells = a1.Cells
	for k = 1, 4 do sectors.Owner[cells[k]] = x end
	regions.Update(true)
	check(a1:GetOwnerBase() == nil and #taken == 0, "regions: half the worth or less holds nothing")
	sectors.Owner[heart] = x
	regions.Update(true)
	check(a1:GetOwnerBase() == x and #taken == 1 and taken[1][2] == x, "regions: over half the worth holds it, and says so once")
	check(math.abs(a1:Share(x) - 0.6) < 1e-9 and a1:Share(y) == 0, "regions: a side's share of its worth")
	local aim = a1:AimFor(x)
	local aimCell = sectors.At(aim.x, aim.y)
	check(sectors.Owner[aimCell] ~= x and regions.OfCell(aimCell) == a1, "regions: the holder's next aim is a cell in it it does not hold")
	check(sectors.At(a1:AimFor(y).x, a1:AimFor(y).y) == heart, "regions: a newcomer aims at the heart first")
	for _, i in ipairs(cells) do sectors.Owner[i] = y end
	regions.Update(true)
	check(a1:GetOwnerBase() == y and #lost == 1 and lost[1][2] == x, "regions: changing hands tells the loser and the taker")
	check(a1:AimFor(y) == a1:GetPos(), "regions: holding all of it, the aim is the heart")
	sectors.SeenSide[cells[2]], sectors.SeenW[cells[2]], sectors.SeenMixed[cells[2]] = x, 2, false
	regions.Update(false)
	check(a1:GetContested(), "regions: an enemy standing in it contests it")
	sectors.SeenSide[cells[2]] = nil
	regions.Update(false)
	check(not a1:GetContested(), "regions: nobody there, no contest")

	-- Wire: what the server publishes (Sectors.Publish), the client (cl_territory.lua) reads back into the same regions.
	local ops, recv, readAt = {}, {}, 0
	local function Write(kind) return function(value, bits) ops[#ops + 1] = { kind, value, bits } end end
	local function Read(kind)
		return function(bits)
			readAt = readAt + 1
			local op = ops[readAt]
			assert(op and op[1] == kind and (bits == nil or op[3] == nil or op[3] == bits), "regions wire: format mismatch at value " .. readAt)
			return op[2]
		end
	end
	local savedNames = PB.Net
	PB.Net = setmetatable({ Sectors = "pb_sectors" }, { __index = savedNames })
	net = { Start = function() end, Send = function() end, Broadcast = function() end, Receive = function(name, fn) recv[name] = fn end,
		WriteUInt = Write("u"), WriteInt = Write("i"), WriteFloat = Write("f"), ReadUInt = Read("u"), ReadInt = Read("i"), ReadFloat = Read("f") }
	x.EntIndex, y.EntIndex = function() return 6 end, function() return 7 end
	sectors.Publish()
	dofile(root .. "lua/pb/cl_territory.lua")
	local okRead = pcall(recv.pb_sectors)
	local client = PB.Territory
	check(okRead and readAt == #ops, "regions wire: the client reads the whole cells message (" .. readAt .. " of " .. #ops .. ")")
	local same = #client.Regions == regions.N
	for i, region in ipairs(regions.All()) do
		local mirror = client.Regions[i]
		same = same and mirror.Name == region.Name and mirror.Owner == (region.Owner and region.Owner:EntIndex() or 0)
			and sectors.At(mirror.X, mirror.Y) == region.Heart and mirror.Z == math.floor(region.Pos.z)
	end
	check(same, "regions wire: the client groups, names, owns and finds the heart of each region as the server does")
	check(client.Find("A1") == client.Regions[1] and client.At(700, 700) == client.Regions[1], "regions wire: the client finds a region by name and by place")
	net, PB.Net = nil, savedNames

	local gen = regions.Gen
	sectors.Build({})
	check(regions.N == 0 and regions.Gen == gen + 1 and #regions.All() == 0, "regions: cells laid again replace the regions")

	hook.Remove("PB_RegionTaken", "regions_test")
	hook.Remove("PB_RegionLost", "regions_test")
	PB.ActiveBases, net = saved.AB, saved.Net
end
