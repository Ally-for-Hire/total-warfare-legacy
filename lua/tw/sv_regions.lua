-- Regions: the places a general fights over. The territory's cells (sv_sectors.lua) grouped into blocks of BLOCK x BLOCK
-- cells, each named by its column letter and row number on the war map ("C2"). A side holds a region when it holds more
-- than half of the region's worth; a region is contested while sides met in any of its cells at the last look.
--
-- A region is a plain object with the methods the rest of TW asks of an objective: IsValid, GetPos (its heart: the
-- ground of its most valuable cell), GetRadius, GetName, GetOwnerBase, GetContested; AimFor(base) is where that side
-- goes next inside it (its best cell the side does not hold), so taking a region sweeps its cells instead of parking on
-- one point. Owners change only when cells change hands; then TW_RegionTaken(region, base) and
-- TW_RegionLost(region, base) run.

TW.Regions = TW.Regions or {}
local R = TW.Regions
local floor = math.floor

R.BLOCK = 3
R.N, R.Gen, R.Mean = R.N or 0, R.Gen or 0, R.Mean or 1
R.List = R.List or {}
R.ByCell = R.ByCell or {}

local Region = {}
Region.__index = Region
R.Meta = Region

--- Is the region still part of the map's current layout (cells laid again make new regions)?
function Region:IsValid() return self.Gen == R.Gen end
function Region:GetPos() return self.Pos end
--- One cell's width: the ground around its heart a fight for it happens on.
function Region:GetRadius() return TW.Sectors.Size end
function Region:GetName() return self.Name end
function Region:GetOwnerBase() return self.Owner end
function Region:GetContested() return self.Contested end
--- Base's share of the region's worth, 0..1.
function Region:Share(base)
	local sectors, held = TW.Sectors, 0
	for _, i in ipairs(self.Cells) do if sectors.Owner[i] == base then held = held + sectors.Value[i] end end
	return self.Worth > 0 and held / self.Worth or 0
end
--- Where Base goes next in the region: the ground of its most valuable cell Base does not hold (the nearest to the
--- heart of equals); the heart when Base holds it all.
function Region:AimFor(base)
	local sectors, best, bestValue, bestD = TW.Sectors, nil, -1, 0
	local hx, hy = self.Pos.x, self.Pos.y
	for _, i in ipairs(self.Cells) do
		if sectors.Owner[i] ~= base then
			local spot, value = sectors.Spot[i], sectors.Value[i]
			local dist = (spot.x - hx) ^ 2 + (spot.y - hy) ^ 2
			if value > bestValue or value == bestValue and dist < bestD then best, bestValue, bestD = spot, value, dist end
		end
	end
	return best or self.Pos
end

--- The region holding cell I, or nil.
function R.OfCell(i) return R.ByCell[i] end
--- The region over (X, Y), or nil.
function R.At(x, y)
	local i = TW.Sectors.At(x, y)
	return i and R.ByCell[i] or nil
end
--- Every region of the current layout.
function R.All() return R.List end
--- How many regions Base holds.
function R.Held(base)
	local n = 0
	for _, region in ipairs(R.List) do if region.Owner == base then n = n + 1 end end
	return n
end

--- Groups the cells laid now into regions.
function R.Build()
	local sectors = TW.Sectors
	R.Gen = R.Gen + 1
	local list, byCell, byKey = {}, {}, {}
	for i = 1, sectors.N do
		local bx, by = floor(sectors.Gx[i] / R.BLOCK), floor(sectors.Gy[i] / R.BLOCK)
		local key = bx * 4096 + by
		local region = byKey[key]
		if not region then
			region = setmetatable({ Bx = bx, By = by, Cells = {}, Worth = 0, Gen = R.Gen, Owner = nil, Contested = false }, Region)
			byKey[key] = region
			list[#list + 1] = region
		end
		region.Cells[#region.Cells + 1] = i
		region.Worth = region.Worth + sectors.Value[i]
		byCell[i] = region
	end
	table.sort(list, function(a, b) if a.Bx ~= b.Bx then return a.Bx < b.Bx end return a.By < b.By end)
	local half = R.BLOCK * sectors.Size / 2
	for id, region in ipairs(list) do
		region.Id = id
		region.Name = (region.Bx < 26 and string.char(65 + region.Bx) or "Z" .. region.Bx) .. (region.By + 1)
		-- The heart: the most valuable cell, the nearest to the block's centre of equals.
		local cx, cy = sectors.X0 + region.Bx * R.BLOCK * sectors.Size + half, sectors.Y0 + region.By * R.BLOCK * sectors.Size + half
		local heart, heartValue, heartD
		for _, i in ipairs(region.Cells) do
			local x, y = sectors.Center(i)
			local dist = (x - cx) ^ 2 + (y - cy) ^ 2
			if not heart or sectors.Value[i] > heartValue or sectors.Value[i] == heartValue and dist < heartD then heart, heartValue, heartD = i, sectors.Value[i], dist end
		end
		local spot = sectors.Spot[heart]
		region.Heart, region.Pos = heart, Vector(spot.x, spot.y, spot.z)
	end
	R.List, R.ByCell, R.N = list, byCell, #list
	R.Mean = #list > 0 and sectors.Total / #list or 1
	R.Update(true)
	R.PublishHeld()
end

--- Weight of a region for a general: its worth over the average region's (1 = an average region).
function R.Weight(region) return R.Mean > 0 and region.Worth / R.Mean or 1 end

--- Re-reads owners (when Changed: cells changed hands) and contests (sides met in a cell at the last look).
function R.Update(changed)
	local sectors = TW.Sectors
	for _, region in ipairs(R.List) do
		local contested = false
		for _, i in ipairs(region.Cells) do
			local seen = sectors.SeenSide[i]
			if seen and (sectors.SeenMixed[i] or region.Owner and seen ~= region.Owner) then contested = true break end
		end
		region.Contested = contested
		if changed then
			local held, owner = {}, nil
			for _, i in ipairs(region.Cells) do
				local side = sectors.Owner[i]
				if side then held[side] = (held[side] or 0) + sectors.Value[i] end
			end
			for side, worth in pairs(held) do if worth * 2 > region.Worth then owner = side end end
			local old = region.Owner
			if owner ~= old then
				region.Owner = owner
				if hook and hook.Run then
					if old and IsValid(old) then hook.Run("TW_RegionLost", region, old) end
					if owner then hook.Run("TW_RegionTaken", region, owner) end
				end
			end
		end
	end
end

--- Publishes how many regions each active base holds (NW var RegionsHeld: HUD, menu, base label).
function R.PublishHeld()
	for _, base in ipairs(TW.ActiveBases()) do if base.SetRegionsHeld then base:SetRegionsHeld(R.Held(base)) end end
end

hook.Add("TW_SectorsBuilt", "TW_Regions", R.Build)
hook.Add("TW_SectorsStepped", "TW_Regions", function(changed) R.Update(changed) if changed then R.PublishHeld() end end)
if R.N == 0 and TW.Sectors and TW.Sectors.N > 0 then R.Build() end -- hot reload after the cells are laid
