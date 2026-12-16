-- The hull's body: a side outline, a cross-section and a plan, each cutting the other two, so no face is the child of
-- one view. The side lean is the turret's too, the nose is cut for the arc shots come from, the deck rises for the engine.
local Shell = {}
local Parts = dofile("dev/tools/vehsolve/parts.lua")

local cos, max, min, rad, sin, tan = math.cos, math.max, math.min, math.rad, math.sin, math.tan
local P, Prism = Parts.P, Parts.Prism

local function With(planes, more)
	for _, p in ipairs(more) do planes[#planes + 1] = p end
	return planes
end

function Shell.Build(add, brief, plan, nose)
	local w, H, back, zr, sill, rise = plan.wide / 2, plan.depth, plan.back, plan.roofFront, plan.sill, plan.rise
	local lean, L = brief.lean or 0, rad(brief.lean or 0)
	local beak = sill + min(0.16, -sill * 0.3) -- the front plate stops short of the sponson: a flat beak takes the knocks
	local fall, crest = plan.fall, plan.crest
	local tip = zr + (nose - zr) * ((beak + fall) / (sill + fall))
	-- cross-section: both sides lean in above the sponson
	local function Sides()
		return { P(cos(L), sin(L), 0, cos(L) * w + sin(L) * sill), P(-cos(L), sin(L), 0, cos(L) * w + sin(L) * sill) }
	end
	-- plan: the nose corners are turned to face the shots that come from off the bow
	local turn = rad(min(40, max(0, (brief.arc or 60) - 30) * 0.4))
	local function Corners()
		if turn < rad(8) then return {} end
		local x, z = w - min(0.55, w * 0.35), tip
		return { P(sin(turn), 0, cos(turn), sin(turn) * x + cos(turn) * z), P(-sin(turn), 0, cos(turn), sin(turn) * x + cos(turn) * z) }
	end
	local split = plan.split
	local function Cut(n, h) local p = P(0, 0, n, h) p.cut = true return p end
	local front = With(Prism({ { split or back, sill }, { tip, sill }, { tip, beak }, { zr, -fall }, { crest, 0 }, { split or back, 0 } }, -w, w), Sides())
	With(front, Corners())
	if split then
		for i, p in ipairs(front) do if p.n[3] < -0.99 then front[i] = Cut(-1, -split) end end
	end
	add("hull", "armour", front, 1)
	if split then
		-- the engine stands taller than the crew's deck: a ramp up to it, and the top rear corner cut off
		local rear = With(Prism({ { back, sill }, { split, sill }, { split, 0 }, { split - 0.4, rise }, { back + 0.22, rise }, { back, rise - 0.24 } }, -w, w), Sides())
		for i, p in ipairs(rear) do if p.n[3] > 0.99 then rear[i] = Cut(1, split) end end
		add("engine deck", "armour", rear, 1)
	end
	-- the lower hull draws back at both ends round the end wheels
	local tub = brief.roads and w - 0.42 or w - plan.track - 0.04
	local chin = nose - (sill + H) * 0.75
	local low = Prism({ { back + (sill + H) * 0.5, -H }, { chin, -H }, { tip, sill }, { back, sill } }, -tub, tub)
	-- a floor that must shrug off mines is a shallow vee
	if brief.people >= 0.7 and (brief.carries or 0) > 0 then
		local v = rad(22)
		With(low, { P(sin(v), -cos(v), 0, cos(v) * H), P(-sin(v), -cos(v), 0, cos(v) * H) })
	end
	add("lower hull", "armour", low)
	-- fenders run out over the end wheels and turn down, to keep mud off the glass and the crew
	if not brief.roads then
		for _, s in ipairs({ -1, 1 }) do
			local x0, x1 = min(s * tub, s * w), max(s * tub, s * w)
			add("front fender", "plate", Prism({ { tip - 0.05, sill + 0.05 }, { tip + 0.3, sill - 0.06 }, { tip + 0.3, sill - 0.11 }, { tip - 0.05, sill } }, x0, x1))
			add("rear fender", "plate", Prism({ { back + 0.05, sill + 0.05 }, { back - 0.28, sill - 0.08 }, { back - 0.28, sill - 0.13 }, { back + 0.05, sill } }, x0, x1))
		end
	end
	return tip, tub, chin
end

return Shell
