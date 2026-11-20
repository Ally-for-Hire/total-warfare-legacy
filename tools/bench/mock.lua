-- Counting GMod engine for tools/bench/pb_bench.lua (docs/BENCH.md). Not a game: just enough of the API for PB's server
-- code to run, with every engine call counted by name and every Vector/Angle (a userdata in GMod, the objects whose
-- number drives LuaJIT's atomic GC pause) counted where it would be created.
local M = { Calls = {}, UD = {}, Now = 0, Timers = {}, Hooks = {} }
local Calls, UD = M.Calls, M.UD
local function Call(N) Calls[N] = (Calls[N] or 0) + 1 end
local function Alloc(K, N) UD[K] = (UD[K] or 0) + (N or 1) end
M.Call, M.Alloc = Call, Alloc
function M.Reset() for K in pairs(Calls) do Calls[K] = nil end for K in pairs(UD) do UD[K] = nil end end

-- Vector / Angle -------------------------------------------------------------------------------------------------------
local VM, AM = {}, {}
VM.__index, AM.__index = VM, AM
local setmetatable, sqrt, sin, cos, rad, deg, atan2, type = setmetatable, math.sqrt, math.sin, math.cos, math.rad, math.deg, math.atan2, type
local function V(X, Y, Z) UD.Vector = (UD.Vector or 0) + 1 return setmetatable({ x = X or 0, y = Y or 0, z = Z or 0 }, VM) end
local function A(P, Y, R) UD.Angle = (UD.Angle or 0) + 1 return setmetatable({ p = P or 0, y = Y or 0, r = R or 0 }, AM) end
M.V, M.A = V, A
function Vector(X, Y, Z) if type(X) == "table" then return V(X.x, X.y, X.z) end return V(X, Y, Z) end
function Angle(P, Y, R) if type(P) == "table" then return A(P.p, P.y, P.r) end return A(P, Y, R) end
VM.__add = function(X, Y) return V(X.x + Y.x, X.y + Y.y, X.z + Y.z) end
VM.__sub = function(X, Y) return V(X.x - Y.x, X.y - Y.y, X.z - Y.z) end
VM.__unm = function(X) return V(-X.x, -X.y, -X.z) end
VM.__mul = function(X, Y)
	if type(X) == "number" then X, Y = Y, X end
	if type(Y) == "number" then return V(X.x * Y, X.y * Y, X.z * Y) end
	return V(X.x * Y.x, X.y * Y.y, X.z * Y.z)
end
VM.__div = function(X, N) return V(X.x / N, X.y / N, X.z / N) end
VM.__eq = function(X, Y) return X.x == Y.x and X.y == Y.y and X.z == Y.z end
function VM:Length() return sqrt(self.x * self.x + self.y * self.y + self.z * self.z) end
function VM:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function VM:Length2D() return sqrt(self.x * self.x + self.y * self.y) end
function VM:Length2DSqr() return self.x * self.x + self.y * self.y end
function VM:DistToSqr(O) local X, Y, Z = self.x - O.x, self.y - O.y, self.z - O.z return X * X + Y * Y + Z * Z end
function VM:Distance(O) return sqrt(self:DistToSqr(O)) end
function VM:Dot(O) return self.x * O.x + self.y * O.y + self.z * O.z end
function VM:Cross(O) return V(self.y * O.z - self.z * O.y, self.z * O.x - self.x * O.z, self.x * O.y - self.y * O.x) end
function VM:GetNormalized() local L = self:Length() if L == 0 then return V() end return V(self.x / L, self.y / L, self.z / L) end
function VM:Normalize() local L = self:Length() if L > 0 then self.x, self.y, self.z = self.x / L, self.y / L, self.z / L end end
function VM:Angle()
	local P = deg(atan2(-self.z, sqrt(self.x * self.x + self.y * self.y)))
	return A(P, deg(atan2(self.y, self.x)), 0)
end
function VM:Set(O) self.x, self.y, self.z = O.x, O.y, O.z end
function VM:SetUnpacked(X, Y, Z) self.x, self.y, self.z = X, Y, Z end
function VM:Unpack() return self.x, self.y, self.z end
function VM:Add(O) self.x, self.y, self.z = self.x + O.x, self.y + O.y, self.z + O.z end
function VM:Sub(O) self.x, self.y, self.z = self.x - O.x, self.y - O.y, self.z - O.z end
function VM:Mul(N) self.x, self.y, self.z = self.x * N, self.y * N, self.z * N end
function VM:Div(N) self.x, self.y, self.z = self.x / N, self.y / N, self.z / N end
function VM:Zero() self.x, self.y, self.z = 0, 0, 0 end
function VM:IsZero() return self.x == 0 and self.y == 0 and self.z == 0 end
function VM:Rotate(An)
	local Y = rad(An.y)
	local C, S = cos(Y), sin(Y)
	self.x, self.y = self.x * C - self.y * S, self.x * S + self.y * C
end
local function Fwd(P, Y) local Pr, Yr = rad(P), rad(Y) return cos(Pr) * cos(Yr), cos(Pr) * sin(Yr), -sin(Pr) end
function AM:Forward() return V(Fwd(self.p, self.y)) end
function AM:Right() local Y = rad(self.y) return V(sin(Y), -cos(Y), 0) end
function AM:Up() return V(0, 0, 1) end
function AM:Set(O) self.p, self.y, self.r = O.p, O.y, O.r end
function AM:SetUnpacked(P, Y, R) self.p, self.y, self.r = P, Y, R end
function AM:Unpack() return self.p, self.y, self.r end
AM.__add = function(X, Y) return A(X.p + Y.p, X.y + Y.y, X.r + Y.r) end
AM.__sub = function(X, Y) return A(X.p - Y.p, X.y - Y.y, X.r - Y.r) end
vector_origin = setmetatable({ x = 0, y = 0, z = 0 }, VM)
vector_up = setmetatable({ x = 0, y = 0, z = 1 }, VM)
angle_zero = setmetatable({ p = 0, y = 0, r = 0 }, AM)
function LerpVector(T, X, Y) return V(X.x + (Y.x - X.x) * T, X.y + (Y.y - X.y) * T, X.z + (Y.z - X.z) * T) end
function VectorRand() return V(math.random() * 2 - 1, math.random() * 2 - 1, math.random() * 2 - 1) end
function Color(R, G, B, Al) return { r = R, g = G, b = B, a = Al or 255 } end

-- Globals ----------------------------------------------------------------------------------------------------------------
NULL = setmetatable({ Valid = false }, { __index = function() return function() end end })
function IsValid(E) return E ~= nil and E ~= NULL and (type(E) ~= "table" or E.Valid ~= false) end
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
function isfunction(F) return type(F) == "function" end
function isstring(V2) return type(V2) == "string" end
function isnumber(V2) return type(V2) == "number" end
function istable(V2) return type(V2) == "table" end
function tobool(V2) return V2 ~= nil and V2 ~= false and V2 ~= 0 and V2 ~= "0" end
function Lerp(T, X, Y) return X + (Y - X) * T end
math.NormalizeAngle = function(An) return (An + 180) % 360 - 180 end
math.Clamp = function(V2, Lo, Hi) return V2 < Lo and Lo or (V2 > Hi and Hi or V2) end
math.Rand = function(Lo, Hi) return Lo + (Hi - Lo) * math.random() end
math.Round = function(X, D) local F = 10 ^ (D or 0) return math.floor(X * F + 0.5) / F end
math.Remap = function(V2, A1, B1, A2, B2) return A2 + (V2 - A1) / (B1 - A1) * (B2 - A2) end
table.Empty = function(T) for K in pairs(T) do T[K] = nil end end
table.Count = function(T) local N = 0 for _ in pairs(T) do N = N + 1 end return N end
table.Copy = function(T) local O = {} for K, X in pairs(T) do O[K] = X end return O end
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
function CVM:SetFloat(X) self.V = X end
function CreateConVar(Name, Default) local C = M.CVars[Name] or setmetatable({ V = Default }, CVM) M.CVars[Name] = C return C end
function GetConVar(Name) return M.CVars[Name] end
function M.SetCV(Name, Value) CreateConVar(Name, Value).V = Value end
cvars = { AddChangeCallback = function() end }

-- Hooks, timers, concommands -------------------------------------------------------------------------------------------
hook = {
	Add = function(Ev, Id, Fn) M.Hooks[Ev] = M.Hooks[Ev] or {} M.Hooks[Ev][Id] = Fn end,
	Remove = function(Ev, Id) if M.Hooks[Ev] then M.Hooks[Ev][Id] = nil end end,
	Run = function(Ev, ...) for _, Fn in pairs(M.Hooks[Ev] or {}) do local R = Fn(...) if R ~= nil then return R end end end,
	GetTable = function() return M.Hooks end,
}
hook.Call = function(Ev, _, ...) return hook.Run(Ev, ...) end
timer = {
	Simple = function(D, Fn) M.Timers[#M.Timers + 1] = { At = M.Now + D, Fn = Fn } end,
	Create = function() end, Remove = function() end, Exists = function() return false end,
}
function M.RunTimers()
	local T = M.Timers
	for I = #T, 1, -1 do
		local E = T[I]
		if M.Now >= E.At then table.remove(T, I) pcall(E.Fn) end
	end
end
concommand = { Add = function() end }
util = { AddNetworkString = function() end }
net = {}
for _, F in ipairs({ "Start", "WriteUInt", "WriteInt", "WriteString", "WriteBool", "WriteFloat", "WriteVector", "WriteEntity", "Send", "Broadcast" }) do
	net[F] = function() Call("net." .. F) end
end
game = { GetMap = function() return "bench" end, SinglePlayer = function() return true end, GetWorld = function() return NULL end }
file = nil -- brains do not save
navmesh = { IsLoaded = function() return false end }

-- Traces: flat ground at z = 0, nothing else in the world. A GMod trace result carries HitPos, HitNormal, StartPos and
-- Normal (four Vector userdata) plus the hit entity.
local function Trace(Name, T)
	Call(Name)
	Alloc("Vector", 4)
	local O = T.output or {}
	local S, E = T.start, T.endpos
	if S.z >= 0 and E.z < 0 then
		local F = S.z / (S.z - E.z)
		O.Hit, O.HitWorld, O.Fraction, O.HitPos = true, true, F, setmetatable({ x = S.x + (E.x - S.x) * F, y = S.y + (E.y - S.y) * F, z = 0 }, VM)
	else
		O.Hit, O.HitWorld, O.Fraction, O.HitPos = false, false, 1, setmetatable({ x = E.x, y = E.y, z = E.z }, VM)
	end
	O.HitNormal, O.Entity, O.StartSolid = vector_up, NULL, false
	return O
end
util.TraceLine = function(T) return Trace("util.TraceLine", T) end
util.TraceHull = function(T) return Trace("util.TraceHull", T) end
util.PointContents = function() Call("util.PointContents") return 0 end
util.PrecacheModel = function() end
util.IsValidModel = function() return true end

-- Entities: every method call is counted by name; position, angles and velocity return new userdata as in GMod --------
local EM = {}
M.EntMethods = EM
local EntMeta = { __index = function(T, K)
	local F = EM[K]
	if F then return F end
	return nil
end }
M.EntMeta = EntMeta
local function Ent(Class, Fields)
	local E = Fields or {}
	E.Class, E.Valid = Class, true
	E.px, E.py, E.pz, E.yaw = E.px or 0, E.py or 0, E.pz or 0, E.yaw or 0
	return setmetatable(E, EntMeta)
end
M.Ent = Ent
local function Def(Name, Fn) EM[Name] = function(...) Call(Name) return Fn(...) end end
M.Def = Def
local function Root(E) local P = E.Parent while P and P.Parent do P = P.Parent end return P or E end
Def("GetClass", function(E) return E.Class end)
Def("GetTable", function(E) return E end)
Def("EntIndex", function(E) return E.Index or 0 end)
Def("GetPos", function(E) local R = Root(E) return V(R.px + (E.ox or 0), R.py + (E.oy or 0), R.pz + (E.oz or 0)) end)
Def("WorldSpaceCenter", function(E) local R = Root(E) return V(R.px, R.py, R.pz + 40) end)
Def("EyePos", function(E) return V(E.px, E.py, E.pz + 64) end)
Def("GetAngles", function(E) return A(0, Root(E).yaw, 0) end)
Def("GetForward", function(E) return V(Fwd(0, Root(E).yaw)) end)
Def("GetRight", function(E) local Y = rad(Root(E).yaw) return V(sin(Y), -cos(Y), 0) end)
Def("GetUp", function() return V(0, 0, 1) end)
Def("GetVelocity", function(E) local R = Root(E) local X, Y = Fwd(0, R.yaw) return V(X * (R.speed or 0), Y * (R.speed or 0), 0) end)
Def("LocalToWorld", function(E, L) local R = Root(E) return V(R.px + (E.ox or 0) + L.x, R.py + (E.oy or 0) + L.y, R.pz + (E.oz or 0) + L.z) end) -- from the entity's own origin, like GetPos
Def("WorldToLocal", function(E, W) local R = Root(E) return V(W.x - R.px, W.y - R.py, W.z - R.pz) end)
Def("SetPos", function(E, P) E.px, E.py, E.pz = P.x, P.y, P.z end)
Def("SetAngles", function(E, An) E.yaw = An.y end)
Def("GetParent", function(E) return E.Parent or NULL end)
Def("GetPhysicsObject", function(E) Alloc("PhysObj") return E.Phys or NULL end)
Def("WaterLevel", function() return 0 end)
Def("BoundingRadius", function(E) return E.Radius or 30 end)
Def("GetNoDraw", function(E) return E.NoDraw or false end)
Def("SetNoDraw", function(E, B) E.NoDraw = B end)
Def("DrawShadow", function() end)
Def("CallOnRemove", function() end)
Def("TriggerInput", function(E, K, X) E.Inputs = E.Inputs or {} E.Inputs[K] = X if K == "Active" then E.Active = tobool(X) end end)
Def("Health", function(E) return E.HP or 100 end)
Def("IsPlayer", function(E) return E.Player == true end)
Def("IsNPC", function() return false end)
Def("GetModel", function(E) return E.Model or "models/bench.mdl" end)
Def("CFW_GetContraption", function(E) return E.Con end)
Def("WorldSpaceAABB", function(E) local R = Root(E) return V(R.px - 100, R.py - 100, R.pz), V(R.px + 100, R.py + 100, R.pz + 100) end)
Def("GetColorObj", function() return Color(255, 255, 255) end)
Def("NextThink", function(E, T) E.NextThinkAt = T end)
Def("EmitSound", function() end)
Def("FireBullets", function() end)
Def("RestartGesture", function() end)
Def("StartActivity", function() end)
Def("BodyMoveXY", function() end)
Def("FrameAdvance", function() end)
Def("SelectWeightedSequence", function() return 1 end)
Def("LookupSequence", function() return 1 end)
Def("SetModel", function() end)
Def("SetHealth", function(E, H) E.HP = H end)
Def("SetCollisionBounds", function() end)
Def("DeleteOnRemove", function() end)

-- Physics objects (one per physical part): motion flag, mass, angular velocity (a userdata).
local PM = {}
PM.__index = PM
function M.Phys(Owner, Mass) return setmetatable({ Owner = Owner, Mass = Mass or 500, Motion = true, Valid = true }, PM) end
function PM:GetMass() Call("Phys.GetMass") return self.Mass end
function PM:IsMotionEnabled() Call("Phys.IsMotionEnabled") return self.Motion end
function PM:EnableMotion(B) Call("Phys.EnableMotion") self.Motion = B if self.Owner.IsPlate then self.Owner.Frozen = not B end end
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
Def("GetInfoNum", function(_, _, D) return D or 1 end)
Def("Nick", function() return "bench" end)
function M.Human(X, Y) local P = Ent("player", { px = X, py = Y, pz = 0, Player = true }) M.Humans[#M.Humans + 1] = P return P end

ents = { GetAll = function() return {} end, FindInBox = function() Call("ents.FindInBox") return {} end, FindByClass = function() return {} end,
	Create = function(C) return Ent(C) end }

return M
