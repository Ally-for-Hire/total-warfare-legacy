-- One brief in, one whole vehicle out: parts for drawing and facts for measuring what a requirement changed.
local Contents = dofile("dev/tools/vehsolve/contents.lua")
local Armour = dofile("dev/tools/vehsolve/armour.lua")
local Compose = dofile("dev/tools/vehsolve/compose.lua")
local Check = dofile("dev/tools/vehsolve/check.lua")
local Geom = dofile("dev/tools/vehsolve/geom.lua")
local Hull = dofile("dev/tools/vehsolve/hull.lua")
local Truck = dofile("dev/tools/vehsolve/truck.lua")
local Size = dofile("dev/tools/vehsolve/size.lua")
local Needs = dofile("dev/tools/vehsolve/needs.lua")

local function Judge(problem, arr, means, skin)
	local aware = arr.up == 3 and 1 or arr.up == 2 and 0.3 or 0
	local life = arr.up == 0 and 1 or arr.store == "carousel" and 0 or 0.7
	local w = problem.worth
	return w.aware * aware + w.life * life - w.mass * (skin.mass + skin.fab) - w.size * skin.frontal - 6 * (means.cost + arr.cost) * (1.2 - problem.money)
end

local function Solve(problem)
	local found = {}
	for _, arr in ipairs(Contents.ARRANGEMENTS) do
		-- what this country cannot man or build is not on the table
		if (arr.store == "belt") == (Contents.GUN[problem.gun].belt == true) and not (arr.up == 3 and problem.people < 0.5) and arr.cost <= problem.money then
			local boxes, ty, zt, gun = Contents.Place(arr, problem)
			for _, means in ipairs(Armour.MEANS) do
				local built = false
				for _, id in ipairs(problem.builds) do built = built or id == means.id end
				if built then
					local skin = Armour.Solve(boxes, problem, means)
					if skin then
						found[#found + 1] = { arr = arr, means = means, skin = skin, boxes = boxes, ty = ty, zt = zt, gun = gun,
							value = Judge(problem, arr, means, skin) }
					end
				end
			end
		end
	end
	table.sort(found, function(a, b) return a.value > b.value end)
	return found
end

--- { parts, facts, means, pack, turret = { made, win } or nil, loose = { names of floating parts } }
return function(asked)
	local problem = Needs(asked)
	local parts, facts = {}, {}
	local function Add(name, paint, planes, q)
		local body = Geom.Body(planes)
		if body then parts[#parts + 1] = { name = name, paint = Compose.PAINT[paint], body = body, planes = planes, q = q } end
	end
	local made, win
	local means, pack = "welded steel plate", ""
	if problem.mount == "truck" then
		Truck.Build(Add, problem)
		means = "pressed sheet on a ladder frame"
	else
		if problem.mount == "turret" then
			win = assert(Solve(problem)[1], problem.name .. ": nothing fits")
			made = Compose.Turret(win, problem)
			means, pack = win.means.id, made.pack
			assert(made.long >= made.wide - 1e-3, problem.name .. ": wider than long from above")
			assert(made.mantlet.wide >= 1.5 * 2 * win.gun.half - 1e-6, problem.name .. ": mantlet narrower than 1.5 gun widths")
			facts["turret length"], facts["turret width"], facts["turret roof"] = made.long, made.wide, made.roof
			facts["turret armour"], facts["crew layout"], facts["mantlet"] = made.skin.mass, win.arr.id, made.mantlet.id
		end
		local plan = Size.Plan(problem, made and math.min(1.1, made.wide / 2) or 0, made and made.skin.mass + made.mantlet.mass + made.weighs + 3 or 0.5)
		if made and plan.rise > 0 then
			problem.deck = plan.rise
			made = Compose.Turret(win, problem)
		end
		local ground = Hull.Build(Add, problem, plan, pack)
		for _, part in ipairs(made and made.parts or {}) do parts[#parts + 1] = part end
		-- stand it on the ground
		for _, part in ipairs(parts) do
			local planes = {}
			for i, p in ipairs(part.planes) do planes[i] = { n = p.n, h = p.h - p.n[2] * ground, cut = p.cut } end
			part.planes, part.body = planes, assert(Geom.Body(planes))
		end
		facts["engine place"] = plan.front and "front" or "back"
		facts["weight"], facts["hull length"], facts["hull width"] = plan.mass, plan.roofFront - plan.back, plan.wide
		facts["hull depth"], facts["track width"] = plan.depth, plan.track
		for key, value in pairs(plan.facts or {}) do facts[key] = value end
	end
	facts["armour method"], facts["add-on armour"] = means, pack
	return { parts = parts, facts = facts, means = means, pack = pack, made = made, win = win, loose = Check.Floating(parts) }
end
