-- A server starts a map and a player walks about for a minute, with no war: the real loader and every server file run,
-- and TW must cost nothing. Then somebody wants a war, and all that it needs must start.
-- Run from the addon root:  luajit dev/tests/boot_test.lua
local Root = (arg and arg[0] or "dev/tests/boot_test.lua"):gsub("dev[/\\]tests[/\\]boot_test%.lua$", "")
dofile(Root .. "dev/tools/bench/mock.lua")
local Passed, Failed, print = 0, 0, function(text) io.write(text, "\n") end
local function Check(ok, text) if ok then Passed = Passed + 1 else Failed = Failed + 1 print("FAIL " .. text) end end

-- Whatever the mock lacks answers to anything with itself: only what this test counts matters here.
local Any = {}
local function Same() return Any end
setmetatable(Any, { __index = Same, __call = Same, __newindex = function() end, __concat = function() return "" end, __tostring = function() return "any" end,
	__add = Same, __sub = Same, __mul = Same, __div = Same, __unm = Same, __lt = function() return false end, __le = function() return false end })
local function Open(lib) return setmetatable(lib or {}, { __index = Same }) end
local OPTIONAL = { TW = true, ACF = true, GAMEMODE = true, CFW = true, AdvDupe2 = true, WireLib = true, CAMI = true }
setmetatable(_G, { __index = function(_, name) if OPTIONAL[name] then return nil end return name:find("^[A-Z][A-Z_0-9]+$") and 1 or Any end }) -- CAPITALS: an engine constant

local now, spent, timers, hooks, heavy = 0, 0, {}, {}, {} -- spent: s the engine has kept the server busy
local function Count(lib, name, result)
	lib[name] = function() heavy[name] = (heavy[name] or 0) + 1 return result end
end
CLIENT, SERVER = false, true
CurTime, SysTime = function() return now end, function() return now + spent end
isfunction, istable, isstring = function(v) return type(v) == "function" end, function(v) return type(v) == "table" end, function(v) return type(v) == "string" end
IsValid = function(e) return type(e) == "table" and e ~= Any and e.Valid == true end
SortedPairs = function(t)
	local keys, i = {}, 0
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	return function() i = i + 1 if keys[i] ~= nil then return keys[i], t[keys[i]] end end
end
hook = { Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end, Remove = function(event, id) if hooks[event] then hooks[event][id] = nil end end,
	Run = function() end, Call = function() end, GetTable = function() return hooks end }
timer = { Simple = function(dt, fn) timers[{}] = { At = now + dt, Fn = fn } end, Remove = function(name) timers[name] = nil end, Exists = function(name) return timers[name] ~= nil end,
	Create = function(name, dt, reps, fn) timers[name] = { At = now + dt, Every = dt, Left = reps > 0 and reps or nil, Fn = fn } end }
local Convar = { GetBool = function(s) return tonumber(s.V) ~= 0 end, GetInt = function(s) return math.floor(tonumber(s.V) or 0) end, GetFloat = function(s) return tonumber(s.V) or 0 end, GetString = function(s) return tostring(s.V) end }
CreateConVar = function(_, default) return setmetatable({ V = default }, { __index = Convar }) end
GetConVar = function() return nil end
local Player = Open({ Valid = true, IsPlayer = function() return true end, GetPos = function() return Vector(0, 0, 0) end, UserID = function() return 1 end, GetInfoNum = function(_, _, d) return d end })
player = Open({ GetHumans = function() return { Player } end, GetAll = function() return { Player } end })
file = Open({ Read = function() end, Exists = function() return false end, IsDir = function() return false end, Find = function() return {}, {} end, Size = function() return 1 end, Write = function() end })
util = Open({ TableToJSON = function() return "{}" end, JSONToTable = function() end, IsModelLoaded = function() return false end })
ents = Open({ FindByClass = function() return {} end, GetAll = function() return {} end })
navmesh = Open({ IsLoaded = function() return true end })
Count(util, "PrecacheModel") Count(util, "IsValidModel", true) Count(util, "PrecacheSound") Count(util, "TraceLine", { Hit = false }) Count(util, "TraceHull", { Hit = false })
Count(ents, "Create") Count(navmesh, "GetAllNavAreas", {})
game = Open({ GetMap = function() return "gm_test" end, IsDedicated = function() return true end, GetTimeScale = function() return 1 end })
net, engine, cvars = Open(net), Open(engine), Open({ AddChangeCallback = function() end })
MsgN, Msg = function() end, function() end
local Errors = {}
ErrorNoHalt = function(text) Errors[#Errors + 1] = tostring(text) end
ErrorNoHaltWithStack = ErrorNoHalt
AddCSLuaFile = function() end
local unread = 0
include = function(path)
	local ok, result = pcall(dofile, Root .. "lua/" .. path)
	if not ok then unread = unread + 1 Errors[#Errors + 1] = path .. ": " .. tostring(result) return end
	return result
end

local function Do(fn) local ok, why = pcall(fn) if not ok then Errors[#Errors + 1] = tostring(why) end end
local function Run(event) for _, fn in pairs(hooks[event] or {}) do Do(fn) end end
local function Pass(seconds)
	for _ = 1, seconds * 10 do
		now = now + 0.1
		local due = {}
		for name, t in pairs(timers) do if t.At <= now then due[#due + 1] = name end end
		for _, name in ipairs(due) do
			local t = timers[name]
			if t then
				if not t.Every then timers[name] = nil
				else
					t.At = now + t.Every
					if t.Left then t.Left = t.Left - 1 if t.Left == 0 then timers[name] = nil end end
				end
				Do(t.Fn)
			end
		end
		Run("Tick") Run("Think")
	end
end

include("autorun/tw_total_warfare.lua")
local Classes = {}
for _, class in ipairs({ "tw_soldier", "tw_missile", "tw_structure" }) do ENT = {} include("entities/" .. class .. ".lua") Classes[class] = ENT end
Run("InitPostEntity")
Pass(60)
local cost = {}
for name, n in pairs(heavy) do cost[#cost + 1] = name .. " " .. n end
table.sort(cost)
Check(#cost == 0, "boot: with no war wanted no model, sound, entity, trace or navmesh is asked for in the first minute (" .. table.concat(cost, ", ") .. ")")
local jobs = {}
for name in pairs(TW.Jobs) do jobs[#jobs + 1] = name end
Check(#jobs == 0, "boot: with no war wanted no work is running (" .. table.concat(jobs, " ") .. ")")
Check(TW.Asleep == true, "boot: a new map starts asleep")

-- The map builds only have to start here (this mock has no ground to walk); the warm-ups run to their end.
local started, RunJob, MAP = {}, TW.Job, { nav_build = true, ways_build = true, know_cells = true }
TW.Job = function(name, fn) started[name] = true if not MAP[name] then RunJob(name, fn) end end
local most, step = 0, TW.StepJobs
TW.StepJobs = function() local before = heavy.PrecacheModel or 0 step() most = math.max(most, (heavy.PrecacheModel or 0) - before) end
file.AsyncRead = function(_, _, done) timer.Simple(0.1, done) return 0 end
util.PrecacheModel = (function(count) return function() count() spent = spent + 0.01 end end)(util.PrecacheModel) -- a load takes 10 ms
-- The tool is held and its menu asks for its state: still nothing, but the tool says what the click will cost.
TOOL, language = { GetStage = function(s) return s.Stage end, SetStage = function(s, n) s.Stage = n end, Stage = 0,
	GetClientNumber = function() return 0 end, GetClientInfo = function(s) return s.Side end, Side = "combine" }, { Add = function() end }
include("weapons/gmod_tool/stools/total_warfare.lua")
local Tool = TOOL
if Tool.Deploy then Tool:Deploy() end
Tool:Think()
Pass(30)
Check(TW.Asleep and next(TW.Jobs) == nil and next(started) == nil and Tool.Stage == 0, "tool: holding it loads nothing and warns of the first base")
local said = {}
for _, row in ipairs(TW.War.Problems(true)) do said[row.Id] = true end
Check(said.asleep and not said.nav_missing, "menu: it says that the first base loads the models")
local Standing, Bases = {}, TW.ActiveBases
local function Place(id)
	local name = TW.FactionData.Get(id).Name
	Standing[#Standing + 1] = Open({ Valid = true, TWState = { Roster = {} }, GetFactionName = function() return name end, GetInfantryKind = function() return "" end, GetPos = function() return Vector(0, 0, 0) end })
	TW.Wake()
	for _, fn in pairs(hooks.OnEntityCreated) do Do(function() fn(setmetatable({ Valid = true, GetClass = function() return "tw_base" end }, { __index = Same })) end) end
end
TW.ActiveBases = function() return { unpack(Standing) } end
Place("combine")
local asked, Left = 0, TW.Draw.Left -- the first thing a squad that may come asks
TW.Draw.Left = function() asked = asked + 1 return 0 end
TW.Infantry.SpawnSquad(Standing[1], nil, "rifle", 1)
Check(asked == 0, "wake: no squad comes before its models are asked for")
timer.Remove("TW_Prepare")
local began = TW.Nav.Began
TW.Nav.Began = -99
TW.Infantry.SpawnSquad(Standing[1], nil, "rifle", 1)
Check(asked == 1, "wake: and nothing else holds it")
TW.Nav.Began, TW.Draw.Left = began, Left
TW.WakeList.prepare()
Pass(1)
Tool:Think()
Check(Tool.Stage == 1, "tool: the warning goes once the side is on the map")
Tool.Side = "zombies"
Tool:Think()
Check(Tool.Stage == 0, "tool: and is back for a side that has not been on it")
for _, name in ipairs({ "nav_build", "ways_build", "inf_warmup", "veh_warmup", "prop_warmup", "sound_warmup", "know_cells" }) do
	Check(started[name], "wake: " .. name .. " starts once a war is wanted")
end
Pass(300)
Check(next(TW.Jobs) == nil, "wake: every warm-up ends")
local broken
for _, text in ipairs(Errors) do if text:find("_warmup", 1, true) then broken = text end end
Check(not broken, "wake: and none breaks (" .. tostring(broken) .. ")")
local loaded = heavy.PrecacheModel or 0
Check(loaded > 10 and loaded < 60 and most == 1, "wake: a load that takes time is the only one of its tick (" .. loaded .. " models, at most " .. most .. " in a tick)")
TW.Infantry.Prepare()
Pass(60)
Check(heavy.PrecacheModel == loaded, "wake: another side loads only what is new")
Check(TW.Warmed("rigs") == false, "wake: what most wars never build is not loaded until somebody wants to build it")
Pass(120)
Check(TW.Warmed("rigs") and heavy.PrecacheModel > loaded, "wake: and then it is")
local kinds = TW.Infantry.InPlay()
Check(kinds.combine and not kinds.zombies and not kinds.antlions, "wake: only the side placed is made ready")
started = {}
Place("zombies")
Pass(300)
Check(started.inf_warmup and TW.Infantry.InPlay().zombies, "wake: another side placed later is made ready too")
Check(heavy.PrecacheModel >= loaded, "wake: nothing is loaded twice")
Check(TW.Nav.BuiltFor == nil, "wake: the walking graph asks for the bases when its build runs, not when the first of them appears")
-- A warm-up replaced while it was still reading a model leaves that model to the next one.
TW.Job("inf_warmup", function() TW.Precache("models/late.mdl") end)
TW.StepJobs()
local before = heavy.PrecacheModel
TW.Job("inf_warmup", function() TW.Precache("models/late.mdl") end)
Pass(5)
Check(heavy.PrecacheModel == before + 1, "wake: a load cut short is done by the next warm-up")
-- A base placed while TW was off is found when it is switched on.
TW.ActiveBases, TW.Asleep = function() return { Player } end, true
TW.Switch.Resume()
Check(TW.Asleep == false, "wake: switching TW on wakes it when a base stands")
TW.ActiveBases = Bases

-- The vehicle lanes' cache: what was saved comes back, read over many steps; an older, cut or altered file is refused.
local VN, pieces, steps = TW.VNav, {}, 0
util.Compress = function(text) pieces[#pieces + 1] = text return "piece" .. #pieces end
util.Decompress = function(piece) return pieces[tonumber(piece:match("%d+"))] end
util.TableToJSON = function(t) return "{" .. t.W .. "," .. t.H .. "," .. t.N .. "}" end
util.JSONToTable = function(text) local w, h, n = text:match("^{(%d+),(%d+),(%d+)}$") return w and { W = tonumber(w), H = tonumber(h), N = tonumber(n), Step = 160, X0 = -9, Y0 = -9 } end
TW.Nav.Source, TW.Nav.Count, TW.Yield = "navmesh", 1, function() steps = steps + 1 end
local side, start, z = 200, {}, {}
for i = 1, side * side do start[i], z[i] = i, i % 7 * 100 - 300 end
start[side * side + 1] = side * side + 1
local n = #z
local text = VN.Encode({ W = side, H = side, Start = start, Z = z, Cl = ("\3"):rep(n), E = ("\1\2"):rep(n * 4), L = ("\5"):rep(n * 8) })
local file_ = VN.Pack(text)
steps = 0
local back = VN.Decode(VN.Unpack(file_))
local same = back and back.Cl == ("\3"):rep(n) and back.E == ("\1\2"):rep(n * 4) and back.L == ("\5"):rep(n * 8)
for i = 1, n do same = same and back.Z[i] == z[i] and back.Start[i] == start[i] end
Check(same, "lanes: the cache gives back what was saved")
Check(steps >= 30, "lanes: it is read in many short steps (" .. steps .. ")")
Check(VN.Unpack("TWZ1\n6\npiece1") == "" and VN.Unpack(file_:sub(1, -2)) == "" and not VN.Decode(text:sub(1, -2)) and not VN.Decode("") and not VN.Decode("{9999999,9999999,1}\n"),
	"lanes: an older, cut or altered file is refused")

-- A soldier dies: the game, its kill feed and other addons hear of it only when a player did it.
local told, quiet = {}, hooks.OnNPCKilled.TW_QuietDeath
hook.Run = function(event, _, by) told[event] = by or true end
local Soldier, squad = Classes.tw_soldier, { Kind = "zombies", Base = {} }
local function Man(fields)
	for key, value in pairs({ Valid = true, TW_Squad = squad, GetPos = function() return Vector(0, 0, 0) end, IsPlayer = function() return false end, IsVehicle = function() return false end,
		GetClass = function() return "tw_soldier" end, Health = function() return 60 end, GetForward = function() return Vector(1, 0, 0) end }) do
		if fields[key] == nil then fields[key] = value end
	end
	return setmetatable(fields, { __index = function(_, key) if key:find("^TW_") or key == "Enemy" or key == "Arch" then return nil end return Same end })
end
local function Death(man, by)
	told = {}
	Do(function() Soldier.OnKilled(man, { GetAttacker = function() return by end, GetInflictor = function() return by end }) end)
	return told
end
local zombie, rebel = Man({ Arch = TW.Arch.Get("fastzombie") }), Man({ TW_Squad = { Kind = "rebels", Base = {} } })
Check(Death(zombie, Player).OnNPCKilled == Player and told.TW_NPCKilled == Player and quiet(zombie, Player) == nil, "feed: a player's kill goes out like any NPC's death")
Check(Death(zombie, rebel).TW_NPCKilled == rebel and told.OnNPCKilled == nil and quiet(zombie, rebel) == true, "feed: soldiers killing each other stay out of it")
told = {}
Check(quiet(Man({ GetClass = function() return "npc_citizen" end }), Player) == nil and told.TW_NPCKilled == Player, "feed: a soldier of the older engine still tells TW")
Check(TW.FeedName(zombie) == "#npc_fastzombie" and TW.FeedName(rebel) == "#npc_citizen_rebel" and TW.FeedName(Man({ TW_Squad = false })) == nil, "feed: soldiers go by the game's own names")
Check(TW.FeedName(Man({ Arch = TW.Arch.Get("antlionworker") })) == "#npc_antlion_worker", "feed: the antlion worker too")

-- Dressed like a player: the men wear his model, a creature among them keeps its body.
local WORN, include_ = "models/player/alyx.mdl", include
isvector, isnumber, isbool = function(v) return getmetatable(v) == getmetatable(Vector(0, 0, 0)) end, function(v) return type(v) == "number" end, function(v) return type(v) == "boolean" end
player_manager = { TranslateToPlayerModelName = function(model) return model:lower() == WORN and "alyx" or "kleiner" end,
	TranslatePlayerModel = function(name) return name == "alyx" and WORN or "models/player/kleiner.mdl" end }
include = function(path) return include_(path == "shared.lua" and "entities/tw_base/shared.lua" or path) end
ENT = {}
include("entities/tw_base/init.lua")
local Class = ENT
local base = setmetatable({ Valid = true, TWState = { Roster = {} }, GetFactionName = function() return "Combine" end, GetInfantryKind = function() return "" end,
	GetPos = function() return Vector(0, 0, 0) end, GetForward = function() return Vector(1, 0, 0) end, GetFactionColor = function() return Vector(1, 0, 0) end },
	{ __index = function(_, key) if key:find("^TW_") then return nil end return Class[key] or Same end })
base:ApplyConfig({ Dress = "models/player/Alyx.mdl" })
Check(base.TW_Dress == WORN and base:GetConfig().Dress == WORN, "dress: a base keeps what its men wear, in a save too")
base:ApplyConfig({ Dress = "models/props_c17/oildrum001.mdl" })
base:ApplyConfig({ Dress = { "junk" } })
Check(base.TW_Dress == WORN, "dress: anything but a player model of this server is refused")
local made = {}
ents.Create = function(class)
	made[#made + 1] = Man({ TW_Squad = false, GetClass = function() return class end, SetPlayerColor = function(man, color) man.Shirt = color end })
	return made[#made]
end
util.TraceHull = function() return { Hit = true, HitPos = Vector(0, 0, 0) } end
timer.Remove("TW_Prepare")
TW.Nav.Began, TW.Draw.Left, TW.Rules.Fielded, TW.Infantry.Room = -99, function() end, function() return true end, function() return 99 end
local function Squad()
	made = {}
	Do(function() TW.Infantry.SpawnSquad(base, nil, "rifle", 6) end)
	local worn, own, creature = 0, 0
	for _, man in ipairs(made) do
		if rawget(man, "TWArch") then creature = man.TWModel elseif man.TWModel == WORN then worn = worn + 1 else own = own + 1 end
	end
	return worn, own, creature
end
local worn, own, creature = Squad()
Check(worn == 5 and own == 0 and creature == "models/hunter.mdl", "dress: every man of the squad wears it, the hunter does not (" .. worn .. ", " .. own .. ", " .. tostring(creature) .. ")")
Check(made[1].Shirt == Vector(1, 0, 0), "dress: their shirts have the side's colour")
-- A dupe or a save brings the whole table back: another session's clock, and whatever somebody wrote into it.
base.TW_Dress, base.TW_HitAt, base.TW_FallAt, base.TW_Draw, base.TWState.BackoffUntil = "models/props_c17/oildrum001.mdl", 9e9, 9e9, { Left = 7, Strike = 9e9 }, 9e9
base:OnDuplicated()
Check(not (base.TW_Dress or base.TW_HitAt or base.TW_FallAt or base.TWState.BackoffUntil or base.TW_Draw.Strike) and base.TW_Draw.Left == 7, "save: a base keeps its men to come and no moment of the old clock")
worn, own = Squad()
Check(worn == 0 and own == 5, "dress: nobody else wears it")
local line
TW.Infantry.Occupy.Say(Man({ GetModel = function() return WORN end, EmitSound = function(_, name) line = name end }), "win")
Check(line and line:find("^vo/npc/female01/"), "dress: she speaks with a woman's voice (" .. tostring(line) .. ")")

local atWeapons = TW.Infantry.ATWeapons
TW.Infantry.ATWeapons = function() return { "weapon_rpg" } end
for _, pair in ipairs(TW.Infantry.WarmPairs()) do
	if not (TW.Arch.Get(pair[3]) or pair[2].Models) then Check(false, "warm-up: " .. pair[1] .. " has no body to carry " .. pair[3]) end
end
TW.Infantry.ATWeapons = atWeapons
Check(#TW.Infantry.WarmPairs({ zombies = true }) > 0, "warm-up: creatures are warmed too")

-- An enemy base falls: whoever has nobody to shoot at cheers, and half of them fire into the air.
util.TableToJSON, TW.BasesHostile = function() return "{}" end, function(a, b) return a ~= b end
for _, event in ipairs({ "ShutDown", "TW_BaseFell" }) do -- hook.Run stops at the first listener that returns anything
	for id, fn in pairs(hooks[event]) do
		local ran, answer = pcall(fn, { Valid = true, GetPos = function() return Vector() end })
		Check(ran and answer == nil, "events: " .. id .. " lets others hear " .. event .. " too (" .. tostring(answer) .. ")")
	end
end
local ours, theirs, shouts = { Valid = true }, { Valid = true }, 0
local free, busy, loser = Man({}), Man({ Enemy = zombie }), Man({})
TW.Infantry.Squads = { { Base = ours, Members = { free, Man({}), busy } }, { Base = theirs, Members = { loser } } }
TW.Infantry.Occupy.Say = function(_, what) if what == "win" then shouts = shouts + 1 end end
timer.Simple = function(_, fn) Do(fn) end
hooks.TW_BaseFell.TW_Cheer(theirs)
Check(shouts == 2 and free.TW_SupUntil > now and free.TW_SupAt.z > 500, "victory: the winners shout, and fire into the sky")
Check(not busy.TW_SupUntil and not loser.TW_SupUntil, "victory: not a man who is still fighting, nor the losers")

if unread > 0 or (arg and arg[1] == "-v") then for i = 1, math.min(#Errors, 30) do print("  " .. Errors[i]:sub(1, 220)) end end
Check(unread == 0, "boot: every server file loads (" .. unread .. " did not)")
print(string.format("boot: %d passed, %d failed", Passed, Failed))
os.exit(Failed == 0 and 0 or 1)
