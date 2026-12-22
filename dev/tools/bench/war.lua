-- A whole war with no game (dev/docs/BENCH.md): TW's own loader, bases, squads, commander and soldiers on a map's own floors
-- and ground, from the map's saved war. Writes the same pictures as the live channel's world.json, so one scorer
-- (spread.py) reads both.
--   luajit dev/tools/bench/war.lua --mapdir <folder from war_map.py> --out <file.json> [--map gm_marsh] [--minutes 20] [--seed 1]
--     [--root <addon>] [tw_<setting>=<value> ...] [--probe <file.lua>] [--trace] [--ways <file>] [--floors <file>]
-- --ways: the ways file TW reads in place of the game's own (ways_build.lua makes one). --floors: the one the bodies walk on,
-- when it is not the same (a build that knows only part of a map, on the whole map).
local Opt = { map = "gm_marsh", minutes = 20, seed = 1, every = 10, dt = 1 / 20, game = "C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/" }
local Args = { ... }
require("jit.opt").start("maxmcode=65536", "maxtrace=20000", "maxrecord=16000", "maxside=400", "maxsnap=2000", "sizemcode=128") -- the default code cache is far too small for all of TW: it is flushed and rebuilt all run long
Opt.root = (arg[0]:gsub("\\", "/"):gsub("dev/tools/bench/war%.lua$", ""))
if Opt.root == "" then Opt.root = "./" end
-- The reference war's own settings (report.json, Settings).
local Set = { safe_zone_time = 20, max_npcs = 48, drama = 1, max_units = 2, battle_mass = 5, performance = 1, rival = 1, squads_per_base = 6, arrive = 1, soldier_vehicle_damage = 2, player_role = 1, wreck_time = 4,
	at_aim_error = 3, at_launchers = 2, territory_layer = 1, territory_layer_z = 192, spectacle = 30, at_squad_price = 210, player_friend = 1, at_speed = 5000, reason = 1, at_cooldown = 20, at_squad_size = 4, at_range = 4063,
	pace = 100, hunt_players = 1 }
for i = 1, #Args do
	local k = Args[i]:match("^%-%-([%w_]+)$")
	if k then
		local v = Args[i + 1]
		if v == nil or v:match("^%-%-") then Opt[k] = true else Opt[k] = tonumber(v) or v end
	end
	local name, value = Args[i]:match("^tw_([%w_]+)=(.*)$")
	if name then Set[name] = value end
end
Opt.ways = Opt.ways or Opt.game .. "data/tw_bases/ways/" .. Opt.map .. ".txt"
Opt.reads = { ["tw_bases/maps/" .. Opt.map .. ".json"] = true, ["tw_bases/ways/" .. Opt.map .. ".txt"] = true }
if Opt.mapdir then
	for key, ext in pairs({ ground = ".txt", nav = ".nav", bsp = ".bsp" }) do Opt[key] = Opt[key] or tostring(Opt.mapdir):gsub("[/\\]+$", "") .. "/" .. Opt.map .. ext end
end
local Here = arg[0]:gsub("war%.lua$", "")
math.randomseed(Opt.seed)
for _ = 1, 10 do math.random() end

local M = assert(loadfile(Here .. "mock.lua"))()
assert(loadfile(Here .. "war_engine.lua"))(M, Opt)
local function Class(name, files)
	ENT = {}
	M.Dir = "entities/" .. name .. "/"
	for _, f in ipairs(files) do include(f) end
	M.Dir = nil
	M.Classes[name], ENT = ENT, nil
end
for name, value in pairs(Set) do M.SetCV("tw_" .. name, tostring(value)) end
include("autorun/tw_total_warfare.lua")
Class("tw_base", { "init.lua" })
for _, n in ipairs({ "tw_soldier", "tw_structure", "tw_missile" }) do Class(n, { "entities/" .. n .. ".lua" }) end

for _, ev in ipairs({ "Initialize", "InitPostEntity" }) do for _, fn in pairs(M.Hooks[ev] or {}) do M.Safe(fn) end end
-- The player of the reference recordings, standing where they stood.
local Me = M.Make("player", { px = Opt.px or 5815, py = Opt.py or 2925, pz = -95, Player = true, HP = 100 })
M.Humans[1] = Me
M.Safe(hook.Run, "PlayerInitialSpawn", Me)
if TW.Know and TW.Know.Install then -- what the client reports it can show (cl_know.lua): everything
	local have = {}
	for _, def in pairs(TW.Arch.ByName) do for _, mdl in ipairs(def.Models) do have[mdl] = true end end
	TW.Know.Install.Clients["0"] = { SProps = true, Episodes = true, Models = have }
end
M.Safe(hook.Run, "PlayerSpawn", Me)

local Shots, NextShot = {}, 0
local function Picture()
	local soldiers, sides = {}, {}
	for _, squad in ipairs(TW.Infantry.Squads) do
		for _, npc in ipairs(squad.Members) do
			if IsValid(npc) and npc:Health() > 0 then
				local v = npc.loco
				soldiers[#soldiers + 1] = { Side = squad.Base:GetFactionName(), Ent = npc.Index, Pos = { math.floor(npc.px), math.floor(npc.py), math.floor(npc.pz) }, HP = npc:Health(),
					Order = squad.Order and (squad.Order.Type or squad.Order.Kind) or nil, Speed = math.floor(math.sqrt(v.vx ^ 2 + v.vy ^ 2)), Squad = squad.Id, Enemy = IsValid(npc.Enemy) or nil }
			end
		end
	end
	for _, b in ipairs(TW.ActiveBases()) do sides[#sides + 1] = { Name = b:GetFactionName(), Supply = math.floor(b:GetPoints()), Pos = { math.floor(b.px), math.floor(b.py), math.floor(b.pz) } } end
	return { T = math.floor(M.Now), Soldiers = soldiers, Sides = sides, Deaths = M.Deaths, Shots = M.Shots, Hits = M.HitsN }
end
-- --probe <file.lua>: a chunk given the engine and TW; its returned function runs after every tick (find out why).
local Probe = Opt.probe and assert(loadfile(Opt.probe))(M, TW, Opt)
local Started = os.clock()
while M.Now < Opt.minutes * 60 do
	M.Tick()
	if Probe then Probe(M.Now) end
	if M.Now >= NextShot then NextShot = M.Now + Opt.every Shots[#Shots + 1] = Picture() end
end
if Opt.out then local f = assert(io.open(Opt.out, "w")) f:write(util.TableToJSON(Shots)) f:close() end
local Last, List, Total = Shots[#Shots], {}, 0
for e, n in pairs(M.Errors) do List[#List + 1] = { e, n } Total = Total + n end
table.sort(List, function(a, b) return a[2] > b[2] end)
io.write(string.format("%d game minutes in %.0f s: %d sides, %d men, %d deaths, %d shots, %d hits, %d errors of %d kinds\n", Opt.minutes, os.clock() - Started, #Last.Sides, #Last.Soldiers, M.Deaths, M.Shots, M.HitsN, Total, #List))
for i = 1, math.min(#List, Opt.errors or 12) do io.write(string.format("  %6d  %s\n", List[i][2], List[i][1])) end
