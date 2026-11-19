-- Vehicle lanes (lua/pb/sv_vnav.lua) on a synthetic lattice: routing by hull class, trust, smoothing.
--   y=2  row of class-3 edges with one class-1 gap at x=5 -> x=6 (only a narrow hull fits)
--   y=4  a detour row of class-3 edges, joined to row 2 at x=1 and x=9 by class-3 columns
return function(Check, Root)
	dofile(Root .. "lua/pb/sv_vnav.lua")
	local VN = PB.VNav
	local W, H, Step = 11, 6, 100
	local N = W * H
	local Z, Cl, E = {}, {}, {}
	for I = 1, N do Z[I], Cl[I] = false, 0 end
	for I = 1, N * 8 do E[I] = 0 end
	local function Idx(X, Y) return Y * W + X + 1 end
	local function Open(X, Y) Z[Idx(X, Y)], Cl[Idx(X, Y)] = 0, 4 end
	local function Link(AX, AY, BX, BY, K)
		local A, B = Idx(AX, AY), Idx(BX, BY)
		for D = 1, 8 do
			local DXs = { 1, 1, 0, -1, -1, -1, 0, 1 }
			local DYs = { 0, 1, 1, 1, 0, -1, -1, -1 }
			if AX + DXs[D] == BX and AY + DYs[D] == BY then
				E[(A - 1) * 8 + D] = K
				E[(B - 1) * 8 + ((D + 3) % 8 + 1)] = K
			end
		end
	end
	for X = 1, 9 do Open(X, 2) Open(X, 4) end
	Open(1, 3) Open(9, 3)
	for X = 1, 8 do Link(X, 2, X + 1, 2, X == 5 and 1 or 3) Link(X, 4, X + 1, 4, 3) end
	Link(1, 2, 1, 3, 3) Link(1, 3, 1, 4, 3) Link(9, 2, 9, 3, 3) Link(9, 3, 9, 4, 3)
	local Bytes, ClB = {}, {}
	for I = 1, N * 8 do Bytes[I] = string.char(E[I]) end
	for I = 1, N do ClB[I] = string.char(Cl[I]) end
	VN.Trust = {}
	VN.FromArrays({ Step = Step, X0 = 0, Y0 = 0, W = W, H = H, Z = Z, Cl = table.concat(ClB), E = table.concat(Bytes) })

	local S, G = Idx(2, 2), Idx(8, 2)
	local Narrow = VN.Search(S, G, 1)
	Check(Narrow and #Narrow == 7, "vnav: a narrow hull drives straight through the gap (" .. tostring(Narrow and #Narrow) .. " cells)")
	local Wide = VN.Search(S, G, 2)
	local Through = false
	for _, C in ipairs(Wide or {}) do if C == Idx(5, 2) or C == Idx(6, 2) then Through = true end end
	local Row4 = false
	for _, C in ipairs(Wide or {}) do if C == Idx(5, 4) then Row4 = true end end
	Check(Wide and not Through and Row4, "vnav: a wide hull takes the detour instead of the gap it cannot pass")
	Check(VN.Search(S, G, 4) == nil, "vnav: no lane at all for a hull wider than every edge")

	-- Trust: a failed gap edge reroutes even the narrow hull; drop threshold removes it.
	local K = VN.EdgeKey(Idx(5, 2), 1)
	VN.Trust[K] = -3
	local Rerouted = VN.Search(S, G, 1)
	local UsedGap = false
	for I = 1, #(Rerouted or {}) - 1 do if Rerouted[I] == Idx(5, 2) and Rerouted[I + 1] == Idx(6, 2) then UsedGap = true end end
	Check(Rerouted and not UsedGap, "vnav: an edge that failed three times is dropped from routing")
	VN.Trust = {}
	VN.Drove(Vector(550, 250, 0), Vector(650, 250, 0))
	Check(VN.Trust[K] == 1, "vnav: driving across a cell boundary proves that edge")
	VN.Wedged(Vector(550, 250, 0), Vector(1, 0, 0))
	Check(VN.Trust[K] == -1, "vnav: a wedge facing an edge counts against it")
	VN.Trust = {}

	-- Smoothing: the straight row collapses to one leg; the detour keeps its corners.
	local Legs = VN.Smooth(Narrow, 1)
	Check(#Legs == 1, "vnav: a straight lane becomes one leg (" .. #Legs .. ")")
	local DLegs = VN.Smooth(Wide, 2)
	Check(#DLegs >= 3 and #DLegs < #Wide, "vnav: the detour keeps its corners but drops straight runs (" .. #DLegs .. " legs from " .. #Wide .. " cells)")
	Check(VN.NeedClass(100) == 2 and VN.NeedClass(500) == nil, "vnav: hull half-width picks the clearance class")
	VN.Ready = false
end
