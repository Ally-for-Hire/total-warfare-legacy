-- A requirement is never one part's business. Here each one is turned into the pressures every later choice reads:
-- what a tonne costs, what bulk costs, what must be narrow, what must be carried.
local max, min = math.max, math.min

return function(brief)
	local b, w = {}, {}
	for k, v in pairs(brief) do b[k] = v end
	for k, v in pairs(brief.worth or {}) do w[k] = v end
	b.worth = w
	b.pace, b.range, b.soft = b.pace or 20, b.range or 450, b.soft or 0
	b.endurance = b.endurance or b.range >= 600
	-- a tonne costs more when the thing must be quick, cross weak bridges or stay on top of mud
	w.mass = (w.mass or 1) * (1 + max(0, b.pace - 20) / 20 + (b.bridge and 1 or 0) + b.soft * 0.6 + (b.rivers and 0.35 or 0))
	w.size = (w.size or 2) + (b.rail and 2 or 0)
	w.aware, w.life = w.aware or 6, w.life or 5
	-- sides lean to stop more for the same weight; flat module makers cannot, and people on benches need the room
	local method = b.builds and b.builds[1] or ""
	b.lean = (b.carries or 0) > 0 and 14 or (method:match("flat") or method:match("angled")) and 16 or 24
	if b.rail then b.half = min(b.half or 9, 1.6) end
	if b.bridge and b.front then b.front = b.front * 0.92 end
	return b
end
