-- Dev probe (tw_live_report ford): a river's depth across the map. Along north-south lines every 1600 u of x, from y Y0
-- to Y1, every 64 u: the top surface (any solid or water), the bed under water, and whether a deck (a solid surface
-- above water) spans it. -> data/tw_live/ford.json: per line, the deepest water and the widest wet run.
local Y0, Y1, STEP = -12000, 0, 64
local lines = {}
local function Down(x, y, mask)
	local tr = util.TraceLine({ start = Vector(x, y, 3000), endpos = Vector(x, y, -3000), mask = mask })
	return tr.Hit and not tr.StartSolid and tr.HitPos.z or nil
end
for x = -15200, 15200, 1600 do
	local deepest, run, widest, decks = 0, 0, 0, 0
	for y = Y0, Y1, STEP do
		local top = Down(x, y, bit.bor(MASK_SOLID_BRUSHONLY, MASK_WATER))
		local bed = Down(x, y, MASK_SOLID_BRUSHONLY)
		local wet = top and bed and top - bed > 2 and bit.band(util.PointContents(Vector(x, y, top - 1)), CONTENTS_WATER) ~= 0
		if top and bed and not wet and bit.band(util.PointContents(Vector(x, y, bed - 40)), CONTENTS_WATER) ~= 0 then decks = decks + 1 end
		if wet then run = run + STEP deepest = math.max(deepest, top - bed) widest = math.max(widest, run) else run = 0 end
	end
	lines[#lines + 1] = { X = x, Deepest = math.floor(deepest), WidestWet = widest, DeckSamples = decks }
end
file.CreateDir("tw_live")
file.Write("tw_live/ford.json", util.TableToJSON(lines, true))
MsgN("[TW-live] ford probe: " .. #lines .. " lines written to data/tw_live/ford.json")
