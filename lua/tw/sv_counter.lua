-- The counter loop's designer: given the armour a threat must be beaten through, a budget in ACF points and the hull to
-- put it on, it returns the cheapest design that meets the need, or the best the budget buys and what is short. Every
-- number is ACF's (through TW.AcfDriver) or an input: ACF's line-of-sight rule picks each face's layup, ACF's cost
-- (points per m3 of plate, engine 5 + kW / EngineKwPerPoint) prices it, and the weight is priced as the engine power
-- that keeps the required kW per tonne.
TW = TW or {}
TW.Designer = TW.Designer or {}
local Designer = TW.Designer
local Driver = TW.AcfDriver

local function Pos(value) return type(value) == "number" and value == value and value > 0 and value < 1e6 and value or nil end

-- the cost per tonne of extra mass: the engine power that keeps today's kW per tonne, at ACF.EngineKwPerPoint
local function TonnePts(mobility) return mobility / Driver.Global("EngineKwPerPoint") end

-- The cheapest layup for normal thicknesses Tk, Tc over area (m2): { layup, mass (t), points }. Cheapest by ACF points plus
-- the weight's price; a tie goes to the first in ACF's material order.
local function Cheapest(tk, tc, area, tonnePts)
	local best
	for _, lay in ipairs(Driver.Layups(tk, tc)) do
		local mass, points = lay.mass * area, lay.points * area
		local score = points + tonnePts * mass
		if not best or score < best.score then best = { layup = lay, mass = mass, points = points, score = score } end
	end
	return best
end

--- What a design costs in ACF points: the hull, the add-on armour and the engine that carries the whole.
--- design: { hullPoints, armourPoints, mass (t, all), mobility (kW/t) }.
function Designer.Cost(design)
	local power = design.mobility * design.mass
	return design.hullPoints + design.armourPoints + 5 + power / Driver.Global("EngineKwPerPoint")
end

--- How well a design stands against a threat: { pen = RHA mm the front stops, margin = pen / threat.pen, holds = bool }.
function Designer.Score(design, threat)
	local margin = threat.pen > 0 and design.pen / threat.pen or math.huge
	return { pen = design.pen, margin = margin, holds = margin >= 1 }
end

--- args: need = { pen (mm RHA through the front against kinetic rounds), heat (mm, against shaped charges, default 0),
--- mobility (kW per tonne) }, budget (ACF points), hull = { front (m2 of face to armour), shell (mm RHA the bare hull
--- already stops), mass (t), points (ACF points of the bare hull, engine excluded) }. Returns design (or nil, why).
function Designer.Counter(args)
	if not (Driver and type(args) == "table" and type(args.need) == "table" and type(args.hull) == "table") then return nil, "need and hull are required" end
	local need, hull = args.need, args.hull
	local pen, heat, mobility = Pos(need.pen), Pos(need.heat) or 0, Pos(need.mobility)
	local budget, front, mass0 = Pos(args.budget), Pos(hull.front), Pos(hull.mass)
	local shell, hullPoints = tonumber(hull.shell) or 0, tonumber(hull.points)
	if not (pen and mobility and budget and front and mass0 and hullPoints and hullPoints >= 0) then return nil, "need.pen, need.mobility, budget, hull.front, hull.mass and hull.points must be positive numbers" end
	local tonnePts = TonnePts(mobility)
	local function Build(scale)
		local want, wantHeat = pen * scale, heat * scale
		local tk, tc = math.max(0, (want - shell) / 1000), math.max(0, (wantHeat - shell) / 1000)
		local add = (tk > 0 or tc > 0) and Cheapest(tk, tc, front, tonnePts) or { mass = 0, points = 0 }
		local design = { hullPoints = hullPoints, armourPoints = add.points, mass = mass0 + add.mass, mobility = mobility, pen = math.max(want, math.min(want, shell)), layup = add.layup }
		design.power = mobility * design.mass
		design.cost = Designer.Cost(design)
		return design
	end
	local full = Build(1)
	if full.cost <= budget then full.meets = true return full end
	-- the budget does not reach the need: the most armour it does buy (cost rises with the armour, so bisect on the share of the need)
	local bare = Build(0)
	bare.pen = math.min(pen, shell)
	if bare.cost > budget then bare.meets, bare.shortfall = false, { pen = pen - bare.pen, budget = bare.cost - budget } return bare end
	local low, high = 0, 1
	for _ = 1, 40 do
		local mid = (low + high) / 2
		if Build(mid).cost <= budget then low = mid else high = mid end
	end
	local best = Build(low)
	best.meets, best.shortfall = false, { pen = pen - best.pen, budget = full.cost - budget }
	return best
end

return Designer
