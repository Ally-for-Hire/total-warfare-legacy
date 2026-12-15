-- General vehicle design: the fittings the requirements and the layout call for. Nothing here is decoration: each part
-- names the need that put it there and is only drawn when that need exists. A fitting is placed in the side view like any
-- other part and says where it sits across the vehicle (xs, discs or x). Pure Lua.
TW = TW or {}
local Side = TW.VehSide

local max, min = math.max, math.min
local Rect = Side.Rect

local function Add(g, name, job, on, side, kind, extra)
	local part = extra
	part.name, part.job, part.on, part.side, part.kind = name, job, on, side, kind
	g.parts[#g.parts + 1] = part
end
local function Pair(a, b) return { { a, b }, { -b, -a } } end

-- what the crew in the turret need: to get out, to see, and to survive their own ammunition
local function TurretFittings(d, g)
	local t = g.turret
	local cz = t.ringZ - 0.35
	if d.crewed then
	Add(g, "commander vision blocks", "the commander must see all round with the hatch shut", "commander cupola",
		Rect(cz + 0.34, t.roof, cz + 0.4, t.roof + 0.11), "box", { paint = "glass", xs = { { 0.2, 0.34 }, { 0.38, 0.52 }, { 0.56, 0.7 } } })
	Add(g, "rear vision block", "the commander must see behind", "commander cupola",
		Rect(cz - 0.4, t.roof, cz - 0.34, t.roof + 0.11), "box", { paint = "glass", xs = { { 0.38, 0.52 } } })
	end
	if d.req.hunterKiller then
		Add(g, "panoramic sight", "the commander hunts the next target while the gunner engages this one", "turret",
			Rect(cz + 0.52, t.roof, cz + 0.78, t.roof + 0.34), "disc", { paint = "metal", discs = { { min(0.92, t.halfW - 0.2), 0.13 } } })
	end
	if d.crewed and not d.autoloader and not d.casemate then
		Add(g, "loader periscope", "the loader watches that side when the hatch is shut", "turret",
			Rect(cz + 0.34, t.roof, cz + 0.42, t.roof + 0.08), "box", { paint = "glass", xs = { { -0.58, -0.42 } } })
	elseif d.autoloader and not t.hasBustle then
		Add(g, "case ejection port", "an autoloader throws the spent case stub out of the turret", "turret",
			Rect(t.back - 0.03, t.trunnionY - 0.14, t.back, t.trunnionY + 0.12), "box", { paint = "hatch", xs = { { -0.18, 0.18 } } })
	end
	if t.hasBustle then
		Add(g, "blow-off panels", "ammunition in the bustle must vent upward, not into the crew", "bustle",
			Rect(t.rear + 0.32, t.roof, t.back - 0.12, t.roof + 0.025), "box", { paint = "hatch", xs = Pair(0.08, t.halfW - 0.42) })
	end
	if not d.casemate then Add(g, "lifting eyes", "the turret has to be craned off for repair", "turret",
		Rect(t.back + 0.04, t.roof, t.back + 0.14, t.roof + 0.07), "box", { paint = "metal", xs = Pair(t.halfW - 0.25, t.halfW - 0.17) }) end
	if d.req.coax then
		Add(g, "coaxial gun", "fires on infantry without spending a main round", "mantlet",
			Rect(t.front + 0.02, t.trunnionY + 0.07, t.front + 0.34, t.trunnionY + 0.12), "rod", { paint = "dark", x = -(d.gun.cal * 1.9) })
	end
	if (d.req.daysOut or 0) > 0 then
		local depth = min(0.45, 0.12 * d.req.daysOut)
		local z = t.hasBustle and t.rear or t.back
		Add(g, "stowage rack", "kit for " .. d.req.daysOut .. " days that does not fit inside", t.hasBustle and "bustle" or "turret",
			Rect(z - depth, t.base + 0.28, z - 0.035, t.roof - 0.12), "box",
			{ paint = "metal", xs = d.autoloader and Pair(0.24, t.halfW - 0.35) or { { -(t.halfW - 0.35), t.halfW - 0.35 } } })
	end
end

--- Everything else the vehicle must be able to do: be towed, refuelled, kept clean of its own mud, driven in traffic.
function Side.Fittings(d, g)
	local L, guard, roof = g.length, g.guard, g.roof
	if d.manned then TurretFittings(d, g) end
	if d.hullCrew > 1 then
		Add(g, "crew hatches", "each of the crew in the hull needs their own way out", "sponson",
			Rect(g.driverZ - 0.28, roof, g.driverZ + 0.28, roof + 0.05), "disc",
			{ paint = "hatch", discs = d.hullCrew > 2 and { { 0.68, 0.28 }, { -0.68, 0.28 } } or { { 0.68, 0.28 } } })
	end
	local function Plate(y) return L - g.lowerRun + (g.lowerRun - 0.06) * (y - g.floor) / (guard - g.floor) end -- the lower front plate
	Add(g, "front tow eyes", "a broken-down vehicle must be dragged home", "lower hull",
		{ { Plate(guard - 0.17), guard - 0.17 }, { Plate(guard - 0.17) + 0.11, guard - 0.17 }, { Plate(guard - 0.05) + 0.11, guard - 0.05 },
			{ Plate(guard - 0.05), guard - 0.05 } }, "box", { paint = "metal", xs = function(w) return Pair(w.tub - 0.3, w.tub - 0.18) end })
	Add(g, "rear tow eyes", "and pulled out backwards", "lower hull",
		Rect(-0.1, g.floor + 0.28, 0.02, g.floor + 0.4), "box", { paint = "metal", xs = function(w) return Pair(w.tub - 0.3, w.tub - 0.18) end })
	local fz = g.engine[1] + 0.02
	Add(g, "fuel filler caps", "refuelled from the deck", "sponson", Rect(fz, roof, fz + 0.12, roof + 0.025), "disc",
		{ paint = "metal", discs = function(w) return { { w.sponsonTop - 0.1, 0.06 }, { -(w.sponsonTop - 0.1), 0.06 } } end })
	if g.tracked then
		Add(g, "front mud flaps", "stop the tracks throwing mud over the driver's periscopes", "sponson",
			Rect(L, guard - 0.26, L + 0.03, g.noseY - 0.12), "box", { paint = "rubber", xs = function(w) return Pair(w.trackIn, w.trackOut) end })
		Add(g, "rear mud flaps", "keep dust off the men and vehicles behind", "sponson",
			Rect(-0.03, guard - 0.26, 0, guard + 0.03), "box", { paint = "rubber", xs = function(w) return Pair(w.trackIn, w.trackOut) end })
	elseif d.req.ground == "road" then
		-- ahead of anything the turret can swing into, standing on the slope there
		local gz = max(g.glacisZ + 0.05, g.turret.ringZ + (g.sweep or 0) + 0.06)
		local function Skin(z) return roof + (g.noseY - roof) * max(0, z - g.glacisZ) / (g.length - g.glacisZ) end
		Add(g, "driving mirrors", "road law: the driver must see behind in traffic", "sponson",
			{ { gz, Skin(gz) }, { gz + 0.05, Skin(gz + 0.05) }, { gz + 0.05, Skin(gz) + 0.32 }, { gz, Skin(gz) + 0.32 } }, "box", { paint = "dark", xs = function(w) return Pair(w.sponsonTop - 0.14, w.sponsonTop) end })
	end
	if g.bay and d.dismounts > 0 then
		Add(g, "door vision block", "the section looks before it steps out", "rear door",
			Rect(-0.065, roof - 0.35, -0.05, roof - 0.22), "box", { paint = "glass", xs = { { -0.15, 0.15 } } })
	end
end
