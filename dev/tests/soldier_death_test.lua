-- Headless test of a soldier's death (lua/entities/tw_soldier.lua ENT:OnKilled), level 6 Bodies. Live, the NextBot had no
-- BecomeRagdollOnClient, so the server-ragdoll branch ran and the engine kept the bot 2.0 s. Removing it at 0.2 s took the
-- falling body away (no body where it died, twice; a body falling with the engine's 2 s). For those 2 s the bot stays in
-- its squad's list (dropped on removal), which only relations and the soldier cap read; TW's rows skip health 0. So that
-- branch leaves the removal to the engine.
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
local removals = {}
env.SafeRemoveEntityDelayed = function(ent, delay) removals[#removals + 1] = { Ent = ent, Delay = delay } end
env.hook = { Run = function() end, Add = function() end, Remove = function() end }

local chunk = assert(loadfile("lua/entities/tw_soldier.lua"))
setfenv(chunk, env)
chunk()
local OnKilled = env.ENT.OnKilled
check(type(OnKilled) == "function", "soldier death: ENT:OnKilled exists")

local dmg = { GetAttacker = function() return nil end, GetInflictor = function() return nil end }
-- Branch 1: the engine offers a client ragdoll.
local ragOnClient = 0
local a = { BecomeRagdollOnClient = function() ragOnClient = ragOnClient + 1 end }
OnKilled(a, dmg)
check(ragOnClient == 1 and removals[1] and removals[1].Ent == a and removals[1].Delay == 0.2,
	"soldier death: with a client ragdoll the bot is removed after 0.2 s")
-- Branch 2: no client ragdoll (a NextBot on the owner's build): a server ragdoll, and the engine's own removal.
removals = {}
local ragged = 0
local b = { BecomeRagdoll = function() ragged = ragged + 1 end }
OnKilled(b, dmg)
check(ragged == 1, "soldier death: without a client ragdoll the server ragdoll is made")
check(removals[1] == nil, "soldier death: without a client ragdoll the engine removes the bot, after its body has fallen")

print(("soldier_death: %d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
