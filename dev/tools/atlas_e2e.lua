-- The atlas's engine-facing files run whole, without the game: traces are answered from a survey read off the map's
-- .bsp (dev/tools/bsp_survey.py), the net library is a queue, and surface and vgui count what they are asked to draw.
-- Server build -> a player asks -> client unpacks and paints every year -> the player walks and is told where.
--   luajit dev/tools/atlas_e2e.lua <survey.txt> <mapname>
-- Exit 0 only when every step ran. It checks that the Lua holds together, not how GMod draws or traces.

local survey, map = arg[1], arg[2]
if not map then print("usage: luajit dev/tools/atlas_e2e.lua <survey.txt> <map>") os.exit(2) end

local file_ = assert(io.open(survey))
local W, H, CELL, MINX, MINY = file_:read("*n", "*n", "*n", "*n", "*n")
file_:read("*l")
local Z, Wet = {}, {}
for i = 1, W * H do
	local z, wet = file_:read("*l"):match("^(%S+) (%d)")
	Z[i], Wet[i] = z ~= "-" and tonumber(z) or false, wet == "1"
end
file_:close()

-- A stand-in engine ----------------------------------------------------------------------------------------------------
local Now = 0
function CurTime() return Now end
function RealTime() return Now end
SysTime = os.clock
local V = {}
V.__index = V
function Vector(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
V.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__mul = function(a, k) return Vector(a.x * k, a.y * k, a.z * k) end
function V:Length2D() return math.sqrt(self.x * self.x + self.y * self.y) end
function V:GetNormalized() local n = math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z) return self * (1 / math.max(n, 1e-6)) end
function V:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function LerpVector(t, a, b) return a + (b - a) * t end
function FrameTime() return 0.1 end
local Yaw = 0
function Angle(_, y) return { Forward = function() return Vector(math.cos(math.rad(y)), math.sin(math.rad(y)), 0) end } end
function EyeAngles() return { y = Yaw } end
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
color_white = Color(255, 255, 255)
function IsValid(v) return v ~= nil and v.Gone ~= true end
function MsgN(text) print(text) end
SERVER, CLIENT = true, false
MASK_SOLID_BRUSHONLY, MASK_WATER = 1, 2
TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER, TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP = 0, 1, 2, 3
MOUSE_LEFT, KEY_LEFT, KEY_RIGHT, KEY_SPACE = 107, 89, 91, 65
math.Clamp = function(v, a, b) return v < a and a or v > b and b or v end
game = { GetMap = function() return map end, GetWorld = function()
	local low, high = 1e9, -1e9
	for _, z in ipairs(Z) do if z then low, high = math.min(low, z), math.max(high, z) end end
	return { GetModelBounds = function() return Vector(MINX, MINY, low - 512), Vector(MINX + W * CELL, MINY + H * CELL, high + 4096) end }
end }
ents = { FindByClass = function() return {} end }
util = { AddNetworkString = function() end }
function util.TraceLine(t)
	local o = t.output
	o.Fraction, o.HitPos = 1, t.endpos
	local x, y = math.floor((t.start.x - MINX) / CELL), math.floor((t.start.y - MINY) / CELL)
	local i = x >= 0 and y >= 0 and x < W and y < H and y * W + x + 1
	o.Hit, o.HitSky, o.StartSolid = false, false, false
	if not i or not Z[i] then return end
	local ground = Z[i]
	if t.mask == MASK_WATER then
		if Wet[i] then o.Hit, o.HitPos = true, Vector(t.start.x, t.start.y, ground) end
		return
	end
	if Wet[i] then ground = ground - 200 end -- the lake bed under the surface the survey recorded
	if ground <= t.start.z and ground >= t.endpos.z then o.Hit, o.HitPos = true, Vector(t.start.x, t.start.y, ground) end
end
-- JSON and compression are the engine's own: here a table travels as a ticket to a deep copy.
local Tickets = {}
local function Copy(v) if type(v) ~= "table" then return v end local o = {} for k, x in pairs(v) do o[k] = Copy(x) end return o end
function util.TableToJSON(t) Tickets[#Tickets + 1] = Copy(t) return "#" .. #Tickets end
function util.JSONToTable(s) local n = tonumber((s or ""):match("^#(%d+)$")) return n and Copy(Tickets[n]) or nil end
function util.Compress(s) return s end
function util.Decompress(s) return s end
local Disk = {}
file = { Read = function(p) return Disk[p] end, Write = function(p, s) Disk[p] = s end, CreateDir = function() end }
local Timers, Hooks, Receivers, Commands, Values, Changed = {}, {}, {}, {}, {}, {}
cvars = { AddChangeCallback = function(name, fn) Changed[name] = fn end }
timer = { Simple = function(d, fn) Timers[#Timers + 1] = fn end, Create = function(name, d, r, fn) Timers[name] = fn end,
	Exists = function(name) return Timers[name] ~= nil end, Remove = function(name) Timers[name] = nil end }
hook = { Add = function(name, id, fn) Hooks[name] = Hooks[name] or {} Hooks[name][id] = fn end,
	Remove = function(name, id) if Hooks[name] then Hooks[name][id] = nil end end }
local Wire, Read, Reading = nil, 0, nil
local function Take() Read = Read + 1 return Reading[Read] end
local function Put(v) Wire[#Wire + 1] = v end
local Sent = {}
net = { Start = function(name) Wire = { Name = name } end, WriteBool = Put, WriteUInt = Put, WriteString = Put, WriteColor = Put,
	WriteData = Put, ReadBool = Take, ReadUInt = Take, ReadString = Take, ReadColor = Take, ReadData = Take,
	Send = function() Sent[#Sent + 1] = Wire end, SendToServer = function() Sent[#Sent + 1] = Wire end,
	Receive = function(name, fn) Receivers[name] = Receivers[name] or {} table.insert(Receivers[name], fn) end }
function CreateConVar(name) return { GetBool = function() return Values[name] ~= "0" end } end
CreateClientConVar = CreateConVar
concommand = { Add = function(name, fn) Commands[name] = fn end }
local Player = { Alive = function() return true end }
function Player.GetPos() return Player.Pos end
player = { GetHumans = function() return { Player } end }
function EyePos() return Player.Pos + Vector(0, 0, 64) end
function LocalPlayer() return Player end

local Drawn = { rect = 0, line = 0, text = 0 }
surface = { SetDrawColor = function() end, DrawRect = function() Drawn.rect = Drawn.rect + 1 end, DrawLine = function() Drawn.line = Drawn.line + 1 end,
	SetFont = function() end, GetTextSize = function(s) return #s * 7, 20 end, CreateFont = function() end }
draw = { SimpleText = function() Drawn.text = Drawn.text + 1 end }
draw.SimpleTextOutlined = draw.SimpleText
local Panels = {}
local function Panel()
	local p = { CursorPos = function() return 400, 300 end }
	return setmetatable(p, { __index = function() return function() end end })
end
vgui = { Create = function() local p = Panel() Panels[#Panels + 1] = p return p end }
function ScrW() return 1600 end
function ScrH() return 1000 end

-- The addon, as much of it as the atlas touches ------------------------------------------------------------------------
TW = { CV = { Enabled = { GetBool = function() return true end } }, UI = { S = 1, Px = function(v) return v end } }
function TW.L(_, text, ...) return select("#", ...) > 0 and text:format(...) or text end
TW.MsgN = print
local Signs, Words = {}, 0
local function Nothing() end
TW.Holo = { LIGHT = { 170, 228, 255 }, Beam = Nothing, Emitter = Nothing, Plate = Nothing, Bar = Nothing, End3D = Nothing,
	Begin3D = function(pos) Signs[#Signs + 1] = pos end, Text = function() Words = Words + 1 end,
	Seen = function() return 1 end, Flicker = function() return 1 end, Calm = function() return false end }
local Jobs = {}
function TW.Job(name, fn) Jobs[name] = coroutine.create(fn) end
function TW.JobRunning(name) return Jobs[name] ~= nil end
local Slices, Slice = 0, 0
function TW.Yield() Slices = Slices + 1 if coroutine.running() and os.clock() - Slice > 0.002 then coroutine.yield() end end

dofile("lua/tw/sh_nemesis.lua")
dofile("lua/tw/sh_factions.lua")
dofile("lua/tw/sh_atlas.lua")
dofile("lua/tw/sv_atlas_history.lua")
dofile("lua/tw/sv_atlas.lua")
local A = TW.Atlas

local function Step(name, ok, note)
	print((ok and "PASS " or "FAIL ") .. name .. (note and "  " .. note or ""))
	if not ok then os.exit(1) end
end

Step("a side waits while the past is unwritten", A.Pending())
A.Build()
Step("it still waits while the survey runs", A.Pending())
local ticks, worst = 0, 0
while Jobs.atlas and coroutine.status(Jobs.atlas) ~= "dead" do
	Slice = os.clock()
	local ok, err = coroutine.resume(Jobs.atlas)
	assert(ok, err)
	ticks, worst = ticks + 1, math.max(worst, os.clock() - Slice)
end
Jobs.atlas = nil
Step("survey and history build as a job", A.History ~= nil, ("%d ticks, longest slice %.1f ms"):format(ticks, worst * 1000))
Step("then nothing waits", not A.Pending())
Step("the history is kept", Disk["tw_bases/atlas/" .. map .. ".json"] ~= nil)

local side = { Chief = "", Officers = {}, Fallen = {}, Story = {} }
local id = 0
local function NextId() id = id + 1 return "n" .. id end
Step("a new side inherits the history's commanders", A.Inherit("Rebels", side, NextId) and #side.Officers >= 1 and side.Chief ~= "",
	TW.Nemesis.Title(side.Officers[1]))
Step("inheriting twice changes nothing", not A.Inherit("Rebels", side, NextId))

local region = { GetPos = function() local p = A.World.Places[1] return Vector(MINX + (p.X + 0.5) * A.World.Grid.Cell, MINY, 0) end }
region.GetPos = function() local x, y = A.CellPos(A.World.Grid, A.World.Places[1].I) return Vector(x, y, 0) end
local base = { GetFactionName = function() return "Combine" end }
Hooks.TW_RegionTaken.TW_Atlas(region, base)
Step("ground taken in the live war reaches the sheet", #A.Live == 1, A.Live[1] and A.Live[1].T)

local serverReceive = Receivers[A.ASK][1]
-- the client is another machine: it shares nothing the server set, only the files both load
local Server = A
TW.Atlas = nil
dofile("lua/tw/sh_atlas.lua")
dofile("lua/tw/cl_atlas_draw.lua")
dofile("lua/tw/cl_atlas.lua")

local function Deliver(wire) Reading, Read = wire, 0 Receivers[wire.Name][1](0, Player) end
Player.Pos = Vector(region.GetPos().x, region.GetPos().y, 0)
Commands.tw_atlas()
local ask = Sent[#Sent]
Reading, Read = ask, 0
serverReceive(0, Player)
local reply = Sent[#Sent]
Step("the server answers with the sheet", reply.Name == A.NET and reply[1] == true, ("%d + %d bytes before compression"):format(#reply[3], #reply[5]))
Deliver(reply)
local panel
for i = #Panels, 1, -1 do if rawget(Panels[i], "Paint") then panel = Panels[i] break end end
Step("the screen opens", panel ~= nil)
panel.Paint(panel, 1536, 940)
panel.OnMousePressed(panel, MOUSE_LEFT)
for year = 1, 40 do
	Now = Now + 3
	panel.Paint(panel, 1536, 940)
	panel.OnMouseWheeled(panel, year > 20 and 1 or -1)
	panel.Paint(panel, 1536, 940)
end
panel.OnKeyCodePressed(panel, KEY_SPACE)
panel.OnKeyCodePressed(panel, KEY_LEFT)
panel.Paint(panel, 1536, 940)
Step("every year paints and the controls answer", Drawn.rect > 10000 and Drawn.text > 1000,
	("%d rects, %d lines, %d texts"):format(Drawn.rect, Drawn.line, Drawn.text))

panel.Gone = true
local before = #Sent
Timers.TW_AtlasWalk()
Now = Now + 2
Timers.TW_AtlasWalk()
local told = Sent[#Sent]
Step("walking into a place tells it once", #Sent == before + 1 and told.Name == A.HERE, told and (told[1] .. " - " .. told[5]))
Timers.TW_AtlasWalk()
Step("standing there is not told again", #Sent == before + 1)
Deliver(told)
local Draw = Hooks.PostDrawTranslucentRenderables.TW_AtlasHere
Now = Now + 2
Draw(false, false)
Step("the marker stands in the world ahead", #Signs == 1 and Words >= 2 and Signs[1].x - Player.Pos.x > 40, ("%d lines of light"):format(Words))
Yaw = 180
for _ = 1, 30 do Draw(false, false) end
Step("turned away from, it comes round in front again", Signs[#Signs].x < Player.Pos.x - 40)
Now = Now + 60
Draw(false, false)
Step("the marker leaves", Hooks.PostDrawTranslucentRenderables.TW_AtlasHere == nil)

Values.tw_atlas = "0"
Changed.tw_atlas()
Step("turned off: the past is put away and nothing waits for it", Server.History == nil and not Server.Pending())
Reading, Read = ask, 0
Now = Now + 5
serverReceive(0, Player)
reply = Sent[#Sent]
Step("turned off: the sheet is told so", reply.Name == Server.NET and reply[1] == false and reply[2] == true)
Deliver(reply)
print("all steps ran on " .. map)
