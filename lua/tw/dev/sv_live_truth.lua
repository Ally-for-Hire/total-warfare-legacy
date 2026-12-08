-- Dev tool: `tw_live_truth` reads level 1 of every pillar at once (lua/tw/sv_truth.lua) and
-- writes data/tw_live/truth.json, with what each read cost and the open checks of dev/FOUNDATIONS.md timed: TestPVS,
-- one reused trace and GetVisibleAreas, 1000 calls each. Read-only.
include("tw/sv_truth.lua")
local T = TW.Truth

local function Timed(fn, ...)
	local t0 = SysTime()
	local result = fn(...)
	return result, (SysTime() - t0) * 1000
end

-- Microseconds per call of fn over n calls.
local function PerCall(n, fn)
	local t0 = SysTime()
	for i = 1, n do fn(i) end
	return (SysTime() - t0) * 1e6 / n
end

local function Truth(ply)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local out, ms = { T = math.floor(CurTime()) }, {}
	for _, name in ipairs({ "Players", "Minds", "Map", "Install", "Bodies", "Forces", "History" }) do
		out[name], ms[name] = Timed(T[name])
	end
	out.Cost = { Last = T.Rows(T.Cost) }
	out.Rings = { Noise = T.Rows(T.Noise), Damage = T.Rows(T.Damage), Deaths = T.Rows(T.Deaths) }
	out.ReadMs = ms

	-- The open checks, from the host's eye.
	local host = player.GetHumans()[1]
	if IsValid(host) then
		local ex, ey, ez = host:GetShootPos():Unpack()
		out.Surface = T.Surface(host:GetPos():Unpack())
		local p = Vector()
		local checks = {}
		checks.TestPVS_us = PerCall(1000, function(i) p:SetUnpacked(ex + (i % 40) * 100 - 2000, ey + math.floor(i / 40) * 100 - 1250, ez) host:TestPVS(p) end)
		local aValue, bValue, trValue = Vector(ex, ey, ez), Vector(), {}
		local tr = { start = aValue, endpos = bValue, mask = MASK_VISIBLE, output = trValue }
		checks.Trace_us = PerCall(1000, function(i) bValue:SetUnpacked(ex + (i % 40) * 100 - 2000, ey + math.floor(i / 40) * 100 - 1250, ez) util.TraceLine(tr) end)
		local area = navmesh.IsLoaded() and navmesh.GetNavArea(host:GetPos(), 128)
		if area then
			checks.HostAreaVisible = #area:GetVisibleAreas()
			checks.GetVisibleAreas_us = PerCall(1000, function() area:GetVisibleAreas() end)
		end
		out.Checks = checks
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/truth.json", util.TableToJSON(out, true))
	MsgN("[TW-live] truth written")
end
-- A command that fails says so in a file: the console is not readable from outside the game.
local function Guarded(name, fn)
	concommand.Add(name, function(ply, ...)
		local ok, err = pcall(fn, ply, ...)
		file.Write("tw_live/" .. name .. "_error.json", util.TableToJSON({ T = math.floor(CurTime()), Ok = ok, Err = not ok and tostring(err) or nil }))
	end)
end
Guarded("tw_live_truth", Truth)

-- Level 2: what TW knows (sv_know.lua), in the same file as level 1 so both are read at the same moment.
include("tw/sv_know.lua")
local K = TW.Know
local function Count(words)
	local n = 0
	for _, w in ipairs(words or {}) do while w ~= 0 do w = bit.band(w, w - 1) n = n + 1 end end
	return n
end
local function Known(list, n)
	local out = {}
	for k = math.max(1, #list - n + 1), #list do local e = list[k] out[#out + 1] = { e.Kind, math.floor(e.T), math.floor(e.X), math.floor(e.Y), math.floor(e.Z) } end
	return out
end
local function Know(ply)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local m, out = K.Map or {}, { T = math.floor(CurTime()) }
	out.Map = { Name = m.Name, Cells = m.N, Words = m.W, Areas = m.Areas, Done = m.Done, Ready = m.Ready, NoNav = m.NoNav, BuildMs = m.BuildMs,
		SeenPerCell = m.Ready and m.N > 0 and Count(m.Vis[1]) or nil }
	out.Players = {}
	for id, o in pairs(K.Players) do
		out.Players[tostring(id)] = { Cell = o.Cell, Now = o.Cell and m.Vis and Count(m.Vis[o.Cell]), Soon = Count(o.Soon), Known = #o.Known, Last = Known(o.Known, 5) }
	end
	out.Sides = {}
	for name, s in pairs(K.Sides) do
		local known = {}
		for enemy, e in pairs(s.Known) do known[enemy] = { math.floor(e.T), math.floor(e.X), math.floor(e.Y), math.floor(e.Z) } end
		out.Sides[name] = { Souls = s.Souls, NowCells = Count(s.Now), Known = known }
	end
	local r = K.Rows
	local inCell = 0
	for i = 1, r.N do if r.Cell[i] > 0 then inCell = inCell + 1 end end
	out.Rows = { N = r.N, InACell = inCell }
	out.Install = { Server = K.Install.Server, Clients = K.Install.Clients, Shared = K.Shared() }
	out.Forces = K.Forces()
	out.History = { Chronicle = #K.Chronicle, Last = K.Chronicle[#K.Chronicle] }
	out.Budget = K.Budget()
	file.CreateDir("tw_live")
	file.Write("tw_live/know.json", util.TableToJSON(out, true))
	MsgN("[TW-live] know written")
end
Guarded("tw_live_know", Know)

-- Level 3: the rules (sv_rules.lua). Decides afresh and writes every decision, summed per pillar, to rules.json.
include("tw/sv_rules.lua")
local R = TW.Rules
-- `tw_live_rules search` also runs level 4's search on every squad first, as if the war had nothing for any of them
-- (on a map with zones it rarely has nothing); the war re-orders them at its next plan.
local function Rules(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	R.Decide()
	if args and args[1] == "search" and TW.Apply then
		for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do TW.Apply.Search(squad) end
	end
	local d, r, m = R.Now, K.Rows, K.Map
	if not d then file.Write("tw_live/rules.json", util.TableToJSON({ Waiting = "cells or profile not built" })) return end
	local out = { T = math.floor(CurTime()), Ms = d.Ms }
	-- Players: tiers by side, why a body, what each player witnessed, his hearing
	local tiers, noCell = {}, 0
	for i = 1, r.N do
		local side = tiers[r.Side[i] or "?"] or { Body = 0, Abstract = 0 }
		tiers[r.Side[i] or "?"] = side
		side[d.Tier[i]] = side[d.Tier[i]] + 1
		if r.Cell[i] == 0 then noCell = noCell + 1 end
	end
	out.Players = { Tiers = tiers, BodyNoCell = noCell, Witnessed = {} }
	for id, set in pairs(d.Witnessed) do
		local n = 0
		for _ in pairs(set) do n = n + 1 end
		local o = K.Players[id]
		out.Players.Witnessed[tostring(id)] = { Rows = n, Known = o and #o.Known, Cell = o and o.Cell, Use = o and o.Cell and d.Uses and d.Uses[o.Cell] }
	end
	-- Minds
	out.Minds = {}
	for side, t in pairs(d.Targets) do
		out.Minds[side] = t and { Enemy = t.Enemy, Age = math.floor(CurTime() - t.T), X = math.floor(t.X), Y = math.floor(t.Y), Z = math.floor(t.Z) } or "none"
	end
	-- Map
	local tally = { watch = 0, open = 0, cover = 0 }
	for _, use in ipairs(d.Uses or {}) do tally[use] = tally[use] + 1 end
	out.Map = { Cells = m.N, Median = d.UsesMid, Uses = tally }
	-- Install
	out.Install = { Kinds = d.Kinds, SProps = d.SProps, Machines = d.Machines, Waiting = d.Waiting }
	-- Bodies: the one Hit on the first rows, 25 damage
	out.Bodies = {}
	for i = 1, math.min(r.N, 3) do
		local hp, dead = R.Hit(r.HP[i], 25)
		out.Bodies[i] = { Side = r.Side[i], HP = r.HP[i], After25 = hp, Dead = dead }
	end
	-- Forces, History, Cost
	out.Forces = d.Purposes
	table.sort(d.Marks, function(a, b) return a.N > b.N end)
	out.History = { Deaths = #K.Chronicle, Marks = #d.Marks, Top = { d.Marks[1], d.Marks[2], d.Marks[3] } }
	out.Cost = { Cap = d.Cap, Ceiling = d.Ceiling, Bodies = r.N, Budget = d.Budget }
	-- Level 4: what the world did with the decisions (sv_apply.lua and its callers)
	local frozen, soldiers = 0, 0
	for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
		soldiers = soldiers + 1
		if soldier.TW_Far then frozen = frozen + 1 end
	end
	local a, squadOrders = TW.Apply or {}, {}
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		local o = squad.Order
		local key = o and (o.Type .. (o.Rule and ("/" .. o.Rule) or "")) or "none"
		squadOrders[key] = (squadOrders[key] or 0) + 1
		if o and o.Rule and isvector(o.Pos) and IsValid(squad.Base) then -- where the rule sent it, to put a camera there
			out.Posts = out.Posts or {}
			local side = squad.Base.GetFactionName and squad.Base:GetFactionName() or "?"
			out.Posts[#out.Posts + 1] = { Side = side, Why = o.Rule, X = math.floor(o.Pos.x), Y = math.floor(o.Pos.y), Z = math.floor(o.Pos.z) }
		end
	end
	out.Applied = { Orders = a.Orders, Scarred = a.Scarred, SoldierCap = TW.Infantry and TW.Infantry.NPCCap(), Soldiers = soldiers,
		Frozen = frozen, Hits = a.Hits, BadHits = a.BadHits, SquadOrders = squadOrders }
	file.Write("tw_live/rules.json", util.TableToJSON(out, true))
	MsgN("[TW-live] rules written")
end
Guarded("tw_live_rules", Rules)
