-- Territory on the client: the sector cells as last sent (sv_sectors.lua Publish, only on a change) and the regions
-- the generals fight over, grouped exactly as the server groups them (sv_regions.lua: BLOCK x BLOCK cells, named by
-- column letter and row number). The HUD (cl_hud.lua), the war map (cl_warmap.lua) and the menu read them from here.
-- Each region: Id, Name, X, Y, Z (its heart: the most valuable cell's ground), Bx, By (block), Owner (entity index of the
-- side holding over half its worth, 0: nobody), Lead and LeadShare (the strongest other side and its share, 0..1).

PB.Territory = PB.Territory or {}
local T = PB.Territory
local floor = math.floor

T.BLOCK = 3
T.Sec = T.Sec or { N = 0, Size = 0, X0 = 0, Y0 = 0, Gx = {}, Gy = {}, Z = {}, Val = {}, Owner = {} }
T.Regions = T.Regions or {}

--- The region a cell index belongs to, by block key.
local function BlockKey(gx, gy) return floor(gx / T.BLOCK) * 4096 + floor(gy / T.BLOCK) end

--- Regroups the cells into regions (after every receive).
function T.Rebuild()
	local sec, byKey, list = T.Sec, {}, {}
	for i = 1, sec.N do
		local key = BlockKey(sec.Gx[i], sec.Gy[i])
		local region = byKey[key]
		if not region then
			region = { Bx = floor(sec.Gx[i] / T.BLOCK), By = floor(sec.Gy[i] / T.BLOCK), Cells = {}, Worth = 0, Held = {} }
			byKey[key] = region
			list[#list + 1] = region
		end
		region.Cells[#region.Cells + 1] = i
		region.Worth = region.Worth + sec.Val[i]
		local owner = sec.Owner[i]
		if owner ~= 0 then region.Held[owner] = (region.Held[owner] or 0) + sec.Val[i] end
	end
	table.sort(list, function(a, b) if a.Bx ~= b.Bx then return a.Bx < b.Bx end return a.By < b.By end)
	local half = T.BLOCK * sec.Size / 2
	for id, region in ipairs(list) do
		region.Id = id
		region.Name = (region.Bx < 26 and string.char(65 + region.Bx) or "Z" .. region.Bx) .. (region.By + 1)
		local cx, cy = sec.X0 + region.Bx * T.BLOCK * sec.Size + half, sec.Y0 + region.By * T.BLOCK * sec.Size + half
		local heart, heartD
		for _, i in ipairs(region.Cells) do
			local x, y = sec.X0 + (sec.Gx[i] + 0.5) * sec.Size, sec.Y0 + (sec.Gy[i] + 0.5) * sec.Size
			local dist = (x - cx) ^ 2 + (y - cy) ^ 2
			if not heart or sec.Val[i] > sec.Val[heart] or sec.Val[i] == sec.Val[heart] and dist < heartD then heart, heartD = i, dist end
		end
		region.X, region.Y = sec.X0 + (sec.Gx[heart] + 0.5) * sec.Size, sec.Y0 + (sec.Gy[heart] + 0.5) * sec.Size
		region.Z = sec.Z[heart] or 0
		region.Owner, region.Lead, region.LeadShare = 0, 0, 0
		for side, worth in pairs(region.Held) do
			if worth * 2 > region.Worth then region.Owner = side end
		end
		for side, worth in pairs(region.Held) do
			local share = worth / region.Worth
			if side ~= region.Owner and share > region.LeadShare then region.Lead, region.LeadShare = side, share end
		end
	end
	T.Regions = list
end

--- The region by name ("C2"), or nil.
function T.Find(name)
	for _, region in ipairs(T.Regions) do if region.Name == name then return region end end
end

--- The region under world X, Y, or nil.
function T.At(x, y)
	local sec = T.Sec
	if sec.N == 0 or sec.Size <= 0 then return nil end
	local bx, by = floor(floor((x - sec.X0) / sec.Size) / T.BLOCK), floor(floor((y - sec.Y0) / sec.Size) / T.BLOCK)
	for _, region in ipairs(T.Regions) do if region.Bx == bx and region.By == by then return region end end
end

--- The name of the region under live assault (sv_assault.lua), or "".
function T.AssaultName() return GetGlobal2String and GetGlobal2String("PB_AssaultName", "") or "" end

if net and net.Receive then
	net.Receive(PB.Net.Sectors, function()
		local sec = T.Sec
		sec.N = net.ReadUInt(12)
		sec.Size, sec.X0, sec.Y0 = net.ReadFloat(), net.ReadFloat(), net.ReadFloat()
		for i = 1, sec.N do
			sec.Gx[i], sec.Gy[i], sec.Val[i], sec.Owner[i] = net.ReadUInt(6), net.ReadUInt(6), net.ReadUInt(4) / 2, net.ReadUInt(13)
			sec.Z[i] = net.ReadInt(17)
		end
		T.Rebuild()
	end)
end
