-- The atlas of a real map, painted without the game: the survey dev/tools/bsp_survey.py read from the .bsp goes through
-- the same Lua the game runs, and the same painter writes an SVG.
--   luajit dev/tools/atlas_preview.lua <survey.txt> <mapname> <out.svg|out.html> [year] [width] [height] [houses]
-- houses: "Name:school,..." in order, when a server wrote its past with other sides fighting (its kept file lists them);
-- without it, TW's own three.
-- An .html plays every year itself (space: play or pause, arrows: step, click the timeline, hover a place).
local survey, map, out, year, W, H = arg[1], arg[2], arg[3], tonumber(arg[4]), tonumber(arg[5]) or 1600, tonumber(arg[6]) or 1000
if not out then print("usage: luajit dev/tools/atlas_preview.lua <survey.txt> <map> <out.svg> [year] [w] [h]") os.exit(2) end

TW = {}
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
math.Clamp = function(v, a, b) return v < a and a or v > b and b or v end
dofile("lua/tw/sh_nemesis.lua")
dofile("lua/tw/sh_factions.lua")
dofile("lua/tw/sh_atlas.lua")
dofile("lua/tw/sv_atlas_history.lua")
dofile("lua/tw/cl_atlas_draw.lua")
local A = TW.Atlas

local file = assert(io.open(survey))
local w, h, cell, minx, miny = file:read("*n", "*n", "*n", "*n", "*n")
file:read("*l")
local grid = A.Grid(w, h, cell, minx, miny)
for i = 1, w * h do
	local z, wet = file:read("*l"):match("^(%S+) (%d)")
	grid.Z[i] = z ~= "-" and tonumber(z) or false
	grid.Wet[i] = wet == "1"
end
file:close()

local atlas = assert(A.Read(grid, map), "no ground to fight on")
local houses = A.DefaultHouses()
if arg[7] then
	houses = {}
	for name, school in arg[7]:gmatch("([^,:]+):(%a+)") do houses[#houses + 1] = { Name = name, School = school, R = 150, G = 150, B = 150 } end
end
local history = A.Write(atlas, houses, A.Hash(map))

local view = A.View(atlas, history)
view.Title = "THE ATLAS OF " .. map:upper()
view.Sheet = A.Sheet(grid)
view.Year = year or view.LastYear
view.L = { arrival = "The arrival", now = "Today", nowShort = "now", year = "Year %d", more = "and %d more", quiet = "A quiet year.", before = "Before this" }

local SIZE = { title = 28, head = 18, place = 16, body = 15, small = 13 }
local parts
local function Add(t) parts[#parts + 1] = t end
local function Escape(t) return (t:gsub("&", "&amp;"):gsub("<", "&lt;")) end
local canvas = {}
function canvas.Rect(x, y, rw, rh, r, g, b, a)
	Add(('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="rgb(%d,%d,%d)"%s/>'):format(x, y, rw + (a == 255 and 0.4 or 0),
		rh + (a == 255 and 0.4 or 0), r, g, b, a == 255 and "" or (' fill-opacity="%.2f"'):format(a / 255)))
end
function canvas.Line(x1, y1, x2, y2, r, g, b, a)
	Add(('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="rgb(%d,%d,%d)" stroke-opacity="%.2f" stroke-linecap="round"/>'):format(x1, y1, x2, y2, r, g, b, a / 255))
end
function canvas.Width(text, font) return #text * SIZE[font] * (font == "place" and 0.56 or 0.47) end
function canvas.Text(text, x, y, font, r, g, b, a, align)
	Add(('<text x="%.1f" y="%.1f" font-size="%d" fill="rgb(%d,%d,%d)" fill-opacity="%.2f" text-anchor="%s"%s>%s</text>'):format(
		x, y + SIZE[font] * 0.82, SIZE[font], r, g, b, a / 255, align == 1 and "middle" or align == 2 and "end" or "start",
		(font == "title" or font == "head" or font == "place") and ' font-weight="bold"' or "", Escape(text)))
end

-- One painted year as an SVG, each place carrying its story as a tooltip.
local function Svg(y)
	parts, view.Year = {}, y
	local at = A.Paint(canvas, view, W, H)
	for i, place in ipairs(view.Places) do
		local story = { A.Names(view)[i] }
		for _, e in ipairs(history.Events) do if e.P == i and e.Y <= y then story[#story + 1] = e.Y .. ": " .. e.T end end
		while #story > 13 do table.remove(story, 2) end
		Add(('<circle cx="%.1f" cy="%.1f" r="14" fill="#000" fill-opacity="0"><title>%s</title></circle>'):format(
			at.Map[1] + (place.X + 0.5) * at.Map[3], at.Map[2] + (view.Grid.H - place.Y - 0.5) * at.Map[3], Escape(table.concat(story, "\n"))))
	end
	return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" font-family="Georgia, \'Times New Roman\', serif">'):format(W, H)
		.. table.concat(parts, "\n") .. "</svg>"
end

local file = assert(io.open(out, "w"))
if out:match("%.html$") then
	file:write([[<!doctype html><meta charset="utf-8"><title>The Atlas of ]], map, [[</title><style>
html,body{margin:0;background:#261e18;height:100%}div.y{display:none;height:100vh}div.y.on{display:block}svg{width:100%;height:100%}
</style>]])
	for y = 0, view.LastYear do file:write('<div class="y">', Svg(y), "</div>\n") end
	file:write([[<script>
const years=[...document.querySelectorAll('.y')];let y=0,timer=null;
function show(n){y=(n+years.length)%years.length;years.forEach((d,i)=>d.classList.toggle('on',i===y))}
function play(){if(timer){clearInterval(timer);timer=null;return}timer=setInterval(()=>{if(y>=years.length-1){play();return}show(y+1)},2200)}
addEventListener('keydown',e=>{if(e.key===' '){e.preventDefault();play()}if(e.key==='ArrowRight')show(y+1);if(e.key==='ArrowLeft')show(y-1)});
addEventListener('click',e=>{const b=years[y].querySelector('svg').getBoundingClientRect(),k=Math.min(b.width/]], W, [[,b.height/]], H, [[);
const x=(e.clientX-(b.width-]], W, [[*k)/2)/k,yy=(e.clientY-(b.height-]], H, [[*k)/2)/k;
if(yy>]], H, [[-70){if(x<80)play();else show(Math.round((x-88)/(]], W, [[-120)*(years.length-1)))}});
show(0);play();
</script>]])
else
	file:write(Svg(year or view.LastYear))
end
file:close()
print(("%s: %d places, %d events, %d years -> %s"):format(map, #atlas.Places, #history.Events, view.LastYear, out))
