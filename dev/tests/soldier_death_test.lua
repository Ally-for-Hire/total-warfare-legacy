-- Headless test of a soldier's death (lua/entities/tw_soldier.lua ENT:OnKilled), level 6 Bodies. The server never builds
-- a corpse: a server ragdoll cost up to seconds in one tick, and Entity:BecomeRagdollOnClient is a client function, absent
-- on a dedicated server. The server tells clients near him (net "TW_Corpse"), each makes its own corpse, and the bot,
-- still and not solid, is removed 0.2 s later so the message reaches clients while he exists.
-- Run with `luajit dev/tests/soldier_death_test.lua` from the addon. Everything the file touches at load is a stand-in.
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end end

local Any = setmetatable({}, {}) -- callable and indexable: whatever tw_soldier.lua asks for at load
getmetatable(Any).__index = function() return Any end
getmetatable(Any).__call = function() return Any end
local real = { print = print, pairs = pairs, ipairs = ipairs, type = type, tostring = tostring, tonumber = tonumber,
	math = math, string = string, table = table, select = select, unpack = unpack, setmetatable = setmetatable,
	getmetatable = getmetatable, pcall = pcall, error = error, rawget = rawget, rawset = rawset, next = next, bit = bit,
	dofile = dofile, os = os, io = io, require = require, assert = assert, loadfile = loadfile }
local env = setmetatable({}, { __index = function(_, k) local v = real[k] if v ~= nil then return v end return Any end })
env._G = env
env.ENT, env.TW, env.SERVER, env.CLIENT = {}, {}, true, false
env.isfunction = function(f) return type(f) == "function" end
env.SysTime = os.clock
local removals = {}
env.SafeRemoveEntityDelayed = function(ent, delay) removals[#removals + 1] = { Ent = ent, Delay = delay } end
env.hook = { Run = function() end, Add = function() end, Remove = function() end }

local chunk = assert(loadfile("lua/entities/tw_soldier.lua"))
setfenv(chunk, env)
chunk()
local OnKilled = env.ENT.OnKilled
check(type(OnKilled) == "function", "soldier death: ENT:OnKilled exists")

local dmg = { GetAttacker = function() return nil end, GetInflictor = function() return nil end }
local sent = {}
env.net = { Start = function(name) sent[#sent + 1] = { Name = name } end, WriteEntity = function(e) sent[#sent].Ent = e end,
	SendPVS = function(pos) sent[#sent].PVS = pos end, Receive = function() end }
local ragged, notSolid = 0, nil
local a = { BecomeRagdoll = function() ragged = ragged + 1 end, SetNotSolid = function(_, v) notSolid = v end,
	GetPos = function() return "here" end, GetModel = function() return "m" end }
OnKilled(a, dmg)
check(ragged == 0, "soldier death: the server never builds a ragdoll")
check(sent[1] and sent[1].Name == "TW_Corpse" and sent[1].Ent == a and sent[1].PVS == "here", "soldier death: clients near him are told")
check(a.TW_Dead == true and notSolid == true, "soldier death: the bot stops acting and is not solid")
check(removals[1] and removals[1].Ent == a and removals[1].Delay == 0.2, "soldier death: the bot is removed after 0.2 s")

print(("soldier_death: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
