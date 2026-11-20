-- Vehicle lanes (lua/pb/sv_vnav.lua) on a synthetic lattice: routing by hull class, trust, smoothing.
--   y=2  row of class-3 edges with one class-1 gap at x=5 -> x=6 (only a narrow hull fits)
--   y=4  a detour row of class-3 edges, joined to row 2 at x=1 and x=9 by class-3 columns
return function(check, root)
	dofile(root .. "lua/pb/sv_vnav.lua")
	local VN = PB.VNav
	local w, h, step = 11, 6, 100
	local n = w * h
	local z, cl, e = {}, {}, {}
	for i = 1, n do z[i], cl[i] = false, 0 end
	for i = 1, n * 8 do e[i] = 0 end
	local function Idx(x, y) return y * w + x + 1 end
	local function Open(x, y) z[Idx(x, y)], cl[Idx(x, y)] = 0, 4 end
	local function Link(AX, AY, BX, BY, k)
		local a, b = Idx(AX, AY), Idx(BX, BY)
		for d = 1, 8 do
			local dXs = { 1, 1, 0, -1, -1, -1, 0, 1 }
			local dYs = { 0, 1, 1, 1, 0, -1, -1, -1 }
			if AX + dXs[d] == BX and AY + dYs[d] == BY then
				e[(a - 1) * 8 + d] = k
				e[(b - 1) * 8 + ((d + 3) % 8 + 1)] = k
			end
		end
	end
	for x = 1, 9 do Open(x, 2) Open(x, 4) end
	Open(1, 3) Open(9, 3)
	for x = 1, 8 do Link(x, 2, x + 1, 2, x == 5 and 1 or 3) Link(x, 4, x + 1, 4, 3) end
	Link(1, 2, 1, 3, 3) Link(1, 3, 1, 4, 3) Link(9, 2, 9, 3, 3) Link(9, 3, 9, 4, 3)
	local bytes, clB = {}, {}
	for i = 1, n * 8 do bytes[i] = string.char(e[i]) end
	for i = 1, n do clB[i] = string.char(cl[i]) end
	VN.Trust = {}
	VN.FromArrays({ Step = step, X0 = 0, Y0 = 0, W = w, H = h, Z = z, Cl = table.concat(clB), E = table.concat(bytes) })

	local s, g = Idx(2, 2), Idx(8, 2)
	local narrow = VN.Search(s, g, 1)
	check(narrow and #narrow == 7, "vnav: a narrow hull drives straight through the gap (" .. tostring(narrow and #narrow) .. " cells)")
	local wide = VN.Search(s, g, 2)
	local through = false
	for _, c in ipairs(wide or {}) do if c == Idx(5, 2) or c == Idx(6, 2) then through = true end end
	local row4 = false
	for _, c in ipairs(wide or {}) do if c == Idx(5, 4) then row4 = true end end
	check(wide and not through and row4, "vnav: a wide hull takes the detour instead of the gap it cannot pass")
	check(VN.Search(s, g, 4) == nil, "vnav: no lane at all for a hull wider than every edge")

	-- Trust: a failed gap edge reroutes even the narrow hull; drop threshold removes it.
	local k = VN.EdgeKey(Idx(5, 2), 1)
	VN.Trust[k] = -3
	local rerouted = VN.Search(s, g, 1)
	local usedGap = false
	for i = 1, #(rerouted or {}) - 1 do if rerouted[i] == Idx(5, 2) and rerouted[i + 1] == Idx(6, 2) then usedGap = true end end
	check(rerouted and not usedGap, "vnav: an edge that failed three times is dropped from routing")
	VN.Trust = {}
	VN.Drove(Vector(550, 250, 0), Vector(650, 250, 0))
	check(VN.Trust[k] == 1, "vnav: driving across a cell boundary proves that edge")
	VN.Wedged(Vector(550, 250, 0), Vector(1, 0, 0))
	check(VN.Trust[k] == -1, "vnav: a wedge facing an edge counts against it")
	VN.Trust = {}

	-- Smoothing: the straight row collapses to one leg; the detour keeps its corners.
	local legs = VN.Smooth(narrow, 1)
	check(#legs == 1, "vnav: a straight lane becomes one leg (" .. #legs .. ")")
	local dLegs = VN.Smooth(wide, 2)
	check(#dLegs >= 3 and #dLegs < #wide, "vnav: the detour keeps its corners but drops straight runs (" .. #dLegs .. " legs from " .. #wide .. " cells)")
	check(VN.NeedClass(100) == 2 and VN.NeedClass(500) == nil, "vnav: hull half-width picks the clearance class")
	VN.Ready = false
end
