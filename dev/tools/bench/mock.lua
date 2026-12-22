-- Counting GMod engine for dev/tools/bench/tw_bench.lua (dev/docs/BENCH.md). Not a game: just enough of the API for TW's server
-- code to run, with every engine call counted by name and every Vector/Angle (a userdata in GMod, the objects whose
-- number drives LuaJIT's atomic GC pause) counted where it would be created.
local M = { Calls = {}, UD = {}, Now = 0, Timers = {}, Hooks = {} }
local Calls, UD = M.Calls, M.UD
local function Call(n) Calls[n] = (Calls[n] or 0) + 1 end
local function Alloc(k, n) UD[k] = (UD[k] or 0) + (n or 1) end
M.Call, M.Alloc = Call, Alloc
function M.Reset() for k in pairs(Calls) do Calls[k] = nil end for k in pairs(UD) do UD[k] = nil end end

-- Vector / Angle -------------------------------------------------------------------------------------------------------
local VM, AM = {}, {}
VM.__index, AM.__index = VM, AM
local setmetatable, sqrt, sin, cos, rad, deg, atan2, type = setmetatable, math.sqrt, math.sin, math.cos, math.rad, math.deg, math.atan2, type
local function V(x, y, z) UD.Vector = (UD.Vector or 0) + 1 return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VM) end
local function A(p, y, r) UD.Angle = (UD.Angle or 0) + 1 return setmetatable({ p = p or 0, y = y or 0, r = r or 0 }, AM) end
M.V, M.A = V, A
function Vector(x, y, z) if type(x) == "table" then return V(x.x, x.y, x.z) end return V(x, y, z) end
function Angle(p, y, r) if type(p) == "table" then return A(p.p, p.y, p.r) end return A(p, y, r) end
VM.__add = function(x, y) return V(x.x + y.x, x.y + y.y, x.z + y.z) end
VM.__sub = function(x, y) return V(x.x - y.x, x.y - y.y, x.z - y.z) end
VM.__unm = function(x) return V(-x.x, -x.y, -x.z) end
VM.__mul = function(x, y)
	if type(x) == "number" then x, y = y, x end
	if type(y) == "number" then return V(x.x * y, x.y * y, x.z * y) end
	return V(x.x * y.x, x.y * y.y, x.z * y.z)
end
VM.__div = function(x, n) return V(x.x / n, x.y / n, x.z / n) end
VM.__eq = function(x, y) return x.x == y.x and x.y == y.y and x.z == y.z end
function VM:Length() return sqrt(self.x * self.x + self.y * self.y + self.z * self.z) end
function VM:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function VM:Length2D() return sqrt(self.x * self.x + self.y * self.y) end
function VM:Length2DSqr() return self.x * self.x + self.y * self.y end
function VM:DistToSqr(o) local x, y, z = self.x - o.x, self.y - o.y, self.z - o.z return x * x + y * y + z * z end
function VM:Distance(o) return sqrt(self:DistToSqr(o)) end
function VM:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
function VM:Cross(o) return V(self.y * o.z - self.z * o.y, self.z * o.x - self.x * o.z, self.x * o.y - self.y * o.x) end
function VM:GetNormalized() local l = self:Length() if l == 0 then return V() end return V(self.x / l, self.y / l, self.z / l) end
function VM:Normalize() local l = self:Length() if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end end
function VM:Angle()
	local p = deg(atan2(-self.z, sqrt(self.x * self.x + self.y * self.y)))
	return A(p, deg(atan2(self.y, self.x)), 0)
end
function VM:Set(o) self.x, self.y, self.z = o.x, o.y, o.z end
function VM:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end
function VM:Unpack() return self.x, self.y, self.z end
function VM:Add(o) self.x, self.y, self.z = self.x + o.x, self.y + o.y, self.z + o.z end
function VM:Sub(o) self.x, self.y, self.z = self.x - o.x, self.y - o.y, self.z - o.z end
function VM:Mul(n) self.x, self.y, self.z = self.x * n, self.y * n, self.z * n end
function VM:Div(n) self.x, self.y, self.z = self.x / n, self.y / n, self.z / n end
function VM:Zero() self.x, self.y, self.z = 0, 0, 0 end
function VM:IsZero() return self.x == 0 and self.y == 0 and self.z == 0 end
function VM:Rotate(an)
	local y = rad(an.y)
	local c, s = cos(y), sin(y)
	self.x, self.y = self.x * c - self.y * s, self.x * s + self.y * c
end
local function Fwd(p, y) local pr, yr = rad(p), rad(y) return cos(pr) * cos(yr), cos(pr) * sin(yr), -sin(pr) end
function AM:Forward() return V(Fwd(self.p, self.y)) end
function AM:Right() local y = rad(self.y) return V(sin(y), -cos(y), 0) end
function AM:Up() return V(0, 0, 1) end
function AM:Set(o) self.p, self.y, self.r = o.p, o.y, o.r end
function AM:SetUnpacked(p, y, r) self.p, self.y, self.r = p, y, r end
function AM:Unpack() return self.p, self.y, self.r end
AM.__add = function(x, y) return A(x.p + y.p, x.y + y.y, x.r + y.r) end
AM.__sub = function(x, y) return A(x.p - y.p, x.y - y.y, x.r - y.r) end
vector_origin = setmetatable({ x = 0, y = 0, z = 0 }, VM)
vector_up = setmetatable({ x = 0, y = 0, z = 1 }, VM)
angle_zero = setmetatable({ p = 0, y = 0, r = 0 }, AM)
function LerpVector(t, x, y) return V(x.x + (y.x - x.x) * t, x.y + (y.y - x.y) * t, x.z + (y.z - x.z) * t) end
function VectorRand() return V(math.random() * 2 - 1, math.random() * 2 - 1, math.random() * 2 - 1) end
function Color(r, g, b, al) return { r = r, g = g, b = b, a = al or 255 } end

-- Globals ----------------------------------------------------------------------------------------------------------------
NULL = setmetatable({ Valid = false }, { __index = function() return function() end end })
function IsValid(e) return e ~= nil and e ~= NULL and (type(e) ~= "table" or e.Valid ~= false) end
function CurTime() return M.Now end
SysTime = os.clock
function RealTime() return M.Now end
function FrameTime() return 1 / 66 end
function engine_TickInterval() return 1 / 66 end
engine = { TickInterval = function() return 1 / 66 end }
bit = require("bit")
function MsgN() end
function Msg() end
function print() end
function ErrorNoHalt(...) io.stderr:write(table.concat({ ... }, " "), "\n") end
function ErrorNoHaltWithStack(...) io.stderr:write(table.concat({ ... }, " "), "\n") end
function isfunction(f) return type(f) == "function" end
function isstring(v2) return type(v2) == "string" end
function isnumber(v2) return type(v2) == "number" end
function istable(v2) return type(v2) == "table" end
function tobool(v2) return v2 ~= nil and v2 ~= false and v2 ~= 0 and v2 ~= "0" end
function Lerp(t, x, y) return x + (y - x) * t end
math.NormalizeAngle = function(an) return (an + 180) % 360 - 180 end
math.Clamp = function(v2, lo, hi) return v2 < lo and lo or (v2 > hi and hi or v2) end
math.Rand = function(lo, hi) return lo + (hi - lo) * math.random() end
math.Round = function(x, d) local f = 10 ^ (d or 0) return math.floor(x * f + 0.5) / f end
math.Remap = function(v2, a1, b1, a2, b2) return a2 + (v2 - a1) / (b1 - a1) * (b2 - a2) end
table.Empty = function(t) for k in pairs(t) do t[k] = nil end end
table.Count = function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
table.Copy = function(t) local o = {} for k, x in pairs(t) do o[k] = x end return o end
string.format = string.format
FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY, FCVAR_NONE = 1, 2, 4, 0
SERVER, CLIENT = true, false
MASK_SOLID_BRUSHONLY, MASK_PLAYERSOLID_BRUSHONLY, MASK_SOLID, MASK_SHOT, MASK_PLAYERSOLID = 16395, 81931, 33570827, 1174421507, 33636363
CONTENTS_WATER, CONTENTS_MONSTER, MOVETYPE_NOCLIP, MOVETYPE_NONE, SOLID_NONE = 32, 33554432, 8, 0, 0
D_HT, D_LI, D_NU, D_FR = 1, 3, 4, 2
HUD_PRINTCONSOLE, MAX_EDICT_BITS = 2, 13
EF_BONEMERGE, EF_BONEMERGE_FASTCULL = 1, 128

-- Convars (real defaults from CreateConVar; M.SetCV changes them) ------------------------------------------------------
M.CVars = {}
local CVM = {}
CVM.__index = CVM
function CVM:GetFloat() return tonumber(self.V) or 0 end
function CVM:GetInt() return math.floor(tonumber(self.V) or 0) end
function CVM:GetBool() return (tonumber(self.V) or 0) ~= 0 end
function CVM:GetString() return tostring(self.V) end
function CVM:SetFloat(x) self.V = x end
function CreateConVar(name, default) local c = M.CVars[name] or setmetatable({ V = default }, CVM) M.CVars[name] = c return c end
function GetConVar(name) return M.CVars[name] end
function M.SetCV(name, value) CreateConVar(name, value).V = value end
cvars = { AddChangeCallback = function() end }

-- Hooks, timers, concommands -------------------------------------------------------------------------------------------
hook = {
	Add = function(ev, id, fn) M.Hooks[ev] = M.Hooks[ev] or {} M.Hooks[ev][id] = fn end,
	Remove = function(ev, id) if M.Hooks[ev] then M.Hooks[ev][id] = nil end end,
	Run = function(ev, ...) for _, fn in pairs(M.Hooks[ev] or {}) do local r = fn(...) if r ~= nil then return r end end end,
	GetTable = function() return M.Hooks end,
}
hook.Call = function(ev, _, ...) return hook.Run(ev, ...) end
timer = {
	Simple = function(d, fn) M.Timers[#M.Timers + 1] = { At = M.Now + d, Fn = fn } end,
	Create = function(name, delay, reps, fn) M.Repeat[name] = { Delay = delay, Next = M.Now + delay, Reps = reps, Fn = fn } end,
	Remove = function(name) M.Repeat[name] = nil end,
	Exists = function(name) return M.Repeat[name] ~= nil end,
}
M.Repeat = M.Repeat or {}
-- Errors from a timer or Tick hook are counted (M.Escapes, M.LastErr), as GMod reports them and carries on.
M.Escapes = M.Escapes or 0
local function Guarded(fn)
	local ok, err = pcall(fn)
	if not ok then M.Escapes, M.LastErr = M.Escapes + 1, err end
end
--- One server tick: due repeating timers, then every Tick hook, each in name order.
function M.Tick()
	local due = {}
	for name, t in pairs(M.Repeat) do if M.Now >= t.Next then due[#due + 1] = name end end
	table.sort(due)
	for _, name in ipairs(due) do
		local t = M.Repeat[name]
		if t then
			t.Next = M.Now + t.Delay
			if t.Reps == 1 then M.Repeat[name] = nil end
			Guarded(t.Fn)
		end
	end
	local ids = {}
	for id in pairs(M.Hooks.Tick or {}) do ids[#ids + 1] = id end
	table.sort(ids)
	for _, id in ipairs(ids) do local fn = M.Hooks.Tick[id] if fn then Guarded(fn) end end
end
function M.RunTimers()
	local t = M.Timers
	for i = #t, 1, -1 do
		local e = t[i]
		if M.Now >= e.At then table.remove(t, i) pcall(e.Fn) end
	end
end
concommand = { Add = function() end }
util = { AddNetworkString = function() end }
net = {}
for _, F in ipairs({ "Start", "WriteUInt", "WriteInt", "WriteString", "WriteBool", "WriteFloat", "WriteVector", "WriteEntity", "Send", "Broadcast" }) do
	net[F] = function() Call("net." .. F) end
end
game = { GetMap = function() return "bench" end, SinglePlayer = function() return true end, GetWorld = function() return NULL end, GetTimeScale = function() return 1 end }
file = nil -- brains do not save
navmesh = { IsLoaded = function() return false end }

-- Traces: flat ground at z = 0, nothing else in the world. A GMod trace result carries HitPos, HitNormal, StartPos and
-- Normal (four Vector userdata) plus the hit entity.
local function Trace(name, t)
	Call(name)
	Alloc("Vector", 4)
	local o = t.output or {}
	local s, e = t.start, t.endpos
	if s.z >= 0 and e.z < 0 then
		local f = s.z / (s.z - e.z)
		o.Hit, o.HitWorld, o.Fraction, o.HitPos = true, true, f, setmetatable({ x = s.x + (e.x - s.x) * f, y = s.y + (e.y - s.y) * f, z = 0 }, VM)
	else
		o.Hit, o.HitWorld, o.Fraction, o.HitPos = false, false, 1, setmetatable({ x = e.x, y = e.y, z = e.z }, VM)
	end
	o.HitNormal, o.Entity, o.StartSolid = vector_up, NULL, false
	return o
end
util.TraceLine = function(t) return Trace("util.TraceLine", t) end
util.TraceHull = function(t) return Trace("util.TraceHull", t) end
util.PointContents = function() Call("util.PointContents") return 0 end
util.PrecacheModel = function() end
util.IsValidModel = function() return true end

-- Entities: every method call is counted by name; position, angles and velocity return new userdata as in GMod --------
local EM = {}
M.EntMethods = EM
local EntMeta = { __index = function(t, k)
	local f = EM[k]
	if f then return f end
	return nil
end }
M.EntMeta = EntMeta
local function Ent(class, fields)
	local e = fields or {}
	e.Class, e.Valid = class, true
	e.px, e.py, e.pz, e.yaw = e.px or 0, e.py or 0, e.pz or 0, e.yaw or 0
	return setmetatable(e, EntMeta)
end
M.Ent = Ent
local function Def(name, fn) EM[name] = function(...) Call(name) return fn(...) end end
M.Def = Def
local function Root(e) local p = e.Parent while p and p.Parent do p = p.Parent end return p or e end
Def("GetClass", function(e) return e.Class end)
Def("GetTable", function(e) return e end)
Def("EntIndex", function(e) return e.Index or 0 end)
Def("GetPos", function(e) local r = Root(e) return V(r.px + (e.ox or 0), r.py + (e.oy or 0), r.pz + (e.oz or 0)) end)
Def("WorldSpaceCenter", function(e) local r = Root(e) return V(r.px, r.py, r.pz + 40) end)
Def("EyePos", function(e) return V(e.px, e.py, e.pz + 64) end)
Def("GetAimVector", function() return V(1, 0, 0) end)
Def("InVehicle", function(e) return e.InCar == true end)
Def("GetAngles", function(e) return A(0, Root(e).yaw, 0) end)
Def("GetForward", function(e) return V(Fwd(0, Root(e).yaw)) end)
Def("GetRight", function(e) local y = rad(Root(e).yaw) return V(sin(y), -cos(y), 0) end)
Def("GetUp", function() return V(0, 0, 1) end)
Def("GetVelocity", function(e) local r = Root(e) local x, y = Fwd(0, r.yaw) return V(x * (r.speed or 0), y * (r.speed or 0), 0) end)
Def("LocalToWorld", function(e, l) local r = Root(e) return V(r.px + (e.ox or 0) + l.x, r.py + (e.oy or 0) + l.y, r.pz + (e.oz or 0) + l.z) end) -- from the entity's own origin, like GetPos
Def("WorldToLocal", function(e, w) local r = Root(e) return V(w.x - r.px, w.y - r.py, w.z - r.pz) end)
Def("SetPos", function(e, p) e.px, e.py, e.pz = p.x, p.y, p.z end)
-- Global frame transforms (yaw only: the bench world is flat), as the faked drive uses them.
function LocalToWorld(lp, la, pos, ang)
	local r = math.rad(ang.y)
	local c, s = math.cos(r), math.sin(r)
	return V(pos.x + lp.x * c - lp.y * s, pos.y + lp.x * s + lp.y * c, pos.z + lp.z), A(la.p + ang.p, la.y + ang.y, la.r + ang.r)
end
function WorldToLocal(wp, wa, pos, ang)
	local r = math.rad(-ang.y)
	local c, s = math.cos(r), math.sin(r)
	local dx, dy = wp.x - pos.x, wp.y - pos.y
	return V(dx * c - dy * s, dx * s + dy * c, wp.z - pos.z), A(wa.p - ang.p, wa.y - ang.y, wa.r - ang.r)
end
Def("SetAngles", function(e, an) e.yaw = an.y end)
Def("GetParent", function(e) return e.Parent or NULL end)
Def("GetPhysicsObject", function(e) Alloc("PhysObj") return e.Phys or NULL end)
Def("WaterLevel", function() return 0 end)
Def("BoundingRadius", function(e) return e.Radius or 30 end)
Def("GetNoDraw", function(e) return e.NoDraw or false end)
Def("SetNoDraw", function(e, b) e.NoDraw = b end)
Def("DrawShadow", function() end)
Def("CallOnRemove", function() end)
Def("TriggerInput", function(e, k, x) e.Inputs = e.Inputs or {} e.Inputs[k] = x if k == "Active" then e.Active = tobool(x) end end)
Def("Health", function(e) return e.HP or 100 end)
Def("IsPlayer", function(e) return e.Player == true end)
Def("IsNPC", function() return false end)
Def("GetModel", function(e) return e.Model or "models/bench.mdl" end)
Def("CFW_GetContraption", function(e) return e.Con end)
Def("WorldSpaceAABB", function(e) local r = Root(e) return V(r.px - 100, r.py - 100, r.pz), V(r.px + 100, r.py + 100, r.pz + 100) end)
Def("GetColorObj", function() return Color(255, 255, 255) end)
Def("NextThink", function(e, t) e.NextThinkAt = t end)
Def("EmitSound", function() end)
Def("FireBullets", function() end)
Def("RestartGesture", function() end)
Def("StartActivity", function(e) e.MockSeq = 1 end)
Def("GetSequence", function(e) return e.MockSeq or 0 end) -- soldiers re-apply an activity when the engine swaps the sequence
Def("BodyMoveXY", function() end)
Def("FrameAdvance", function() end)
Def("SelectWeightedSequence", function() return 1 end)
Def("LookupSequence", function() return 1 end)
Def("LookupPoseParameter", function() return 0 end) -- soldiers aim through aim_yaw / aim_pitch (tw_soldier.lua)
Def("GetPoseParameterRange", function() return -60, 60 end)
Def("SetPoseParameter", function() end)
Def("PhysicsInitShadow", function() end) -- soldiers carry a physics shadow for ACF damage (tw_soldier.lua)
Def("BecomeRagdoll", function() end)
Def("SetNW2String", function() end)
Def("SetNW2Bool", function() end)
Def("SetNW2Int", function() end)
Def("SetNW2Float", function() end)
Def("SetNW2Entity", function() end)
Def("SetNW2Vector", function() end)
Def("SetNWBool", function() end)
Def("SetNWString", function() end)
Def("SetNWInt", function() end)
Def("SetNWFloat", function() end)
Def("SetNWEntity", function() end)
Def("SetModel", function() end)
Def("SetHealth", function(e, h) e.HP = h end)
Def("SetCollisionBounds", function() end)
Def("DeleteOnRemove", function() end)

-- Physics objects (one per physical part): motion flag, mass, angular velocity (a userdata).
local PM = {}
PM.__index = PM
function M.Phys(owner, mass) return setmetatable({ Owner = owner, Mass = mass or 500, Motion = true, Valid = true }, PM) end
function PM:GetMass() Call("Phys.GetMass") return self.Mass end
function PM:IsMotionEnabled() Call("Phys.IsMotionEnabled") return self.Motion end
function PM:EnableMotion(b) Call("Phys.EnableMotion") self.Motion = b if self.Owner.IsPlate then self.Owner.Frozen = not b end end
function PM:Wake() Call("Phys.Wake") end
function PM:GetAngleVelocity() Call("Phys.GetAngleVelocity") return V(0, 0, self.Owner.yawrate or 0) end
function PM:SetVelocityInstantaneous() Call("Phys.SetVelocity") end
function PM:ApplyForceCenter() Call("Phys.ApplyForce") end
function PM:ApplyForceOffset() Call("Phys.ApplyForce") end
function PM:GetVelocity() Call("Phys.GetVelocity") return V(0, 0, 0) end

-- Players ----------------------------------------------------------------------------------------------------------------
M.Humans = {}
player = {
	GetAll = function() Call("player.GetAll") return M.Humans end,
	GetHumans = function() Call("player.GetHumans") return M.Humans end,
}
Def("Alive", function() return true end)
Def("GetMoveType", function() return 2 end)
Def("GetVehicle", function() return NULL end)
Def("GetInfoNum", function(_, _, d) return d or 1 end)
Def("Nick", function() return "bench" end)
function M.Human(x, y) local p = Ent("player", { px = x, py = y, pz = 0, Player = true }) M.Humans[#M.Humans + 1] = p return p end

ents = { GetAll = function() return {} end, FindInBox = function() Call("ents.FindInBox") return {} end, FindByClass = function() return {} end,
	Create = function(c) return Ent(c) end }

return M
