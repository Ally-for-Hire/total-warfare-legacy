-- The atlas, painted: an old survey sheet of the map with its houses' ground washed over it year by year. All drawing
-- goes through a canvas of four calls, so the game (cl_atlas.lua) and the offline preview (dev/tools/atlas_preview.lua)
-- paint the same sheet:
--   c.Rect(x, y, w, h, r, g, b, a)    c.Line(x1, y1, x2, y2, r, g, b, a)
--   c.Text(text, x, y, font, r, g, b, a, align)  -- align 0 left, 1 centre, 2 right; y is the top
--   c.Width(text, font)
-- Fonts: "title", "head", "place", "body", "small".
TW = TW or {}
local A = TW.Atlas

local floor, min, max, abs, sin, cos, atan2 = math.floor, math.min, math.max, math.abs, math.sin, math.cos, math.atan2 or math.atan

local PAPER, INK, FADED = { 214, 200, 166 }, { 52, 38, 28 }, { 112, 92, 68 }
local WATER, DEEP, VOID = { 120, 156, 164 }, { 90, 128, 144 }, { 38, 30, 24 }
local RED = { 138, 38, 30 }
A.LINE = { title = 30, head = 20, place = 17, body = 16, small = 14 }

local function Mix(a, b, t) return a + (b - a) * t end

--- Turns a view's heights and land into the sheet's runs and borders, once: { Runs = { { x, y, n, r, g, b } },
--- Contours = { { x1, y1, x2, y2 } }, in cell units with north up.
function A.Sheet(g)
	local wValue, hValue = g.W, g.H
	local lo, hi = 1e9, -1e9
	for i = 1, wValue * hValue do
		local z = g.Z[i]
		if z then lo, hi = min(lo, z), max(hi, z) end
	end
	if hi <= lo then hi = lo + 1 end
	-- the sheet's bands follow where the ground is, not the tallest tower
	local sorted = {}
	for i = 1, wValue * hValue do if g.Z[i] then sorted[#sorted + 1] = g.Z[i] end end
	table.sort(sorted)
	local top = sorted[max(1, floor(#sorted * 0.97))] or hi
	local step = max(24, (top - lo) / 9)
	local function Z(x, y) local i = A.Index(g, x, y) return i and g.Z[i] end
	local runs, contours = {}, {}
	for row = 0, hValue - 1 do
		local y = hValue - 1 - row
		local run
		for x = 0, wValue - 1 do
			local i = y * wValue + x + 1
			local z = g.Z[i]
			local r, gg, b
			if not z then r, gg, b = VOID[1], VOID[2], VOID[3]
			elseif g.Wet[i] then
				local shore = false
				for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
					local j = A.Index(g, x + d[1], y + d[2])
					if j and not g.Wet[j] then shore = true end
				end
				local c = shore and WATER or DEEP
				r, gg, b = c[1], c[2], c[3]
			else
				-- hill shading with the sun in the north-west, then a slow darkening with height
				local dx = ((Z(x + 1, y) or z) - (Z(x - 1, y) or z)) / (2 * g.Cell)
				local dy = ((Z(x, y + 1) or z) - (Z(x, y - 1) or z)) / (2 * g.Cell)
				local light = max(-1, min(1, (dx - dy) * 1.6))
				local high = max(0, min(1, (z - lo) / max(1, top - lo)))
				local t = 0.06 + high * 0.3 - light * 0.28
				if t >= 0 then r, gg, b = Mix(PAPER[1], INK[1], t), Mix(PAPER[2], INK[2], t), Mix(PAPER[3], INK[3], t)
				else r, gg, b = Mix(PAPER[1], 244, -t * 2), Mix(PAPER[2], 234, -t * 2), Mix(PAPER[3], 205, -t * 2) end
				-- anything standing far above the land beside it is drawn as a block in ink
				local low = min(Z(x + 1, y) or z, Z(x - 1, y) or z, Z(x, y + 1) or z, Z(x, y - 1) or z)
				if z > top + step or z - low > A.Climb(g) * 3 then r, gg, b = Mix(r, INK[1], 0.45), Mix(gg, INK[2], 0.45), Mix(b, INK[3], 0.45) end
			end
			r, gg, b = floor(r / 6) * 6, floor(gg / 6) * 6, floor(b / 6) * 6
			if run and run[4] == r and run[5] == gg and run[6] == b then run[3] = run[3] + 1
			else run = { x, row, 1, r, gg, b } runs[#runs + 1] = run end
			if z and not g.Wet[i] then
				local band = floor((z - lo) / step)
				local e, s = Z(x + 1, y), Z(x, y - 1)
				if e and floor((e - lo) / step) ~= band then contours[#contours + 1] = { x + 1, row, x + 1, row + 1 } end
				if s and floor((s - lo) / step) ~= band then contours[#contours + 1] = { x, row + 1, x + 1, row + 1 } end
			end
		end
	end
	return { Runs = runs, Contours = contours }
end

local function Wrap(c, text, font, width)
	local lines, line = {}, ""
	for word in text:gmatch("%S+") do
		local try = line == "" and word or line .. " " .. word
		if c.Width(try, font) > width and line ~= "" then
			lines[#lines + 1], line = line, word
		else
			line = try
		end
	end
	if line ~= "" then lines[#lines + 1] = line end
	return lines
end
A.Wrap = Wrap -- the walker's marker (cl_atlas.lua) breaks its lines the same way

local function Frame(c, x, y, w, h, col, a)
	c.Rect(x, y, w, 1, col[1], col[2], col[3], a or 255) c.Rect(x, y + h - 1, w, 1, col[1], col[2], col[3], a or 255)
	c.Rect(x, y, 1, h, col[1], col[2], col[3], a or 255) c.Rect(x + w - 1, y, 1, h, col[1], col[2], col[3], a or 255)
end

local function Owners(view) return view.Owners[view.Year + 1] or {} end

local function HouseColor(view, i)
	local h = view.Houses[i]
	if h then return h.R, h.G, h.B end
	return FADED[1], FADED[2], FADED[3]
end

-- Ground held, washed in the holder's colour, and the frontiers inked over it.
local function Territory(c, view, mx, my, k)
	local g, land, owner = view.Grid, view.Land, Owners(view)
	local wValue, hValue = g.W, g.H
	local function Holder(x, y)
		local i = A.Index(g, x, y)
		if not i or not g.Z[i] or g.Wet[i] then return nil end
		return owner[land[i] or 0] or 0
	end
	for row = 0, hValue - 1 do
		local y, start, held = hValue - 1 - row, 0, nil
		for x = 0, wValue do
			local h = x < wValue and Holder(x, y) or nil
			if h ~= held then
				if held and held > 0 then
					local r, gg, b = HouseColor(view, held)
					c.Rect(mx + start * k, my + row * k, (x - start) * k, k, r, gg, b, 74)
				end
				start, held = x, h
			end
		end
	end
	for y = 0, hValue - 1 do
		for x = 0, wValue - 1 do
			local i = y * wValue + x + 1
			local p = g.Z[i] and not g.Wet[i] and land[i]
			if p then
				local row = hValue - 1 - y
				for side, d in ipairs({ { 1, 0 }, { 0, -1 } }) do
					local j = A.Index(g, x + d[1], y + d[2])
					local q = j and g.Z[j] and not g.Wet[j] and land[j]
					if q and q ~= p then
						local a, b = owner[p] or 0, owner[q] or 0
						local front = a ~= b
						local x1, y1, x2, y2
						if side == 1 then x1, y1, x2, y2 = mx + (x + 1) * k, my + row * k, mx + (x + 1) * k, my + (row + 1) * k
						else x1, y1, x2, y2 = mx + x * k, my + (row + 1) * k, mx + (x + 1) * k, my + (row + 1) * k end
						c.Line(x1, y1, x2, y2, INK[1], INK[2], INK[3], front and 235 or 55)
						if front then c.Line(x1 + 1, y1 + 1, x2 + 1, y2 + 1, INK[1], INK[2], INK[3], 150) end
					end
				end
			end
		end
	end
end

local function PlacePoint(view, place, mx, my, k)
	return mx + (place.X + 0.5) * k, my + (view.Grid.H - place.Y - 0.5) * k
end

-- An army's march: an arrow from where it set out to where it fought, bowed so two marches between two places part.
local function Arrow(c, x1, y1, x2, y2, r, g, b)
	local dx, dy = x2 - x1, y2 - y1
	local mx, my = (x1 + x2) / 2 - dy * 0.14, (y1 + y2) / 2 + dx * 0.14
	local px, py = x1, y1
	for i = 1, 14 do
		local t = i / 16
		local u = 1 - t
		local x, y = u * u * x1 + 2 * u * t * mx + t * t * x2, u * u * y1 + 2 * u * t * my + t * t * y2
		for o = -1, 1 do c.Line(px + o, py, x + o, y, r, g, b, 215) end
		px, py = x, y
	end
	local a = atan2(py - my, px - mx)
	for _, turn in ipairs({ 2.6, -2.6 }) do
		for o = -1, 1 do c.Line(px + o, py, px + cos(a + turn) * 11 + o, py + sin(a + turn) * 11, r, g, b, 230) end
	end
end

local function Cross(c, x, y, s, col)
	for o = -1, 1 do
		c.Line(x - s + o, y - s, x + s + o, y + s, col[1], col[2], col[3], 255)
		c.Line(x + s + o, y - s, x - s + o, y + s, col[1], col[2], col[3], 255)
	end
end

local function Named(c, text, x, y, font, col)
	for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { 1, 1 } }) do
		c.Text(text, x + d[1], y + d[2], font, PAPER[1], PAPER[2], PAPER[3], 220, 1)
	end
	c.Text(text, x, y, font, col[1], col[2], col[3], 255, 1)
end

-- Where a place's name goes: under its mark, else over it or to a side, wherever no earlier name is.
local function Label(c, taken, text, x, y, mx, my, mw, mh)
	local wide, tall = c.Width(text, "place"), A.LINE.place
	local half = wide / 2
	local tries = { { x, y + 8 }, { x, y - tall - 24 }, { x + half + 12, y - tall / 2 }, { x - half - 12, y - tall / 2 }, { x, y + 8 + tall } }
	local best, bx, by
	for _, t in ipairs(tries) do
		local nx = max(mx + half + 2, min(mx + mw - half - 2, t[1]))
		local ny = max(my + 2, min(my + mh - tall - 2, t[2]))
		local over = 0
		for _, o in ipairs(taken) do
			local ox = min(nx + half, o[1] + o[3]) - max(nx - half, o[1])
			local oy = min(ny + tall, o[2] + o[4]) - max(ny, o[2])
			if ox > 0 and oy > 0 then over = over + ox * oy end
		end
		if not best or over < best then best, bx, by = over, nx, ny end
		if over == 0 then break end
	end
	taken[#taken + 1] = { bx - half, by, wide, tall }
	return bx, by
end

local function Capital(text) return text:sub(1, 1):upper() .. text:sub(2) end

local function Map(c, view, mx, my, k)
	local g = view.Grid
	c.Rect(mx - 8, my - 8, g.W * k + 16, g.H * k + 16, PAPER[1], PAPER[2], PAPER[3], 255)
	for _, r in ipairs(view.Sheet.Runs) do c.Rect(mx + r[1] * k, my + r[2] * k, r[3] * k, k, r[4], r[5], r[6], 255) end
	for _, l in ipairs(view.Sheet.Contours) do c.Line(mx + l[1] * k, my + l[2] * k, mx + l[3] * k, my + l[4] * k, INK[1], INK[2], INK[3], 58) end
	Territory(c, view, mx, my, k)
	Frame(c, mx - 4, my - 4, g.W * k + 8, g.H * k + 8, INK, 200)
	Frame(c, mx - 8, my - 8, g.W * k + 16, g.H * k + 16, INK, 255)
	local year = view.Year
	local fought = {}
	for _, e in ipairs(view.Events) do
		if e.Y == year and e.P and (e.K == "battle" or e.K == "repulse" or e.K == "claim") then
			local to = view.Places[e.P]
			if e.From and view.Places[e.From] then
				local x1, y1 = PlacePoint(view, view.Places[e.From], mx, my, k)
				local x2, y2 = PlacePoint(view, to, mx, my, k)
				local r, gg, b = HouseColor(view, e.H)
				Arrow(c, x1, y1, x2, y2 - 14, floor(r * 0.62), floor(gg * 0.62), floor(b * 0.62))
			end
			if e.K ~= "claim" then fought[e.P] = true end
		end
	end
	local taken, names = {}, A.Names(view)
	for _, place in ipairs(view.Places) do -- no name may cover a mark
		local x, y = PlacePoint(view, place, mx, my, k)
		taken[#taken + 1] = { x - 8, y - 8, 17, 17 }
	end
	for i, place in ipairs(view.Places) do
		local x, y = PlacePoint(view, place, mx, my, k)
		local holder = Owners(view)[i]
		local r, gg, b = HouseColor(view, holder)
		c.Rect(x - 6, y - 6, 13, 13, INK[1], INK[2], INK[3], 255)
		c.Rect(x - 4, y - 4, 9, 9, holder and r or PAPER[1], holder and gg or PAPER[2], holder and b or PAPER[3], 255)
		if fought[i] then Cross(c, x, y - 16, 7, RED) end
		local name = Capital(names[i])
		local nx, ny = Label(c, taken, name, x, y, mx, my, g.W * k, g.H * k)
		Named(c, name, nx, ny, "place", view.Hover == i and RED or INK)
	end
	if view.You then
		local x, y = mx + view.You[1] * k, my + (g.H - view.You[2]) * k
		if x >= mx and y >= my and x <= mx + g.W * k and y <= my + g.H * k then
			c.Rect(x - 4, y - 4, 9, 9, RED[1], RED[2], RED[3], 255)
			Named(c, "you", x, y - 22, "small", RED)
		end
	end
end

-- The margin: the houses, then this year as the chronicle has it (or the hovered place's whole story).
local function Margin(c, view, x, y, w, h)
	c.Rect(x, y, w, h, PAPER[1], PAPER[2], PAPER[3], 255)
	Frame(c, x + 4, y + 4, w - 8, h - 8, INK, 200)
	local px, py, inner = x + 18, y + 16, w - 36
	local held = {}
	for _, o in pairs(Owners(view)) do held[o] = (held[o] or 0) + 1 end
	for i, house in ipairs(view.Houses) do
		c.Rect(px, py + 4, 12, 12, house.R, house.G, house.B, 255)
		Frame(c, px, py + 4, 12, 12, INK)
		c.Text(house.Name, px + 20, py, "head", INK[1], INK[2], INK[3], 255, 0)
		c.Text((held[i] or 0) .. " / " .. #view.Places, px + inner, py + 2, "body", INK[1], INK[2], INK[3], 255, 2)
		py = py + A.LINE.head + 2
		c.Rect(px, py, inner, 4, FADED[1], FADED[2], FADED[3], 60)
		c.Rect(px, py, floor(inner * (held[i] or 0) / #view.Places), 4, house.R, house.G, house.B, 255)
		py = py + 8
		if house.Chief and house.Chief ~= "" then
			c.Text(house.Chief, px, py, "small", FADED[1], FADED[2], FADED[3], 255, 0)
			py = py + A.LINE.small + 6
		end
	end
	c.Rect(px, py + 2, inner, 1, INK[1], INK[2], INK[3], 180)
	py = py + 10
	local title, list = nil, {}
	if view.Hover then
		title = Capital(A.Names(view)[view.Hover])
		for _, e in ipairs(view.Events) do if e.P == view.Hover then list[#list + 1] = e end end
	else
		title = view.Year == 0 and view.L.arrival or view.Year > view.Years and view.L.now or view.L.year:format(view.Year)
		for _, e in ipairs(view.Events) do if e.Y == view.Year then list[#list + 1] = e end end
	end
	c.Text(title, px, py, "title", RED[1], RED[2], RED[3], 255, 0)
	py = py + A.LINE.title + 8
	-- newest first when a place tells its story; what does not fit is counted, never cut mid-line
	local from, to, stepd = 1, #list, 1
	if view.Hover then from, to, stepd = #list, 1, -1 end
	local shown = 0
	for n = from, to, stepd do
		local e = list[n]
		local lines = Wrap(c, e.T, "body", inner - 14)
		if py + #lines * A.LINE.body > y + h - 34 then break end
		local col = (e.K == "death" or e.K == "betrayal") and RED or (e.K == "reborn" or e.K == "name") and FADED or INK
		if e.H then
			local r, gg, b = HouseColor(view, e.H)
			c.Rect(px, py + 5, 6, 6, r, gg, b, 255)
		end
		for _, line in ipairs(lines) do
			c.Text(line, px + 14, py, "body", col[1], col[2], col[3], 255, 0)
			py = py + A.LINE.body
		end
		py, shown = py + 6, shown + 1
	end
	if #list == 0 then c.Text(view.L.quiet, px + 14, py, "body", FADED[1], FADED[2], FADED[3], 255, 0) py = py + A.LINE.body + 6 end
	if not view.Hover and shown == #list and view.Year > 0 then -- what led here, faded
		if py + 60 < y + h then
			py = py + 8
			c.Text(view.L.before, px, py, "head", FADED[1], FADED[2], FADED[3], 255, 0)
			py = py + A.LINE.head + 8
		end
		for n = #view.Events, 1, -1 do
			local e = view.Events[n]
			if e.Y < view.Year then
				local lines = Wrap(c, e.T, "small", inner - 14)
				if py + #lines * A.LINE.small > y + h - 14 then break end
				c.Text(tostring(e.Y), px, py, "small", FADED[1], FADED[2], FADED[3], 190, 0)
				for _, line in ipairs(lines) do
					c.Text(line, px + 20, py, "small", FADED[1], FADED[2], FADED[3], 255, 0)
					py = py + A.LINE.small
				end
				py = py + 5
			end
		end
	end
	if shown < #list then c.Text(view.L.more:format(#list - shown), px + 14, y + h - 28, "small", FADED[1], FADED[2], FADED[3], 255, 0) end
end

local function Timeline(c, view, x, y, w, h)
	c.Rect(x, y, w, h, PAPER[1], PAPER[2], PAPER[3], 255)
	Frame(c, x + 3, y + 3, w - 6, h - 6, INK, 200)
	local play = { x + 12, y + 10, h - 20, h - 20 }
	Frame(c, play[1], play[2], play[3], play[4], INK)
	if view.Playing then
		c.Rect(play[1] + play[3] * 0.3, play[2] + play[4] * 0.25, play[3] * 0.14, play[4] * 0.5, INK[1], INK[2], INK[3], 255)
		c.Rect(play[1] + play[3] * 0.56, play[2] + play[4] * 0.25, play[3] * 0.14, play[4] * 0.5, INK[1], INK[2], INK[3], 255)
	else
		for i = 0, floor(play[3] * 0.4) do
			local half = (1 - i / (play[3] * 0.4)) * play[4] * 0.26
			c.Line(play[1] + play[3] * 0.32 + i, play[2] + play[4] / 2 - half, play[1] + play[3] * 0.32 + i, play[2] + play[4] / 2 + half, INK[1], INK[2], INK[3], 255)
		end
	end
	local last = view.LastYear
	local left, right, mid = x + h + 16, x + w - 24, y + h * 0.56
	local count = {}
	for _, e in ipairs(view.Events) do count[e.Y] = (count[e.Y] or 0) + 1 end
	c.Rect(left, mid, right - left, 2, INK[1], INK[2], INK[3], 255)
	for year = 0, last do
		local tx = left + (right - left) * year / max(1, last)
		-- the height of each mark is how much happened that year
		local tall = min(h * 0.34, 3 + (count[year] or 0) * 3)
		c.Rect(tx - 2, mid - tall, 4, tall, FADED[1], FADED[2], FADED[3], 190)
		c.Rect(tx - 1, mid - 3, 2, 8, INK[1], INK[2], INK[3], 255)
		local label = year > view.Years and view.L.nowShort or tostring(year)
		c.Text(label, tx, mid + 8, "small", INK[1], INK[2], INK[3], 255, 1)
		if year == view.Year then
			c.Rect(tx - 5, mid - h * 0.38, 11, h * 0.38 + 5, RED[1], RED[2], RED[3], 200)
		end
	end
	return play, { left, y, right - left, h }
end

--- Paints the whole sheet into a w x h area at (0, 0) and returns where things are, for the mouse:
--- { Map = { x, y, cell }, Play = { x, y, w, h }, Time = { x, y, w, h } }.
function A.Paint(c, view, w, h)
	c.Rect(0, 0, w, h, VOID[1], VOID[2], VOID[3], 255)
	local bar = 64
	local side = max(300, floor(w * 0.31))
	local k = min((w - side - 48) / view.Grid.W, (h - bar - 76) / view.Grid.H)
	local mapW, mapH = view.Grid.W * k, view.Grid.H * k
	local mx, my = floor((w - side - mapW) / 2), floor(48 + (h - bar - 60 - mapH) / 2)
	c.Text(view.Title, (w - side) / 2, 8, "title", PAPER[1], PAPER[2], PAPER[3], 255, 1)
	Map(c, view, mx, my, k)
	Margin(c, view, w - side - 8, 8, side, h - bar - 20)
	local play, time = Timeline(c, view, 8, h - bar - 4, w - 16, bar)
	return { Map = { mx, my, k }, Play = play, Time = time }
end

--- The place nearest the mouse on the map, within reach, or nil.
function A.PlaceUnder(view, at, x, y)
	local mx, my, k = at.Map[1], at.Map[2], at.Map[3]
	local best, dist = nil, 26 * 26
	for i, place in ipairs(view.Places) do
		local px, py = PlacePoint(view, place, mx, my, k)
		local d = (x - px) ^ 2 + (y - py) ^ 2
		if d < dist then best, dist = i, d end
	end
	return best
end

--- The year under x on the timeline.
function A.YearAt(view, at, x)
	local t = at.Time
	return max(0, min(view.LastYear, floor((x - t[1]) / t[3] * view.LastYear + 0.5)))
end
