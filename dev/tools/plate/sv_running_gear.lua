-- Running gear by the selector: one objective, every option, no built-in favourites. Every track width, road-wheel
-- count and size and suspension
-- the track tool (sent_tanktracks_auto) can draw is an option; physics scores each and the faction's doctrine only
-- weights mobility against cost. Pure data, metres and kilograms in; the track tool's fields (inches) out.
--
-- Physics: soft-ground mobility by Rowland's mean maximum pressure, MMP = 1.26 W / (2 n b sqrt(p D)) kPa (W the
-- weight in kN, n road wheels a side, b track width, p link pitch, D wheel diameter, all m); steering by the ratio of
-- track contact length to track centres, which turns well between about 1.2 and 1.8 (Merritt); cost by the running
-- gear's own mass. The track's areal mass and the wheel fill are estimates (unverified).
TW = TW or {}
local RG = {}
TW.RunningGear = RG

local sqrt, pi, max, min, floor = math.sqrt, math.pi, math.max, math.min, math.floor
local INCH = 0.0254
local PITCH = 0.17 -- a link's pitch, m (real tanks 0.15-0.19)
local TRACK_KG_M2 = 520 -- track mass per m2 of belt, a side (Leopard 2: ~3.3 t over ~10 m x 0.635 m; unverified)
local WHEEL_FILL = 0.3 -- a road wheel's solid fraction of its disc volume (unverified)
local STEEL = 7850
-- the two terms are each measured against a typical MBT, so neither outweighs the other before doctrine does: an MMP of
-- about 250 kPa, and running gear about 15% of the vehicle's mass (tracks alone are ~11% on a Leopard 2; unverified)
local MMP_REF, GEAR_REF, STEER_LO, STEER_HI = 250, 0.15, 1.2, 1.8
local TIE = 0.02 -- scores within this fraction of the best are ties, broken by the seed
RG.WIDTHS = { 0.36, 0.41, 0.46, 0.51, 0.56, 0.61, 0.66, 0.71 }
RG.COUNTS = { 4, 5, 6, 7, 8, 9 }
RG.RADII = { 0.25, 0.28, 0.31, 0.34, 0.37, 0.4, 0.43 }
-- how the track tool lays the wheels: the spacing a wheel needs, in diameters, and access: how many wheels come off to
-- change the worst-placed one (interleaved: the outer ones first; bogie: its pair; unverified). No suspension is cheaper
-- by fiat: each costs what its wheels weigh and the hours its wheels take to keep running.
RG.SUSPENSIONS = {
	{ id = "torsion", tool = "torsion", spacing = 1.05, access = 1 },
	{ id = "interleaved", tool = "torsion", spacing = 0.62, interleave = 0.5, access = 4 },
	{ id = "bogie", tool = "bogie", spacing = 1.02, pair = 0.3, access = 1.5 },
}
-- a rubber-tyred road wheel carries load in proportion to its diameter and tyre width: 43 kN on a 0.7 m wheel with a
-- 0.635 m track (Leopard 2, 62 t on 14 wheels; unverified). Small wheels under the upper run need return rollers.
local WHEEL_KN, WHEEL_D, WHEEL_B, ROLLER_R = 43, 0.7, 0.635, 0.2

local function Rng(seed)
	local s = (floor(seed or 1) % 2147483646) + 1
	return function() s = s * 16807 % 2147483647 return s / 2147483647 end
end

--- The load one road wheel carries, kN, for its radius and the track's width (m).
function RG.WheelLoad(radius, width) return WHEEL_KN * (2 * radius / WHEEL_D) * (width / WHEEL_B) end

--- One option's physics: nil when it does not fit the run or the room beside the hull.
function RG.Score(need, width, count, radius, sus)
	local run = need.run - 2 * need.endRoom -- sprocket and idler take an end each
	local pitchBetween = (count > 1) and run / (count - 1) or run
	if count > 1 and pitchBetween < 2 * radius * sus.spacing then return nil end
	if 2 * radius > need.height then return nil end -- the wheel's top stays under the idler's run
	if width > need.sideRoom then return nil end
	local weight = need.mass * 9.81 / 1000
	if weight / (2 * count) > RG.WheelLoad(radius, width) then return nil end
	local mmp = 1.26 * weight / (2 * count * width * sqrt(PITCH * 2 * radius))
	local contact = run + radius
	local centres = 2 * need.trackCentre(width)
	local steer = contact / centres
	local steerOff = max(0, STEER_LO - steer, steer - STEER_HI)
	local wheel = pi * radius * radius * width * 0.8 * WHEEL_FILL * STEEL
	local belt = TRACK_KG_M2 * width * (2 * need.run + 2 * pi * radius)
	local rollers = 2 * radius < 0.6 and max(2, min(4, count - 3)) or 0
	local gearMass = 2 * ((count + rollers * (ROLLER_R / radius) ^ 2) * wheel + belt)
	-- upkeep against a seven-wheel torsion bar set, the commonest real layout
	return { mmp = mmp, steer = steer, steerOff = steerOff, mass = gearMass, groundKpa = weight / (2 * width * contact), upkeep = sus.access * count / 7 }
end

--- need: { mass (kg, the whole vehicle), run (m, sprocket to idler), endRoom (m, the sprocket's and idler's share),
--- height (m, ground to the idler's run), sideRoom (m, the widest track that fits beside the hull),
--- trackCentre(width) (m, the track's centre from the middle for that width), doctrine { mobility, cost, upkeep }, seed }.
--- Returns the pick, the options in score order, and how many tied for best.
function RG.Choose(need)
	local d = need.doctrine or {}
	local wMob, wCost, wUp = d.mobility or 1, d.cost or 1, d.upkeep or 1
	local opts = {}
	for _, sus in ipairs(RG.SUSPENSIONS) do for _, width in ipairs(RG.WIDTHS) do for _, count in ipairs(RG.COUNTS) do for _, radius in ipairs(RG.RADII) do
		local s = RG.Score(need, width, count, radius, sus)
		if s then
			s.score = wMob * s.mmp / MMP_REF + wCost * s.mass / (GEAR_REF * need.mass) + wUp * s.upkeep + 4 * s.steerOff
			s.width, s.count, s.radius, s.sus = width, count, radius, sus
			opts[#opts + 1] = s
		end
	end end end end
	if #opts == 0 then return nil, "no running gear fits" end
	table.sort(opts, function(a, b) return a.score < b.score end)
	local ties = 0
	for _, o in ipairs(opts) do if o.score <= opts[1].score * (1 + TIE) then ties = ties + 1 end end
	return opts[1 + floor(Rng(need.seed)() * ties) % ties], opts, ties
end

--- The track tool's fields for a pick (inches), the rest of the entity's data left to the chassis (TrackFit).
function RG.Tool(pick)
	local rollers = 2 * pick.radius < 0.6 and max(2, min(4, pick.count - 3)) or 0 -- small wheels leave the upper run sagging
	return {
		suspensionType = pick.sus.tool, suspensionInterleave = pick.sus.interleave or 0, suspensionPairGap = pick.sus.pair or 0,
		trackWidth = pick.width / INCH, wheelRadius = pick.radius / INCH, wheelWidth = pick.width * 0.8 / INCH,
		roadWheels = pick.count, rollerCount = rollers,
	}
end

return RG
