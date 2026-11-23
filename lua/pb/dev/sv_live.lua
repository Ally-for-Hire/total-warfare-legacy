-- Live play reports for the owner's own game (dev/tools/live.py, dev/docs/LIVE.md). With pb_live 1 the server writes
-- data/pb_live/report.json every REPORT_EVERY s: Lua errors (PB and other addons), tick health, units and their
-- trouble, team kills, paste and prop-protection counters, and why each human's own seats can or cannot be entered.
-- `pb_live_report` writes one now; `pb_live_report seats` also asks every CanPlayerEnterVehicle hook by name which
-- one refuses the player's own seats (explicit only: some hooks show the player a warning when asked).

PB = PB or {}
PB.Live = PB.Live or {}
local L = PB.Live
L.Errors = L.Errors or {}
local CV = CreateConVar("pb_live", "0", FCVAR_ARCHIVE, "1 = write data/pb_live/report.json every 10 s for dev/tools/live.py.", 0, 1)
local REPORT_EVERY, MAX_ERRORS, MAX_SEATS = 10, 40, 8 -- 10 s windows: a 60 s mean hid the bursts a player feels
local SysTime, max, floor = SysTime, math.max, math.floor

local function Reset() L.Ticks, L.TickSum, L.TickMax, L.Over50, L.Over100, L.TeamKills, L.Since = 0, 0, 0, 0, 0, 0, CurTime() end
if not L.Since then Reset() end

-- Server frame health between reports (wall time between ticks: what the player feels as lag).
local LastT
hook.Add("Tick", "PB_LiveTick", function()
	if not CV:GetBool() then LastT = nil return end
	local now = SysTime()
	if LastT then
		local ms = (now - LastT) * 1000
		L.Ticks, L.TickSum, L.TickMax = L.Ticks + 1, L.TickSum + ms, max(L.TickMax, ms)
		if ms > 50 then L.Over50 = L.Over50 + 1 end
		if ms > 100 then L.Over100 = L.Over100 + 1 end
	end
	LastT = now
end)

-- Lua errors, deduplicated by their first line; PB's own are flagged.
hook.Add("OnLuaError", "PB_Live", function(err, realm, stack, name)
	if not CV:GetBool() then return end
	local text = tostring(err)
	local key = text:sub(1, 140)
	local e = L.Errors[key]
	if not e then
		if table.Count(L.Errors) >= MAX_ERRORS then return end
		local top = type(stack) == "table" and type(stack[1]) == "table" and (stack[1].File or stack[1].short_src) or ""
		local low = string.lower(text .. " " .. tostring(top) .. " " .. tostring(name))
		e = { Text = text:sub(1, 300), Addon = tostring(name or ""), Realm = tostring(realm or ""), N = 0, PB = low:find("pb_npc_bases", 1, true) ~= nil or low:find("lua/pb/", 1, true) ~= nil, First = floor(CurTime()) }
		L.Errors[key] = e
	end
	e.N, e.Last = e.N + 1, floor(CurTime())
end)

-- Team kills: a soldier or vehicle killed by its own side.
local function SideOf(e)
	if not IsValid(e) then return end
	if e.PB_Squad then return e.PB_Squad.Base end
	if e.PB_Unit then return e.PB_Unit.Base end
	if e.PB_ATM then return e.PB_ATM.Squad and e.PB_ATM.Squad.Base end
end
hook.Remove("OnNPCKilled", "PB_LiveTK")
hook.Add("PB_NPCKilled", "PB_LiveTK", function(npc, att, inf)
	if not (CV:GetBool() and npc.PB_Squad) then return end
	local s = SideOf(att) or SideOf(inf)
	if s and not PB.BasesHostile(s, npc.PB_Squad.Base) then L.TeamKills = L.TeamKills + 1 end
end)
hook.Add("PB_UnitDied", "PB_LiveTK", function(u, k)
	if CV:GetBool() and k and k ~= u and not PB.BasesHostile(k.Base, u.Base) then L.TeamKills = L.TeamKills + 1 end
end)

--- Why a player's own seat would refuse them, without asking hooks (no side effects): ACF crew and legality state.
local function SeatState(ply, seat)
	local s = { Class = seat:GetClass(), Model = seat:GetModel(), PB = seat.PB_Unit ~= nil }
	local con = seat.CFW_GetContraption and seat:CFW_GetContraption()
	if con then
		s.AllCrewKilled = con.ACF_AllCrewKilled or false
		local crews, unlinked = 0, 0
		for e in pairs(con.ents or {}) do
			if IsValid(e) and e:GetClass() == "acf_crew" then
				crews = crews + 1
				if not next(e.Targets or {}) then unlinked = unlinked + 1 end
			end
		end
		s.Crews, s.UnlinkedCrews = crews, unlinked
	end
	s.SeatRestricted = seat:GetTable().ACF_Restricted or false
	if seat.ACF then s.LegalSeat = seat.ACF.LegalSeat end
	return s
end

--- Asks each CanPlayerEnterVehicle hook on its own which one refuses (explicit command only: hooks may notify).
local function AskHooks(ply, seat)
	local out = {}
	for name, fn in pairs(hook.GetTable().CanPlayerEnterVehicle or {}) do
		local ok, r = pcall(fn, ply, seat, 0)
		if not ok then out[tostring(name)] = "error: " .. tostring(r):sub(1, 120)
		elseif r == false then out[tostring(name)] = "REFUSES" end
	end
	local ok, gm = pcall(function() return GAMEMODE.CanPlayerEnterVehicle and GAMEMODE:CanPlayerEnterVehicle(ply, seat, 0) end)
	out["(gamemode)"] = ok and tostring(gm) or "error"
	return out
end

function L.Build(withHooks)
	local sched = PB.Sched and PB.Sched.Stats or {}
	local function PatchState() -- patch registry: entry name -> true while our replacement is in its slot, else why not
		local t = {}
		for _, n in ipairs(PB.Patches and PB.Patches.Order or {}) do
			t[n] = PB.Patches.Installed(n) or PB.Patches.ByName[n].Why or false
		end
		return t
	end
	local r = {
		Map = game.GetMap(), Time = floor(CurTime()), Window = floor(CurTime() - L.Since),
		Tick = { N = L.Ticks, AvgMs = L.Ticks > 0 and L.TickSum / L.Ticks or 0, MaxMs = L.TickMax, Over50 = L.Over50, Over100 = L.Over100 },
		PB = { AvgMs = sched.AvgMs, PeakMs = sched.PeakMs, HeapKB = floor(collectgarbage("count")),
			-- what the slow PB ticks (over 30 ms) spent their time on, and the GC steps that could not be split
			Slow = sched.Slow, GcLong = sched.GcLong or 0, GcLongMaxMs = sched.GcLongMaxMs or 0, GcLongLast = sched.GcLongLast, GcCycles = sched.GcCycles or 0 },
		TeamKills = L.TeamKills, Errors = {}, Units = {}, Players = {},
		Counters = {
			Recycled = PB.Units and PB.Units.Recycled or 0, GaveUp = PB.Units and PB.Units.GaveUp or 0,
			TurnChanges = PB.Units and PB.Units.TurnChanges or 0, ThrottleChanges = PB.Units and PB.Units.ThrottleChanges or 0, WallReplans = PB.Units and PB.Units.WallReplans or 0, Rearmed = PB.Units and PB.Units.Rearmed or 0, RearmedForward = PB.Units and PB.Units.RearmedForward or 0, Resupplied = PB.Resupply and PB.Resupply.Served or 0,
			BanterSaid = PB.Banter and PB.Banter.Said or 0, SeatSkipped = PB.ACFGuards and PB.ACFGuards.SeatSkipped or 0, SeatGuard = PB.ACFGuards and ACF and ACF.GenerateLuaSeat == PB.ACFGuards.SeatGuarded or false,
			Stalls = PB.Units and PB.Units.StallWhy or {}, Deaths = PB.Units and PB.Units.DeathWhy or {}, WaterEscapes = PB.Units and PB.Units.WaterEscapes or 0, Drowned = PB.Units and PB.Units.Drowned or 0,
			NavStrictMiss = PB.Nav and PB.Nav.Stats and PB.Nav.Stats.StrictMiss or 0,
			Patches = PatchState(),
			PPRejected = PB.ACFGuards and PB.ACFGuards.CPPISwallowed or 0, PPWorld = PB.ACFGuards and PB.ACFGuards.CPPIWorld or 0,
			NPCs = PB.Infantry and PB.Infantry.NPCCount and PB.Infantry.NPCCount() or 0,
			InfantryEngine = PB.CV.InfantryEngine and PB.CV.InfantryEngine:GetInt() or 0, Soldiers = #ents.FindByClass("pb_soldier"),
			SoldiersFaked = (function() local n = 0 for _, e in ipairs(ents.FindByClass("pb_soldier")) do if e.WalkD then n = n + 1 end end return n end)(),
			SoldiersUnseen = (function() local n = 0 for _, e in ipairs(ents.FindByClass("pb_soldier")) do if e.PB_Far then n = n + 1 end end return n end)(),
			-- Soak gate (PLAN Phase 7): whole-server entity and hook counts and PB's own task count stay flat over hours.
			Anim = PB.LiveAnim and PB.LiveAnim.Last or nil, -- broken animation a human could see (sv_live_anim.lua)
			Ents = #ents.GetAll(), PBTasks = table.Count(PB.Sched.Tasks or {}),
			Hooks = (function() local n = 0 for _, t in pairs(hook.GetTable()) do n = n + table.Count(t) end return n end)(),
		},
		Paste = PB.Vehicles and PB.Vehicles.PasteStats and { Count = PB.Vehicles.PasteStats.Count, MaxMs = PB.Vehicles.PasteStats.MaxMs, Fallbacks = PB.Vehicles.PasteStats.Fallbacks,
			Last = PB.Paste and PB.Paste.Last, Worst = PB.Paste and PB.Paste.Stats, Spikes = PB.Paste and PB.Paste.Spikes } or nil,
	}
	r.GiveUps = PB.Units and PB.Units.GiveUps or {}
	r.Recycles = PB.Units and PB.Units.Recycles or {}
	r.Gov = PB.Gov and { Scale = PB.Gov.Scale, Why = PB.Gov.LastWhy, Log = PB.Gov.Log } or nil
	r.Sleep = PB.Units and { Sleeps = PB.Units.Sleeps or 0, Wakes = PB.Units.Wakes or {}, Ghosts = PB.Units.Ghosts or 0, SettleBlind = PB.Units.SettleBlind or 0, Rescued = PB.Units.Rescued or 0, Relocations = PB.Units.Relocations or 0 } or nil
	r.Brain = PB.Brain and { Stats = PB.Brain.Stats, Last = { unpack(PB.Brain.Log or {}, 1, 10) } } or nil
	r.Nav = { Source = PB.Nav.Source, Nodes = PB.Nav.Count, Lanes = PB.VNav and PB.VNav.Ready or false, LaneStats = PB.VNav and PB.VNav.Stats }
	for _, e in pairs(L.Errors) do r.Errors[#r.Errors + 1] = e end
	table.sort(r.Errors, function(a, b) return a.N > b.N end)
	for _, u in ipairs(PB.Units and PB.Units.All() or {}) do
		if u.Alive then
			r.Units[#r.Units + 1] = { Name = u.Entry and u.Entry.Name, Base = IsValid(u.Base) and u.Base:GetFactionName() or "?", Why = u.Why,
				Stuck = u.StuckTotal, FF = u.FFHeld, Hold = u.InHold or false, Casemate = u.Casemate, Dormant = u.Dormant or false, Fake = u.Fake or false, UnseenS = u.LastSeen and math.floor(CurTime() - u.LastSeen) or -1, Ghost = u.Ghost or false, GhostDist = math.floor(u.GhostDist or 0),
				SleptS = math.floor((u.SleptTotal or 0) + (u.Dormant and CurTime() - (u.SleptAt or CurTime()) or 0)) }
		end
	end
	r.Focused = true
	for _, ply in ipairs(player.GetHumans()) do if ply:GetInfoNum("pb_live_focus", 1) == 0 then r.Focused = false end end
	for _, ply in ipairs(player.GetHumans()) do
		local p = { Name = ply:Nick(), InVehicle = ply:InVehicle(), Seats = {} }
		for _, e in ipairs(ents.GetAll()) do
			if #p.Seats >= MAX_SEATS then break end
			if e:IsVehicle() and e.CPPIGetOwner and e:CPPIGetOwner() == ply then
				local s = SeatState(ply, e)
				if withHooks then s.Hooks = AskHooks(ply, e) end
				p.Seats[#p.Seats + 1] = s
			end
		end
		r.Players[#r.Players + 1] = p
	end
	return r
end

function L.Write(withHooks)
	file.CreateDir("pb_live")
	file.Write("pb_live/report.json", util.TableToJSON(L.Build(withHooks), true))
	Reset()
end

timer.Create("PB_LiveReport", REPORT_EVERY, 0, function() if CV:GetBool() then L.Write(false) end end)

--- Every seat and crew entity with its prop-protection owner (who owns what decides links, armour and entry).
local function Owners()
	local out = {}
	for _, e in ipairs(ents.GetAll()) do
		if e:IsVehicle() or e:GetClass() == "acf_crew" then
			local o = e.CPPIGetOwner and e:CPPIGetOwner()
			local np = NADMOD and NADMOD.Props and NADMOD.Props[e:EntIndex()]
			out[#out + 1] = { Ent = tostring(e), Owner = tostring(o), Nadmod = np and tostring(np.Name) or "none", PB = e.PB_Unit ~= nil,
				Links = e:GetClass() == "acf_crew" and table.Count(e.Targets or {}) or nil, Spawner = tostring(e.PB_LiveSpawner) }
			if #out >= 60 then break end
		end
	end
	return out
end

-- Lag profile: times every per-tick hook of every addon by name for Seconds, plus an entity census (by class, and
-- awake physics objects: what the physics solver is actually simulating) and the engine's own server frame time.
local PROF_EVENTS = { "Think", "Tick", "PlayerTick", "SetupMove", "Move", "FinishMove", "PlayerPostThink", "ShouldCollide",
	"EntityTakeDamage", "OnEntityCreated", "PlayerThink", "PhysicsCollide", "Tick" }
local function FrameMs() if engine.ServerFrameTime then local a, b = engine.ServerFrameTime() return a * 1000, (b or 0) * 1000 end return -1, -1 end
function L.Profile(seconds, done)
	for _, s in ipairs(L.ProfSaved or {}) do hook.Add(s[1], s[2], s[3]) end -- a run that died left its wrappers
	local saved, cost, calls = {}, {}, {}
	L.ProfSaved = saved
	local seen = {}
	for _, ev in ipairs(PROF_EVENTS) do
		if not seen[ev] then
			seen[ev] = true
			for name, fn in pairs(table.Copy(hook.GetTable()[ev] or {})) do
				-- Only hooks named by a string: a hook keyed by an object (an entity) is called with that object as self,
				-- and re-adding a wrapper under such a key broke ACF crew live (every crew Think errored until a map
				-- reload, with DLib's hook library). Object-keyed hooks are left alone and not profiled.
				if isfunction(fn) and isstring(name) and name ~= "PB_LiveTick" then
					local key = ev .. " / " .. tostring(name)
					saved[#saved + 1] = { ev, name, fn }
					hook.Add(ev, name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local t = SysTime()
						local a, b, c, d, e, f = fn(...)
						cost[key], calls[key] = (cost[key] or 0) + (SysTime() - t), (calls[key] or 0) + 1
						return a, b, c, d, e, f
					end)
				end
			end
		end
	end
	local f0 = FrameMs()
	local t0, ticks = SysTime(), 0
	hook.Add("Tick", "PB_LiveProfTicks", function() ticks = ticks + 1 end)
	timer.Simple(seconds, function()
		for _, s in ipairs(saved) do hook.Add(s[1], s[2], s[3]) end
		L.ProfSaved = nil
		hook.Remove("Tick", "PB_LiveProfTicks")
		local wall = SysTime() - t0
		local hooks = {}
		for k, v in pairs(cost) do hooks[#hooks + 1] = { Hook = k, MsPerSec = v * 1000 / seconds, Calls = calls[k] } end
		table.sort(hooks, function(a, b) return a.MsPerSec > b.MsPerSec end)
		local hookSum = 0
		for _, h in ipairs(hooks) do hookSum = hookSum + h.MsPerSec end
		while #hooks > 25 do table.remove(hooks) end
		local classes, awake, awakeBy, total = {}, 0, {}, 0
		for _, e in ipairs(ents.GetAll()) do
			total = total + 1
			local c = e:GetClass()
			classes[c] = (classes[c] or 0) + 1
			local p = e:GetPhysicsObject()
			if IsValid(p) and p:IsMotionEnabled() and not p:IsAsleep() then
				awake = awake + 1
				awakeBy[c] = (awakeBy[c] or 0) + 1
			end
		end
		local function Top(t, n)
			local l2 = {}
			for k, v in pairs(t) do l2[#l2 + 1] = { k, v } end
			table.sort(l2, function(a, b) return a[2] > b[2] end)
			while #l2 > n do table.remove(l2) end
			return l2
		end
		local f1, f1s = FrameMs()
		done({ Seconds = seconds, Hooks = hooks, Entities = total, Classes = Top(classes, 20), Awake = awake, AwakeBy = Top(awakeBy, 15),
			ServerFrameMs = f1, ServerFrameStdMs = f1s, ServerFrameMsBefore = f0, TicksPerSec = ticks / wall, TickRate = 1 / engine.TickInterval(),
			HooksMsPerSec = hookSum,
			NPCs = #ents.FindByClass("npc_*"), Ragdolls = #ents.FindByClass("prop_ragdoll") })
	end)
end

-- Who spawned what (sandbox's own record, independent of prop protection).
hook.Add("PlayerSpawnedVehicle", "PB_LiveSpawner", function(ply, e) e.PB_LiveSpawner = ply end)

-- Probes (pb_live_report <name> [args]): each writes its own data/pb_live/<name>.json or console lines. Read-only unless
-- its note says otherwise.
local Probes = {}
L.Probes = Probes

Probes.prof = function(ply, args)
	MsgN("[PB-live] profiling 5 s ...")
	L.Profile(5, function(r)
		file.CreateDir("pb_live")
		file.Write("pb_live/prof.json", util.TableToJSON(r, true))
		MsgN("[PB-live] profile written: data/pb_live/prof.json")
	end)
end

Probes.pastetest = function(ply, args)
	-- Pastes a crewed library tank as the host player through AdvDupe2 (the path a player's own paste takes) and
	-- measures what the owner sees broken: crew links, gun-ammo links, convex armour, entity data. "bare" switches
	-- PB's global CPPI wrapper off for that paste, so the two runs say whether PB is involved.
	local host = IsValid(ply) and ply or player.GetHumans()[1]
	if not (IsValid(host) and AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Paste) then MsgN("[PB-live] pastetest: no player or AdvDupe2") return end
	local pick
	if args[2] == "file" then -- a player's own dupe file under data/: pastetest file advdupe2/<path>.txt
		local rel = table.concat(args, " ", 3)
		pick = { Name = rel, File = rel, Root = "DATA" }
	end
	for _, e in pairs(PB.Vehicles.Library or {}) do if not pick and e.Name == "T-85M" then pick = e end end
	for _, e in pairs(PB.Vehicles.Library or {}) do if not pick and e.Role == "MBT" then pick = e end end
	local raw = pick and file.Read(pick.File or pick.ID, pick.Root or "DATA")
	local dupe = raw and PB.Codec.Decode(raw)
	if not dupe then MsgN("[PB-live] pastetest: no dupe") return end
	local bare = args[2] == "bare"
	local meta, g = FindMetaTable("Entity"), PB.ACFGuards
	local wrapped = bare and g and g.CPPIOriginal and meta.CPPISetOwner == g.CPPIGuarded
	if wrapped then meta.CPPISetOwner = g.CPPIOriginal end
	local where = host:GetPos() + host:GetForward() * 700 + Vector(0, 0, 80)
	local ok, created = pcall(AdvDupe2.duplicator.Paste, host, dupe.Entities, dupe.Constraints or {}, where, Angle(0, host:EyeAngles().y, 0), nil, true)
	if wrapped then meta.CPPISetOwner = g.CPPIGuarded end
	if not ok then MsgN("[PB-live] pastetest: paste error " .. tostring(created)) return end
	timer.Simple(3, function()
		local r = { Dupe = pick.Name, Bare = bare, Ents = 0, Crews = 0, CrewsUnlinked = 0, Guns = 0, GunsNoAmmo = 0, Convexes = 0,
			DefaultConvexes = 0, NoEntityMods = 0, NotOwned = 0, ArmorMeshMods = 0 }
		for _, e in pairs(created or {}) do
			if IsValid(e) then
				r.Ents = r.Ents + 1
				local c = e:GetClass()
				if c == "acf_crew" then r.Crews = r.Crews + 1 if not next(e.Targets or {}) then r.CrewsUnlinked = r.CrewsUnlinked + 1 end end
				if c == "acf_gun" then r.Guns = r.Guns + 1 if not next(e.Crates or {}) then r.GunsNoAmmo = r.GunsNoAmmo + 1 end end
				local m = e.ACF_Volumetric_Mesh
				for _, cv in ipairs(m and m.Convexes or {}) do
					r.Convexes = r.Convexes + 1
					if cv.Material == nil or cv.Material == "Default" then r.DefaultConvexes = r.DefaultConvexes + 1 end
				end
				if not e.EntityMods or not next(e.EntityMods) then r.NoEntityMods = r.NoEntityMods + 1 end
				if e.EntityMods and e.EntityMods.ACF_ArmorMesh then r.ArmorMeshMods = r.ArmorMeshMods + 1 end
				if e.CPPIGetOwner and e:CPPIGetOwner() ~= host then r.NotOwned = r.NotOwned + 1 end
			end
		end
		file.CreateDir("pb_live")
		file.Write("pb_live/pastetest" .. (bare and "_bare" or "") .. ".json", util.TableToJSON(r, true))
		MsgN("[PB-live] pastetest written")
		-- Dupe entities that did not come out, with the factory's reason (ACF returns nil + why instead of throwing).
		r.Missing = {}
		for idx, v in pairs(dupe.Entities) do
			if not IsValid(created and created[idx]) and #r.Missing < 15 then
				local why = "?"
				local ec = duplicator.FindEntityClass(v.Class)
				if ec and ec.Func then
					local args = {}
					for i, key in ipairs(ec.Args or {}) do
						if key == "Pos" or key == "pos" then args[i] = where elseif key == "Angle" or key == "Ang" or key == "ang" then args[i] = Angle()
						elseif key == "Data" then args[i] = v else args[i] = v[key] end
					end
					local ok3, ent3, why3 = pcall(ec.Func, host, unpack(args, 1, #(ec.Args or {})))
					why = ok3 and (IsValid(ent3) and "spawns fine on its own" or tostring(why3)) or ("error: " .. tostring(ent3))
					if ok3 and IsValid(ent3) then ent3:Remove() end
				else why = "no duplicator class" end
				r.Missing[#r.Missing + 1] = { Index = idx, Class = v.Class, Why = why:sub(1, 200) }
			end
		end
		-- Links the dupe asks for that did not take: ask Link() itself why (engine -> gearboxes, gun -> crates).
		r.LinkRefusals = {}
		for idx, v in pairs(dupe.Entities) do
			local e, u = created and created[idx], v.ACF_UserData
			if IsValid(e) and type(u) == "table" and e.Link and #r.LinkRefusals < 12 then
				for _, field in ipairs({ "Gearboxes", "Crates", "FuelTanks", "Engines" }) do
					for _, tIdx in ipairs(type(u[field]) == "table" and u[field] or {}) do
						local t = created[tIdx]
						if not IsValid(t) then
							r.LinkRefusals[#r.LinkRefusals + 1] = { From = v.Class, Field = field, Target = tIdx, Why = "target was not created" }
						else
							local ok4, res, message = pcall(e.Link, e, t)
							if not (ok4 and res) then
								r.LinkRefusals[#r.LinkRefusals + 1] = { From = v.Class, To = t:GetClass(), Field = field, Why = ok4 and tostring(message) or ("error: " .. tostring(res)) }
							end
						end
					end
				end
			end
		end
		-- ACF's own verdict on the direct paste, to compare with the tool paste (pastes.json)
		for _, e in pairs(created or {}) do
			if IsValid(e) and e:GetClass() == "acf_baseplate" and ACF and ACF.RunAllBaseplateAutotests then
				local ok2, res, faults = pcall(ACF.RunAllBaseplateAutotests, e)
				r.AutotestFaults, r.AutotestFailed = ok2 and faults or -1, {}
				for _, t in ipairs(ok2 and res or {}) do if not t.OK then r.AutotestFailed[t.Test.ID] = istable(t.Results) and #t.Results or 1 end end
			end
		end
		file.Write("pb_live/pastetest" .. (bare and "_bare" or "") .. ".json", util.TableToJSON(r, true))
		timer.Simple(30, function() for _, e in pairs(created or {}) do if IsValid(e) then e:Remove() end end end)
	end)
end

Probes.armor = function(ply, args)
	-- Volumetric armour audit: convexes left on the "Default" material are effectively unarmoured. "Lost" counts
	-- entities whose saved materials (ACF_ArmorMesh) name armour but whose live convexes are all Default: a restore
	-- that failed, as opposed to a dupe that never had armour data.
	local out = {}
	local function Audit(key, e)
		local m = e.ACF_Volumetric_Mesh
		if not m then return end
		local r = out[key] or { Ents = 0, Convexes = 0, Default = 0, NoData = 0, Lost = 0 }
		out[key] = r
		r.Ents = r.Ents + 1
		local def = 0
		for _, c in ipairs(m.Convexes or {}) do
			r.Convexes = r.Convexes + 1
			if c.Material == nil or c.Material == "Default" then r.Default, def = r.Default + 1, def + 1 end
		end
		local saved = e.EntityMods and e.EntityMods.ACF_ArmorMesh
		if not saved and not (e.EntityMods and e.EntityMods.ACF_Armor) then r.NoData = r.NoData + 1 end
		if saved and saved.Materials and def == #(m.Convexes or {}) and def > 0 then
			for _, mat in pairs(saved.Materials) do if mat ~= "Default" then r.Lost = r.Lost + 1 break end end
		end
	end
	for _, e in ipairs(ents.GetAll()) do
		if e.PB_Unit then Audit("pb", e)
		else
			local o = e.CPPIGetOwner and e:CPPIGetOwner()
			if IsValid(o) and o:IsPlayer() then Audit("player " .. o:Nick(), e) end
		end
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/armor.json", util.TableToJSON(out, true))
	MsgN("[PB-live] armour audit written: data/pb_live/armor.json")
end

Probes.alloc = function(ply, args)
	-- Garbage per hook: every per-tick hook of every addon, KB allocated per second (a GC step inside a call can
	-- make one call negative; only growth is summed). Plus the whole heap's growth rate over the window.
	local saved, kb, calls, seen = {}, {}, {}, {}
	local events = { "Think", "Tick", "PlayerTick", "SetupMove", "Move", "FinishMove", "PlayerPostThink", "ShouldCollide",
		"EntityTakeDamage", "OnEntityCreated", "PhysicsCollide", "PlayerThink", "ACF_OnDamageEntity", "EntityRemoved", "ACF_OnTick" }
	for _, ev in ipairs(events) do
		if not seen[ev] then
			seen[ev] = true
			for name, fn in pairs(table.Copy(hook.GetTable()[ev] or {})) do
				if isfunction(fn) and isstring(name) then -- object-keyed hooks are left alone (see the prof probe)
					local key = ev .. " / " .. tostring(name)
					saved[#saved + 1] = { ev, name, fn }
					hook.Add(ev, name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local m = collectgarbage("count")
						local a, b, c, d, e, f = fn(...)
						local g = collectgarbage("count") - m
						if g > 0 then kb[key] = (kb[key] or 0) + g end
						calls[key] = (calls[key] or 0) + 1
						return a, b, c, d, e, f
					end)
				end
			end
		end
	end
	local t0, h0, grown, hLastA = SysTime(), collectgarbage("count"), 0, collectgarbage("count")
	hook.Add("Tick", "PB_LiveAllocHeap", function()
		local h = collectgarbage("count")
		if h > hLastA then grown = grown + (h - hLastA) end
		hLastA = h
	end)
	timer.Simple(10, function()
		for _, s2 in ipairs(saved) do hook.Add(s2[1], s2[2], s2[3]) end
		hook.Remove("Tick", "PB_LiveAllocHeap")
		local wall = SysTime() - t0
		local out = {}
		for k, v in pairs(kb) do out[#out + 1] = { Hook = k, KBps = v / wall, Calls = calls[k] } end
		table.sort(out, function(a, b) return a.KBps > b.KBps end)
		while #out > 30 do table.remove(out) end
		local sum = 0
		for _, o in ipairs(out) do sum = sum + o.KBps end
		file.CreateDir("pb_live")
		file.Write("pb_live/alloc.json", util.TableToJSON({ HeapGrowthKBps = grown / wall, HooksKBps = sum, Top = out }, true))
		MsgN("[PB-live] alloc profile written")
	end)
end

Probes.gc = function(ply, args)
	-- GC probe: do Vector/Angle userdata carry finalizers, what one full collect costs, and a hitch A/B of the
	-- collector's step multiplier (default for W s, then 400 for W s; restored after). -> data/pb_live/gc.json
	local w = tonumber(args[2]) or 90
	local function HasGC(n) local m = FindMetaTable(n) return m and m.__gc ~= nil or false end
	local out = { VectorGC = HasGC("Vector"), AngleGC = HasGC("Angle"), EntityGC = HasGC("Entity"), HeapBeforeMB = math.floor(collectgarbage("count") / 1024) }
	local t0 = SysTime()
	collectgarbage("collect")
	out.FullCollectMs = math.floor((SysTime() - t0) * 1000)
	out.HeapAfterMB = math.floor(collectgarbage("count") / 1024)
	local prev = collectgarbage("setstepmul", 200) collectgarbage("setstepmul", prev)
	out.StepMulDefault = prev
	local phase, last, res = 1, nil, { { Mul = prev, Over = 0, Worst = 0, Ticks = 0 }, { Mul = 400, Over = 0, Worst = 0, Ticks = 0 } }
	hook.Add("Tick", "PB_LiveGC", function()
		local now = SysTime()
		if last then
			local r, d = res[phase], (now - last) * 1000
			r.Ticks = r.Ticks + 1
			if d > 100 then r.Over = r.Over + 1 end
			if d > r.Worst then r.Worst = math.floor(d) end
		end
		last = now
	end)
	MsgN("[PB-live] gc probe: full collect " .. out.FullCollectMs .. " ms; A/B running " .. (w * 2) .. " s")
	timer.Simple(w, function()
		phase = 2
		collectgarbage("setstepmul", 400)
		timer.Simple(w, function()
			hook.Remove("Tick", "PB_LiveGC")
			collectgarbage("setstepmul", prev)
			out.AB = res
			file.CreateDir("pb_live")
			file.Write("pb_live/gc.json", util.TableToJSON(out, true))
			MsgN("[PB-live] gc probe written")
		end)
	end)
end

Probes.gcspy = function(ply, args)
	-- Who calls collectgarbage (anything but "count"/no-op reads), how long it takes, and whether the slow ticks
	-- contained such a call or a heap drop. Wraps the global for W s (default 120). -> data/pb_live/gcspy.json
	local w = tonumber(args[2]) or 120
	if PB.Patches.Installed("live_gcspy") then MsgN("[PB-live] gcspy already running") return end
	local orig = collectgarbage
	local calls, inTick, slow, last, lastHeap = {}, false, {}, nil, orig("count")
	local function Spy(opt, ...)
		if opt == "count" then return orig(opt, ...) end
		local t0 = SysTime()
		local a, b = orig(opt, ...)
		local ms = (SysTime() - t0) * 1000
		local info = debug.getinfo(2, "Sl")
		local k = tostring(opt) .. " @ " .. (info and (info.short_src .. ":" .. (info.currentline or 0)) or "?")
		local c = calls[k] or { N = 0, Ms = 0, Worst = 0 }
		calls[k] = c
		c.N, c.Ms = c.N + 1, c.Ms + ms
		if ms > c.Worst then c.Worst = math.floor(ms) end
		inTick = inTick or ms > 20 and k
		return a, b
	end
	PB.Patches.Register({ Name = "live_gcspy", Get = function() return collectgarbage end,
		Set = function(f) collectgarbage = f end, Make = function() return Spy end })
	PB.Patches.Install("live_gcspy")
	hook.Add("Tick", "PB_LiveGCSpy", function()
		local now, heap = SysTime(), orig("count")
		if last and (now - last) > 0.1 then
			slow[#slow + 1] = { Ms = math.floor((now - last) * 1000), HeapMB = math.floor(heap / 1024), DropMB = math.floor((lastHeap - heap) / 1024), Call = inTick or nil }
		end
		last, lastHeap, inTick = now, heap, false
	end)
	MsgN("[PB-live] gcspy running " .. w .. " s")
	timer.Simple(w, function()
		hook.Remove("Tick", "PB_LiveGCSpy")
		PB.Patches.Restore("live_gcspy")
		local out = {}
		for k, c in pairs(calls) do out[#out + 1] = { Where = k, N = c.N, TotalMs = math.floor(c.Ms), Worst = c.Worst } end
		table.sort(out, function(a, b) return a.TotalMs > b.TotalMs end)
		file.CreateDir("pb_live")
		file.Write("pb_live/gcspy.json", util.TableToJSON({ Calls = out, Slow = slow }, true))
		MsgN("[PB-live] gcspy written")
	end)
end

Probes.baseplates = function(ply, args)
	-- Selection diagnosis (read only): every ACF baseplate with its solidity and the seat pods on it, and what each
	-- human's crosshair hits first and behind that. -> data/pb_live/baseplates.json
	local function Info(e)
		if not IsValid(e) then return nil end
		local owner = e.CPPIGetOwner and e:CPPIGetOwner()
		local phys = e:GetPhysicsObject()
		return { Class = e:GetClass(), Idx = e:EntIndex(), Model = e:GetModel(), PB = e.PB_Unit ~= nil, War = PB.IsWarEntity and PB.IsWarEntity(e),
			Owner = IsValid(owner) and (owner.Nick and owner:Nick() or owner:GetClass()) or tostring(owner), NotSolid = e:IsSolid() == false,
			Solid = e:GetSolid(), SolidFlags = e:GetSolidFlags(), Group = e:GetCollisionGroup(), NoDraw = e:GetNoDraw(),
			Parent = IsValid(e:GetParent()) and e:GetParent():EntIndex() or nil, Frozen = IsValid(phys) and not phys:IsMotionEnabled() or nil,
			InvisTrace = e.ACF_InvisibleToTrace, SolidMod = e.SolidMod }
	end
	local out = { Plates = {}, Humans = {} }
	local pods = ents.FindByClass("prop_vehicle_prisoner_pod")
	for _, bp in ipairs(ents.FindByClass("acf_baseplate")) do
		local p = Info(bp)
		local seat = bp.ACF_GetUserVar and bp:ACF_GetUserVar("Seat")
		p.Seat = IsValid(seat) and seat:EntIndex() or tostring(seat)
		local phys = bp:GetPhysicsObject()
		local c = bp:WorldSpaceCenter()
		p.Size = bp.GetSize and tostring(bp:GetSize()) or nil
		p.OBB = tostring(bp:OBBMins()) .. " .. " .. tostring(bp:OBBMaxs())
		if IsValid(phys) then local a, b = phys:GetAABB() p.PhysAABB = tostring(a) .. " .. " .. tostring(b) p.PhysPos = tostring(phys:GetPos() - bp:GetPos()) end
		p.Custom = bp:GetSolidFlags()
		p.Rays = {}
		for _, dir in ipairs({ Vector(0, 0, 1), Vector(0, 0, -1), Vector(1, 0, 0), Vector(0, 1, 0) }) do
			local t = util.TraceLine({ start = c + dir * 300, endpos = c - dir * 300, filter = function(x) return x == bp end }) -- the plate alone
			p.Rays[#p.Rays + 1] = (t.Entity == bp and "plate") or (IsValid(t.Entity) and t.Entity:GetClass() .. "#" .. t.Entity:EntIndex()) or (t.HitWorld and "world") or "miss"
		end
		p.Pods = {}
		for _, pod in ipairs(pods) do
			if pod:GetParent() == bp or pod:GetPos():DistToSqr(bp:GetPos()) < 4 then p.Pods[#p.Pods + 1] = Info(pod) end
		end
		out.Plates[#out.Plates + 1] = p
	end
	-- Every scalable ACF entity: its size, the box ACF's own mesh for that scale spans, and its real physics box.
	local function Box(meshes)
		local lo, hi = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
		for _, m in ipairs(meshes or {}) do
			for _, v in ipairs(m) do
				local p = isvector(v) and v or v.pos
				if p then lo.x, lo.y, lo.z = math.min(lo.x, p.x), math.min(lo.y, p.y), math.min(lo.z, p.z) hi.x, hi.y, hi.z = math.max(hi.x, p.x), math.max(hi.y, p.y), math.max(hi.z, p.z) end
			end
		end
		return lo.x < math.huge and (tostring(lo) .. " .. " .. tostring(hi)) or nil
	end
	out.Scalables = {}
	for _, e in ipairs(ents.GetAll()) do
		if e.IsScalable and e.ScaleData and #out.Scalables < 40 then
			local d, phys = e.ScaleData, e:GetPhysicsObject()
			local s = { Class = e:GetClass(), Idx = e:EntIndex(), Size = tostring(e:GetSize()), Scale = tostring(e:GetScale()), Path = d.Path, Type = d.Type }
			local ok, mesh = pcall(function() return d:GetMesh(e:GetScale()) end)
			s.Expected = ok and Box(mesh) or ("error " .. tostring(mesh))
			if IsValid(phys) then
				local a, b = phys:GetAABB()
				s.Phys = tostring(a) .. " .. " .. tostring(b)
				local conv = phys.GetMeshConvexes and phys:GetMeshConvexes()
				s.Convexes = conv and #conv
				s.Real = conv and Box(conv)
				if conv and e:GetClass() == "acf_baseplate" then
					s.Each = {}
					for i, c in ipairs(conv) do s.Each[i] = #c .. " verts " .. tostring(Box({ c })) end
					s.Mass = phys:GetMass()
				end
			end
			s.MassCenterOverride = e.ACF_MassCenterOverride and tostring(e.ACF_MassCenterOverride) or nil
			s.Mods = {}
			for k in pairs(e.EntityMods or {}) do s.Mods[#s.Mods + 1] = tostring(k) end
			s.Clips = e.ClipData and #e.ClipData or (e.physclips and #e.physclips) or nil
			s.Created = e:GetCreationTime()
			s.Volumetric = e.ACF_VolumetricMesh ~= nil or (e.ACF and e.ACF.VolumetricMesh ~= nil) or nil
			out.Scalables[#out.Scalables + 1] = s
		end
	end
	for _, ply in ipairs(player.GetHumans()) do
		local tr = ply:GetEyeTrace()
		local h = { Admin = ply:IsAdmin(), First = Info(tr.Entity), HitWorld = tr.HitWorld, Behind = {} }
		local filter = { ply }
		for _ = 1, 4 do
			local t = util.TraceLine({ start = ply:EyePos(), endpos = ply:EyePos() + ply:GetAimVector() * 32768, filter = filter })
			if not IsValid(t.Entity) then break end
			h.Behind[#h.Behind + 1] = Info(t.Entity)
			filter[#filter + 1] = t.Entity
		end
		if IsValid(tr.Entity) then
			h.CanTool = hook.Run("CanTool", ply, tr, "weld")
			h.CanPhysgun = hook.Run("PhysgunPickup", ply, tr.Entity)
		end
		out.Humans[#out.Humans + 1] = h
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/baseplates.json", util.TableToJSON(out, true))
	MsgN("[PB-live] baseplate diagnosis written")
end

Probes.war = function(ply, args)
	-- War placement diagnosis: bases and each human's aim point with their sky trace, contents, outdoors verdict and
	-- nearest nav node / piece; per nav piece: nodes, nodes under real sky, height range. -> data/pb_live/war.json
	local nav = PB.Nav
	local function SkyAt(p)
		local t = util.TraceLine({ start = p + Vector(0, 0, 40), endpos = p + Vector(0, 0, 32768), mask = MASK_SOLID_BRUSHONLY })
		return { Hit = t.Hit, HitSky = t.HitSky, StartSolid = t.StartSolid, HitZ = math.floor(t.HitPos.z), Tex = t.HitTexture,
			Contents = util.PointContents(p + Vector(0, 0, 24)), Outdoors = PB.Nav.Outdoors and PB.Nav.Outdoors(p) or "n/a" }
	end
	local function NavAt(p)
		local n = nav and nav.Ready and nav.Nearest(p)
		if not n then return nil end
		return { Comp = nav.Comp[n], Dry = nav.DryComp and nav.DryComp[n], NodeZ = math.floor(nav.Pos[n].z), Dist = math.floor(nav.Pos[n]:Distance(p)) }
	end
	local function Where(p) return { X = math.floor(p.x), Y = math.floor(p.y), Z = math.floor(p.z), Sky = SkyAt(p), Nav = NavAt(p) } end
	local out = { Map = game.GetMap(), NavSource = nav and nav.Source, NavCount = nav and nav.Count, Bases = {}, Humans = {}, Comps = {} }
	for _, b in ipairs(PB.ActiveBases()) do
		local w = Where(b:GetPos())
		w.Name = b:GetFactionName()
		out.Bases[#out.Bases + 1] = w
	end
	for _, ply in ipairs(player.GetHumans()) do
		local tr = ply:GetEyeTrace()
		out.Humans[#out.Humans + 1] = { Feet = Where(ply:GetPos()), Aim = tr and tr.Hit and Where(tr.HitPos) or nil, AimSky = tr and tr.HitSky }
	end
	if nav and nav.Ready then
		local comps, stride = {}, math.max(1, math.floor(nav.Count / 3000))
		for n = 1, nav.Count, stride do
			local c = nav.Comp[n]
			if c then
				local e = comps[c]
				if not e then e = { Comp = c, N = 0, Sky = 0, MinZ = math.huge, MaxZ = -math.huge } comps[c] = e end
				local p = nav.Pos[n]
				e.N, e.MinZ, e.MaxZ = e.N + 1, math.min(e.MinZ, math.floor(p.z)), math.max(e.MaxZ, math.floor(p.z))
				if PB.Nav.Outdoors and PB.Nav.Outdoors(p) then e.Sky = e.Sky + 1 end
			end
		end
		for _, e in pairs(comps) do out.Comps[#out.Comps + 1] = e end
		table.sort(out.Comps, function(a, b) return a.N > b.N end)
		while #out.Comps > 12 do table.remove(out.Comps) end
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/war.json", util.TableToJSON(out, true))
	MsgN("[PB-live] war diagnosis written")
end

Probes.calib = function(ply, args)
	-- Engine call costs in this game (dev/docs/BENCH.md): microseconds and KB of garbage per call for the calls PB makes,
	-- on a live PB vehicle when there is one (else any prop), plus the repeatable AIO controller calls. The bench
	-- (dev/tools/bench/pb_bench.lua --calib) turns its call counts into milliseconds with these. One burst of ~30-80 ms.
	local n = tonumber(args[2]) or 2000
	local u
	for _, x in ipairs(PB.Units and PB.Units.All() or {}) do if x.Alive and x.Activated and IsValid(x.Baseplate) then u = x break end end
	local e = u and u.Baseplate
	if not IsValid(e) then for _, x in ipairs(ents.FindByClass("prop_physics")) do e = x break end end
	if not IsValid(e) then MsgN("[PB-live] calib: no PB vehicle or prop to measure on") return end
	local phys = e:GetPhysicsObject()
	local p0 = e:GetPos()
	local lTr = { start = p0 + Vector(0, 0, 60), endpos = p0 + Vector(600, 0, 60), mask = MASK_SOLID, output = {} }
	local hTr = { start = p0 + Vector(0, 0, 60), endpos = p0 + Vector(600, 0, 60), mins = Vector(-60, -60, 0), maxs = Vector(60, 60, 60), mask = MASK_SOLID, output = {} }
	local off = Vector(10, 0, 0)
	local cases = {
		{ "GetPos", function() return e:GetPos() end },
		{ "GetVelocity", function() return e:GetVelocity() end },
		{ "GetAngles", function() return e:GetAngles() end },
		{ "GetForward", function() return e:GetForward() end },
		{ "LocalToWorld", function() return e:LocalToWorld(off) end },
		{ "GetClass", function() return e:GetClass() end },
		{ "GetPhysicsObject", function() return e:GetPhysicsObject() end },
		{ "Phys.GetMass", function() return phys:GetMass() end },
		{ "Phys.IsMotionEnabled", function() return phys:IsMotionEnabled() end },
		{ "util.TraceLine", function() return util.TraceLine(lTr) end },
		{ "util.TraceHull", function() return util.TraceHull(hTr) end },
		{ "util.PointContents", function() return util.PointContents(p0) end },
		{ "Vector", function() return Vector(1, 2, 3) end },
		{ "Angle", function() return Angle(1, 2, 3) end },
		{ "player.GetAll", function() return player.GetAll() end },
	}
	if u and IsValid(u.Ctrl) and u.T then
		local c, t = u.Ctrl, u.T
		cases[#cases + 1] = { "ProcessTurrets", function() return c:ProcessTurrets(t, t.HitPos or p0) end, 40 }
		cases[#cases + 1] = { "ProcessDrivetrain", function() return c:ProcessDrivetrain(t) end, 40 }
	end
	local out = { On = u and "PB vehicle" or "prop", N = n, Costs = {} }
	local empty = function() end
	local t0 = SysTime()
	for _ = 1, n do empty() end
	local base = (SysTime() - t0) / n
	for _, cs in ipairs(cases) do
		local name, fn, reps = cs[1], cs[2], cs[3] or n
		collectgarbage("stop") -- restarted on every path: a throwing case must not leave the server's GC off
		local k0, s0 = collectgarbage("count"), SysTime()
		local ok, err = pcall(function() for _ = 1, reps do fn() end end)
		local dt, dk = SysTime() - s0, collectgarbage("count") - k0
		collectgarbage("restart")
		out.Costs[name] = ok and { Us = math.max(dt / reps - base, 0) * 1e6, KB = dk / reps } or { Error = tostring(err):sub(1, 200) }
	end
	-- The bench reads this as a Lua table (no JSON parser there).
	local lines = { "return {" }
	for name, c in pairs(out.Costs) do lines[#lines + 1] = string.format("[%q] = { Us = %.4f, KB = %.5f },", name, c.Us, c.KB) end
	lines[#lines + 1] = "}"
	file.CreateDir("pb_live")
	file.Write("pb_live/calib.txt", table.concat(lines, "\n"))
	file.Write("pb_live/calib.json", util.TableToJSON(out, true))
	MsgN("[PB-live] calib written (" .. out.On .. ")")
end

-- soldierdmg: on the soldier nearest a human, which EntityTakeDamage hooks block 1 point of world damage (asked by
-- name), whether a real 1-point hit lowers its health, and what a shot from the human's eyes at its chest hits.
Probes.soldierdmg = function(ply, args)
	local ply = player.GetHumans()[1]
	local best, bestD
	for _, e in ipairs(ents.FindByClass("pb_soldier")) do
		local d = IsValid(ply) and e:GetPos():DistToSqr(ply:GetPos()) or 0
		if not bestD or d < bestD then best, bestD = e, d end
	end
	local out = { Soldier = IsValid(best) and tostring(best) or nil, Dist = bestD and math.floor(math.sqrt(bestD)) or nil, Blocks = {} }
	if IsValid(best) then
		local function Dmg()
			local d = DamageInfo()
			d:SetDamage(1) d:SetDamageType(DMG_BULLET) d:SetAttacker(game.GetWorld()) d:SetInflictor(game.GetWorld())
			d:SetDamagePosition(best:WorldSpaceCenter())
			return d
		end
		for name, fn in pairs(hook.GetTable().EntityTakeDamage or {}) do
			local ok, r = pcall(fn, best, Dmg())
			if not ok or r ~= nil then out.Blocks[#out.Blocks + 1] = tostring(name) .. " -> " .. tostring(ok and r or "error") end
		end
		out.HealthBefore = best:Health()
		best:TakeDamageInfo(Dmg())
		out.HealthAfter = IsValid(best) and best:Health() or "removed"
		out.Squad = best.PB_Squad ~= nil
		out.InOwnSafe = best.PB_Squad and PB.InSafeZone(best.PB_Squad.Base, best:GetPos()) or false
		out.Solid, out.Group, out.Far = best:GetSolid(), best:GetCollisionGroup(), best.PB_Far
		if IsValid(ply) then
			local tr = util.TraceLine({ start = ply:EyePos(), endpos = best:WorldSpaceCenter(), filter = ply, mask = MASK_SHOT })
			out.Shot = { Hit = tostring(tr.Entity), HitGroup = tr.HitGroup, Fraction = tr.Fraction }
			local trh = util.TraceHull({ start = ply:EyePos(), endpos = best:WorldSpaceCenter(), filter = ply, mask = MASK_SHOT_HULL,
				mins = Vector(-2, -2, -2), maxs = Vector(2, 2, 2) })
			out.HullShot = tostring(trh.Entity)
		end
		-- A shot from 150 u beside it at chest height: what a trace hits, and whether a real engine bullet lowers health.
		local chest = best:GetPos() + Vector(0, 0, 45)
		local from = chest + best:GetRight() * 150
		local tr2 = util.TraceLine({ start = from, endpos = chest, mask = MASK_SHOT })
		out.NearShot = { Hit = tostring(tr2.Entity), HitGroup = tr2.HitGroup, Fraction = tr2.Fraction }
		local gun = ents.Create("prop_physics")
		gun:SetModel("models/hunter/blocks/cube025x025x025.mdl")
		gun:SetPos(from) gun:Spawn() gun:SetNoDraw(true) gun:SetNotSolid(true)
		local h0 = best:Health()
		gun:FireBullets({ Src = from, Dir = (chest - from):GetNormalized(), Num = 1, Damage = 5, Spread = Vector(0, 0, 0),
			Attacker = game.GetWorld(), IgnoreEntity = gun, Tracer = 0 })
		gun:Remove()
		out.BulletHealth = { Before = h0, After = IsValid(best) and best:Health() or "removed" }
		-- ACF damages only entities with a physics object (ACF.Check): report it, and ACF's own answer.
		out.Phys = IsValid(best:GetPhysicsObject())
		out.ACFCheck = ACF and ACF.Check and tostring(ACF.Check(best)) or "no ACF"
		if args[2] == "shadow" and not out.Phys then
			best:PhysicsInitShadow(false, false)
			out.ShadowPhys = IsValid(best:GetPhysicsObject())
			out.ShadowACFCheck = ACF and ACF.Check and tostring(ACF.Check(best, true)) or "no ACF"
			out.ShadowSoldier = tostring(best)
		end
		if args[2] == "shadow" then -- soldiers spawned before pb_soldier gave itself a shadow
			out.Shadowed = 0
			for _, e in ipairs(ents.FindByClass("pb_soldier")) do
				if not IsValid(e:GetPhysicsObject()) then e:PhysicsInitShadow(false, false) out.Shadowed = out.Shadowed + 1 end
			end
		end
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/soldierdmg.json", util.TableToJSON(out, true))
	MsgN("[PB-live] soldierdmg written")
end

-- entthink: what scripted entities cost per game second in their own per-tick methods (entity Think, NextBot
-- behaviour and body update), which hook profiles cannot see. Each live entity's methods are wrapped with a timer for
-- 5 s and then restored to exactly what its table held (nil where the method was inherited).
Probes.entthink = function(ply, args)
	-- GMod copies a class's methods into each entity's own table at spawn, so each live entity is wrapped.
	local methods = { "Think", "BehaveUpdate", "BodyUpdate", "PhysicsSimulate", "PhysicsUpdate" }
	local stats, saved = {}, {}
	local wall0, tick0 = SysTime(), engine.TickCount()
	for _, e in ipairs(ents.GetAll()) do
		local et = e:GetTable()
		if et then
			local class = e:GetClass()
			for _, m in ipairs(methods) do
				local fn = et[m]
				if isfunction(fn) then
					local key = class .. ":" .. m
					local st = stats[key]
					if not st then st = { Class = class, Method = m, N = 0, Calls = 0, Sec = 0 } stats[key] = st end
					st.N = st.N + 1
					saved[#saved + 1] = { et, m, rawget(et, m) }
					et[m] = function(...)
						local s0 = SysTime()
						local a, b, c = fn(...)
						st.Sec, st.Calls = st.Sec + SysTime() - s0, st.Calls + 1
						return a, b, c
					end
				end
			end
		end
	end
	timer.Simple(5, function()
		for _, sv in ipairs(saved) do sv[1][sv[2]] = sv[3] end
		local wall, rows, total = SysTime() - wall0, {}, 0
		local ticks = engine.TickCount() - tick0
		local simSec = ticks * engine.TickInterval() -- game seconds: a paused game runs no ticks
		for _, st in pairs(stats) do
			if st.Calls > 0 then
				local ms = st.Sec / simSec * 1000
				total = total + ms
				rows[#rows + 1] = { Class = st.Class, Method = st.Method, Ents = st.N, MsPerSimSec = ms, CallsPerSimSec = st.Calls / simSec }
			end
		end
		table.sort(rows, function(a, b) return a.MsPerSimSec > b.MsPerSimSec end)
		file.CreateDir("pb_live")
		file.Write("pb_live/entthink.json", util.TableToJSON({ WallSeconds = wall, Ticks = ticks, TotalMsPerSimSec = total, Rows = rows }, true))
		MsgN("[PB-live] entthink written")
	end)
end

-- botcost: microseconds per call of each step of a soldier's movement tick, on one live soldier with a goal
-- (200 calls each, in one tick; its goal and speed are left as they were).
Probes.botcost = function(ply, args)
	local bot
	for _, e in ipairs(ents.FindByClass("pb_soldier")) do if e.Goal then bot = e break end end
	bot = bot or ents.FindByClass("pb_soldier")[1]
	local out = {}
	if IsValid(bot) then
		local goal, loco, nValue = bot.Goal or bot:GetPos() + bot:GetForward() * 500, bot.loco, 200
		local function T(name, fn)
			local s0 = SysTime()
			for _ = 1, nValue do fn() end
			out[name] = (SysTime() - s0) / nValue * 1e6
		end
		T("GetPos+DistToSqr", function() return bot:GetPos():DistToSqr(goal) end)
		T("CurTime", function() return CurTime() end)
		T("loco:Approach", function() loco:Approach(goal, 1) end)
		T("loco:FaceTowards", function() loco:FaceTowards(goal) end)
		T("loco:IsStuck", function() return loco:IsStuck() end)
		local path = bot.PBPath
		if path and path:IsValid() then
			T("path:Update", function() path:Update(bot) end)
			T("path:GetCurrentGoal", function() return path:GetCurrentGoal() end)
			T("path:GetCursorPosition", function() return path:GetCursorPosition() end)
		end
		T("coroutine.resume(empty)", function() local co = coroutine.create(function() coroutine.yield() end) coroutine.resume(co) end)
		nValue = 50
		T("BehaveUpdate (one resume)", function() bot:BehaveUpdate(engine.TickInterval()) end)
		local hs = bot.HandleStuck
		local stuckCalls = 0
		bot.HandleStuck = function(me) stuckCalls = stuckCalls + 1 return hs(me) end
		T("BehaveUpdate, stuck counted", function() bot:BehaveUpdate(engine.TickInterval()) end)
		bot.HandleStuck = hs
		out.HandleStuckPer50 = stuckCalls
		local stuck, moving, speedSum, speedMin = 0, 0, 0, math.huge
		for _, e in ipairs(ents.FindByClass("pb_soldier")) do
			if e.loco:IsStuck() then stuck = stuck + 1 end
			if e.Goal then
				moving = moving + 1
				local v = e.loco:GetVelocity():Length2D()
				speedSum, speedMin = speedSum + v, math.min(speedMin, v)
			end
		end
		out.StuckNow, out.WithGoal = stuck, moving
		if moving > 0 then out.GoalSpeedAvg, out.GoalSpeedMin = speedSum / moving, speedMin end
		out.HasGoal, out.Bots = bot.Goal ~= nil, #ents.FindByClass("pb_soldier")
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/botcost.json", util.TableToJSON(out, true))
	MsgN("[PB-live] botcost written")
end

-- acfdmg: one ACF hit (ACF.Damage.dealDamage, a 20 mm-ish round at the chest) on a soldier outside its own safe
-- zone, twice: as PB infantry (scaled by pb_soldier_acf_damage) and with its squad hidden (ACF's own damage). Its
-- health is raised for the test and restored.
Probes.acfdmg = function(ply, args)
	local out = { Mult = PB.CV.SoldierACFDamage:GetFloat(), ATRange = PB.CV.ATRange:GetFloat(), ArmedHostile = PB.CV.ArmedHostile:GetInt() }
	local dValue = ACF and ACF.Damage
	local best
	for _, e in ipairs(ents.FindByClass("pb_soldier")) do
		local sq = e.PB_Squad
		if sq and not PB.InSafeZone(sq.Base, e:GetPos()) then best = e break end
	end
	if not (dValue and dValue.dealDamage and dValue.Objects) then out.Error = "no ACF damage API"
	elseif not IsValid(best) then out.Error = "no soldier outside its safe zone"
	else
		local h0, sq = best:Health(), best.PB_Squad
		local function Hit()
			best:SetHealth(10000)
			local hit = best:WorldSpaceCenter()
			local info = dValue.Objects.DamageInfo(game.GetWorld(), game.GetWorld(), DMG_BULLET, hit + best:GetRight() * 200, hit, 0)
			local res = dValue.Objects.DamageResult(math.pi, 40, 1, 0, 1, 1)
			local ok, err = pcall(dValue.dealDamage, best, res, info)
			return ok and 10000 - best:Health() or tostring(err)
		end
		out.Scaled = Hit()
		best.PB_Squad = nil
		out.Unscaled = Hit()
		best.PB_Squad = sq
		if isnumber(out.Scaled) and isnumber(out.Unscaled) and out.Unscaled > 0 then out.Ratio = out.Scaled / out.Unscaled end
		-- The infantry missile warheads (sv_infantry_missile.lua) as ACF built them.
		out.Warheads = {}
		for name, k in pairs(PB.Infantry.ATKinds or {}) do
			if k.Tried then out.Tried = k.Tried end
			local w = PB.Infantry.ATWarheadOf(k)
			out.Warheads[name] = w and string.format("%s %.0f mm from %s%s", tostring(w.Type or w.AmmoType), w.Caliber * 10, tostring(k.From),
				k.Pen and string.format(", pen %.0f mm", k.Pen) or "") or "plain blast"
		end
		-- A non-lethal blast with a huge push: the soldier's speed 0.3 s later (was launched before).
		best:SetHealth(10000)
		local d = DamageInfo()
		d:SetDamage(10) d:SetDamageType(DMG_BLAST) d:SetAttacker(game.GetWorld()) d:SetInflictor(game.GetWorld())
		d:SetDamageForce(Vector(0, 0, 1e6)) d:SetDamagePosition(best:GetPos())
		best:TakeDamageInfo(d)
		local who = best
		timer.Simple(0.3, function()
			out.SpeedAfterBlast = IsValid(who) and math.floor(who:GetVelocity():Length()) or "removed"
			if IsValid(who) then who:SetHealth(h0) end
			file.Write("pb_live/acfdmg.json", util.TableToJSON(out, true))
		end)
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/acfdmg.json", util.TableToJSON(out, true))
	MsgN("[PB-live] acfdmg written")
end

-- banter: whether the general banter is loaded, lines said, and per base its general's decision counts and whether
-- its intent callback is hooked up (sv_banter.lua).
Probes.banter = function(ply, args)
	local out = { Loaded = PB.Banter ~= nil, Said = PB.Banter and PB.Banter.Said or 0, Generals = {} }
	for _, b in ipairs(PB.ActiveBases()) do
		local g = b.PBState and b.PBState.General
		local st = g and g.Stats or {}
		out.Generals[#out.Generals + 1] = { Base = b:GetFactionName(), General = g ~= nil, Hooked = g ~= nil and rawget(g, "Intent") ~= nil and g.IntentBase == b,
			Assaults = st.Assaults, Switches = st.Switches, Abandons = st.Abandons, Fallbacks = st.Fallbacks, Thinks = st.Thinks,
			Target = g and g.Main and g.Main.Target and tostring(g.Main.Target) or nil, State = g and g.Main and g.Main.State or nil }
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/banter.json", util.TableToJSON(out, true))
	MsgN("[PB-live] banter written")
end

-- dmgcheck: why a player cannot hurt PB vehicles. Per unit: safe-zone state and distance; for one ACF part each,
-- every ACF_PreDamageEntity hook is called with a stand-in damage info whose attacker is the host (read-only; ACF's
-- permission hook only reads), and the ones that refuse are listed with their source.
Probes.dmgcheck = function(ply, args)
	local host = player.GetHumans()[1]
	local fake = { GetAttacker = function() return host end, GetInflictor = function() return host end, GetType = function() return 0 end }
	local out = { Host = IsValid(host) and host:Nick() or "none", SafeZoneOn = PB.CV.SafeZone:GetBool(), ACFCheck = ACF and ACF.Check ~= nil, Units = {} }
	local hooks = hook.GetTable().ACF_PreDamageEntity or {}
	for id, u in ipairs(PB.Units.List or {}) do
		if #out.Units >= 12 then break end
		local r = { Id = id, InSafe = u.InSafe, Base = IsValid(u.Base) and u.Base:GetFactionName() or "?", Refused = {} }
		if IsValid(u.Base) and u.Pos then r.DistToBase, r.Exclusion = math.floor(u.Base:GetPos():Distance(u.Pos)), u.Base:GetExclusion() end
		local part
		for _, e in ipairs(u.Ents or {}) do if IsValid(e) and e.ACF then part = e break end end
		part = part or (IsValid(u.Baseplate) and u.Baseplate) or nil
		if IsValid(part) then
			r.Part = part:GetClass()
			r.Owner = tostring(part.CPPIGetOwner and part:CPPIGetOwner() or "?")
			r.HasACF = part.ACF ~= nil
			if ACF and ACF.Check then r.ACFCheck = tostring(ACF.Check(part)) end
			for name, fn in pairs(hooks) do
				local ok, res = pcall(fn, part, nil, fake)
				if not ok or res == false then
					local info = debug.getinfo(fn, "S")
					r.Refused[#r.Refused + 1] = tostring(name) .. " -> " .. (ok and "false" or ("error: " .. tostring(res):sub(1, 80))) .. " (" .. info.short_src .. ":" .. info.linedefined .. ")"
				end
			end
		end
		out.Units[#out.Units + 1] = r
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/dmgcheck.json", util.TableToJSON(out, true))
end

-- bases: each base entity's faction, collision group and solid type (bases collide with nothing: pb_base/init.lua).
Probes.bases = function(ply, args)
	local out = {}
	for _, b in ipairs(ents.FindByClass("pb_base")) do
		out[#out + 1] = { Faction = b:GetFactionName(), CollisionGroup = b:GetCollisionGroup(), Solid = b:GetSolid(), WorldGroup = COLLISION_GROUP_WORLD }
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/bases.json", util.TableToJSON(out, true))
end

-- squads: each squad's order and escort, and per soldier where it is, how far its goal and leg are and its speed.
Probes.squads = function(ply, args)
	local out = {}
	for _, s in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do
		local q = { Role = s.Role, Kind = tostring(s.Kind), Base = IsValid(s.Base) and s.Base:GetFactionName() or "?", Escort = s.Escort and s.Escort.Id or nil,
			OrderDist = s.Order and s.Pos and math.floor(s.Pos:Distance(s.Order.Pos)) or nil, Reach = s.Reach and s.Reach.Key or nil,
			Path = s.Path and #s.Path or nil, Members = {} }
		for _, n in ipairs(s.Members or {}) do
			if IsValid(n) then
				local p = n:GetPos()
				q.Members[#q.Members + 1] = { Id = n:EntIndex(), Phys = IsValid(n:GetPhysicsObject()), X = math.floor(p.x), Y = math.floor(p.y), Speed = math.floor(n:GetVelocity():Length2D()),
					Goal = n.Goal and math.floor(p:Distance(n.Goal)) or nil, Leg = n.PB_Leg and math.floor(p:Distance(n.PB_Leg)) or nil,
					Enemy = IsValid(n.Enemy) and n.Enemy:GetClass() or nil, AT = n.PB_AT or nil, ATAmmo = n.PB_ATAmmo,
					Fake = n.WalkD ~= nil, Unseen = n.PB_Far or false }
			end
		end
		out[#out + 1] = q
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/squads.json", util.TableToJSON({ Legged = PB.Infantry and PB.Infantry.Legged and PB.Infantry.Legged() or false,
		NavmeshLoaded = navmesh.IsLoaded(), NavAreas = navmesh.GetNavAreaCount(), Squads = out }, true))
	MsgN("[PB-live] squads written")
end

Probes.anims = function(ply, args)
	-- Soldier weapon holding: per soldier the model, weapon, chosen activities and the sequences they map to, and the
	-- visual weapon's attachment; per model which weapon activities it has at all. -> data/pb_live/anims.json
	local acts = { "ACT_IDLE", "ACT_RUN", "ACT_WALK", "ACT_IDLE_SMG1", "ACT_IDLE_RIFLE", "ACT_IDLE_AR2", "ACT_IDLE_PISTOL", "ACT_IDLE_RPG",
		"ACT_IDLE_SHOTGUN_RELAXED", "ACT_IDLE_SHOTGUN_AGITATED", "ACT_IDLE_SMG1_RELAXED", "ACT_IDLE_ANGRY", "ACT_IDLE_ANGRY_SMG1",
		"ACT_IDLE_ANGRY_AR2", "ACT_IDLE_ANGRY_PISTOL", "ACT_IDLE_ANGRY_RPG", "ACT_IDLE_ANGRY_SHOTGUN", "ACT_RUN_RIFLE", "ACT_RUN_AIM_RIFLE",
		"ACT_RUN_AR2", "ACT_RUN_AIM_AR2", "ACT_RUN_PISTOL", "ACT_RUN_AIM_PISTOL", "ACT_RUN_RPG", "ACT_RUN_AIM_SHOTGUN", "ACT_RUN_RIFLE_RELAXED",
		"ACT_WALK_RIFLE", "ACT_WALK_AIM_RIFLE", "ACT_WALK_AR2", "ACT_WALK_AIM_AR2", "ACT_WALK_PISTOL", "ACT_WALK_AIM_PISTOL", "ACT_WALK_RPG",
		"ACT_WALK_AIM_SHOTGUN", "ACT_WALK_RIFLE_RELAXED", "ACT_GESTURE_RANGE_ATTACK_SMG1", "ACT_GESTURE_RANGE_ATTACK_AR2",
		"ACT_GESTURE_RANGE_ATTACK_PISTOL", "ACT_GESTURE_RANGE_ATTACK_SHOTGUN", "ACT_RANGE_ATTACK_SMG1", "ACT_RANGE_ATTACK_AR2" }
	local models, soldiers = {}, {}
	local function SeqOf(n, act) local q = act and n:SelectWeightedSequence(act) or -1 return q >= 0 and n:GetSequenceName(q) or false end
	PB.Infantry.EachMember(function(n)
		local m = n:GetModel()
		if not models[m] then
			local has = {}
			for _, a in ipairs(acts) do has[a] = SeqOf(n, _G[a]) end
			models[m] = has
		end
		local set = n.AnimSet or {}
		local chosen = {}
		for role, act in pairs(set) do chosen[role] = { Act = util.GetActivityNameByID and util.GetActivityNameByID(act) or act, Seq = SeqOf(n, act) } end
		soldiers[#soldiers + 1] = { Id = n:EntIndex(), Model = m, Weapon = n.WeaponClass, Seq = n:GetSequenceName(n:GetSequence()), Chosen = chosen,
			WepModel = n:GetNW2String("PBWep", ""), OldProp = IsValid(n.WeaponEnt) } -- the weapon is drawn client-side
	end)
	file.CreateDir("pb_live")
	file.Write("pb_live/anims.json", util.TableToJSON({ Models = models, Soldiers = soldiers }, true))
	MsgN("[PB-live] anims written")
end

Probes.animhealth = function(ply, args) -- every infantry member judged, seen or not -> data/pb_live/animhealth.json
	file.CreateDir("pb_live")
	file.Write("pb_live/animhealth.json", util.TableToJSON(PB.LiveAnim.Census(true), true))
	MsgN("[PB-live] animhealth written")
end

Probes.hitches = function(ply, args)
	file.CreateDir("pb_live")
	file.Write("pb_live/hitches.json", util.TableToJSON(L.Hitches, true))
	MsgN("[PB-live] hitches written")
end

Probes.trim = function(ply, args) -- render trim for every live PB vehicle now (new ones get it when ready)
	local n = 0
	for _, u in ipairs(PB.Units and PB.Units.All() or {}) do n = n + (PB.Units.Trim and PB.Units.Trim(u) or 0) end
	MsgN("[PB-live] trimmed " .. n .. " hidden parts")
end

Probes.renderab = function(ply, args)
	-- Render A/B: 5 s windows of client frame times and server ticks with everything drawn, with PB vehicles hidden,
	-- and with PB vehicles and soldiers hidden; then everything is drawn again. -> data/pb_live/renderab.json
	local humans = player.GetHumans()
	local function Hide(kind, on)
		for _, e in ipairs(ents.GetAll()) do
			if (kind == "veh" and e.PB_Unit) or (kind == "inf" and (e.PB_Squad or (IsValid(e:GetParent()) and e:GetParent().PB_Squad))) then
				if on then if not e:GetNoDraw() then e.PB_LiveHidden = true e:SetNoDraw(true) end
				elseif e.PB_LiveHidden then e.PB_LiveHidden = nil e:SetNoDraw(false) end
			end
		end
	end
	local ticks, last, win = {}, SysTime(), nil
	hook.Add("Tick", "PB_LiveRenderAB", function()
		local now = SysTime()
		if win then local w = ticks[win] or {} ticks[win] = w w[#w + 1] = now - last end
		last = now
	end)
	local function Window(tag, after)
		win = tag
		for _, p in ipairs(humans) do p:ConCommand("pb_live_cl_fps " .. tag) end
		timer.Simple(5.5, after)
	end
	local function TickStats(tag)
		local w, sum, maximum = ticks[tag] or {}, 0, 0
		for _, d in ipairs(w) do sum, maximum = sum + d, math.max(maximum, d) end
		return { Ticks = #w, PerSec = sum > 0 and #w / sum or 0, WorstMs = maximum * 1000 }
	end
	Window("all", function()
		Hide("veh", true)
		Window("noveh", function()
			Hide("inf", true)
			Window("nopb", function()
				win = nil
				hook.Remove("Tick", "PB_LiveRenderAB")
				Hide("veh", false) Hide("inf", false)
				timer.Simple(1, function()
					local out = { Server = { all = TickStats("all"), noveh = TickStats("noveh"), nopb = TickStats("nopb") }, Client = {} }
					for _, t in ipairs({ "all", "noveh", "nopb" }) do
						out.Client[t] = util.JSONToTable(file.Read("pb_live/fps_" .. t .. ".json", "DATA") or "") or {}
					end
					file.Write("pb_live/renderab.json", util.TableToJSON(out, true))
					MsgN("[PB-live] render A/B written")
				end)
			end)
		end)
	end)
end

Probes.infab = function(ply, args)
	-- A/B of PB soldiers' whole cost (their Lua and the engine's NextBot work, which only runs from their think): 5 s of
	-- client frames as they are, 5 s with every soldier's Think and BehaveUpdate skipped, then restored.
	-- -> data/pb_live/infab.json
	local cls = scripted_ents.GetStored("pb_soldier")
	local t = cls and cls.t
	if not t then MsgN("[PB-live] infab: no pb_soldier class") return end
	local think, behave = t.Think, t.BehaveUpdate
	local function Fps(tag) for _, ply in ipairs(player.GetHumans()) do ply:ConCommand("pb_live_cl_fps " .. tag) end end
	Fps("inf_live")
	timer.Simple(5.5, function()
		t.Think = function(me) me:NextThink(CurTime() + 0.5) return true end
		t.BehaveUpdate = function() end
		Fps("inf_paused")
		timer.Simple(5.5, function()
			if t.Think ~= think then t.Think = think end
			if t.BehaveUpdate ~= behave then t.BehaveUpdate = behave end
			for _, e in ipairs(ents.FindByClass("pb_soldier")) do e:NextThink(CurTime()) end
			timer.Simple(1, function()
				local function Cl(tag) return util.JSONToTable(file.Read("pb_live/fps_" .. tag .. ".json", "DATA") or "") or {} end
				file.Write("pb_live/infab.json", util.TableToJSON({ Soldiers = #ents.FindByClass("pb_soldier"),
					ClientLive = Cl("inf_live"), ClientPaused = Cl("inf_paused") }, true))
				MsgN("[PB-live] soldier A/B written")
			end)
		end)
	end)
end

Probes.physab = function(ply, args)
	-- A/B of PB vehicles' physics cost: 5 s of client frames and server ticks as they are, 5 s with every PB part
	-- frozen, then restored. The client windows matter on a listen server, where ticks keep up and frames pay.
	-- -> data/pb_live/physab.json
	local parts = {}
	for _, u in ipairs(PB.Units and PB.Units.All() or {}) do
		for _, e in ipairs(u.Ents or {}) do
			local p = IsValid(e) and e:GetPhysicsObject()
			if IsValid(p) and p:IsMotionEnabled() then parts[#parts + 1] = p end
		end
	end
	local win = { {}, {} }
	local phase, last = 1, SysTime()
	hook.Add("Tick", "PB_LivePhysAB", function()
		local now = SysTime()
		local w = win[phase]
		if w then w[#w + 1] = (now - last) * 1000 end
		last = now
	end)
	local function Stats(w)
		local sum, maximum, over = 0, 0, 0
		for _, ms in ipairs(w) do sum, maximum = sum + ms, math.max(maximum, ms) if ms > 50 then over = over + 1 end end
		return { Ticks = #w, AvgMs = #w > 0 and sum / #w or 0, MaxMs = maximum, Over50 = over }
	end
	local function Fps(tag) for _, ply in ipairs(player.GetHumans()) do ply:ConCommand("pb_live_cl_fps " .. tag) end end
	Fps("phys_live")
	timer.Simple(5.5, function()
		phase = 2
		for _, p in ipairs(parts) do if IsValid(p) then p:EnableMotion(false) end end
		Fps("phys_frozen")
		timer.Simple(5.5, function()
			phase = 3
			hook.Remove("Tick", "PB_LivePhysAB")
			for _, p in ipairs(parts) do if IsValid(p) then p:EnableMotion(true) p:Wake() end end
			timer.Simple(1, function()
				local function Cl(t) return util.JSONToTable(file.Read("pb_live/fps_" .. t .. ".json", "DATA") or "") or {} end
				file.CreateDir("pb_live")
				file.Write("pb_live/physab.json", util.TableToJSON({ Parts = #parts, Live = Stats(win[1]), Frozen = Stats(win[2]),
					ClientLive = Cl("phys_live"), ClientFrozen = Cl("phys_frozen") }, true))
				MsgN("[PB-live] physics A/B written")
			end)
		end)
	end)
end

Probes.physunit = function(ply, args)
	-- Which PB vehicle's physics costs the frames: a 4 s baseline, then each unit (up to 6) frozen alone for 4 s, then
	-- restored; client FPS (pb_live_cl_fps) and server tick cost per window, with the unit's state.
	-- -> data/pb_live/physunit.json
	local units = {}
	for _, u in ipairs(PB.Units and PB.Units.All() or {}) do
		local parts, classes = {}, {}
		for _, e in ipairs(u.Ents or {}) do
			local p = IsValid(e) and e:GetPhysicsObject()
			if IsValid(p) and p:IsMotionEnabled() then parts[#parts + 1] = p classes[e:GetClass()] = (classes[e:GetClass()] or 0) + 1 end
		end
		if #parts > 0 and #units < 6 then
			units[#units + 1] = { U = u, Parts = parts, Info = { Id = u.Id, Name = u.Entry and u.Entry.Name, Why = tostring(u.Why),
				Kmh = u.Vel and math.floor(u.Vel:Length() * 0.09144) or -1, Stuck = u.StuckTotal, Moving = parts and #parts, Classes = classes,
				Wheeled = u.Wheeled, NoReverse = u.NoReverse, Ghost = u.Ghost, Dormant = u.Dormant } }
		end
	end
	local rows, cur, last = {}, nil, SysTime()
	hook.Add("Tick", "PB_LivePhysUnit", function()
		local now = SysTime()
		if cur then cur.Ticks, cur.Sum = cur.Ticks + 1, cur.Sum + (now - last) * 1000 end
		last = now
	end)
	local function Window(i, tag, done)
		cur = { Tag = tag, Ticks = 0, Sum = 0 }
		rows[i] = cur
		for _, p in ipairs(player.GetHumans()) do p:ConCommand("pb_live_cl_fps " .. tag) end
		timer.Simple(4.5, done)
	end
	local function Step(k)
		if k > #units then
			hook.Remove("Tick", "PB_LivePhysUnit")
			timer.Simple(1, function()
				local out = {}
				for i, r in ipairs(rows) do
					local c = util.JSONToTable(file.Read("pb_live/fps_" .. r.Tag .. ".json", "DATA") or "") or {}
					out[i] = { Tag = r.Tag, TickMs = r.Ticks > 0 and r.Sum / r.Ticks or 0, FPS = c.FPS, FrameMs = c.AvgMs, Focused = c.Focused,
						Unit = i > 1 and units[i - 1].Info or nil }
				end
				file.CreateDir("pb_live")
				file.Write("pb_live/physunit.json", util.TableToJSON(out, true))
				MsgN("[PB-live] per-unit physics A/B written")
			end)
			return
		end
		local u = units[k]
		for _, p in ipairs(u.Parts) do if IsValid(p) then p:EnableMotion(false) end end
		Window(k + 1, "pu" .. k, function()
			for _, p in ipairs(u.Parts) do if IsValid(p) then p:EnableMotion(true) p:Wake() end end
			Step(k + 1)
		end)
	end
	Window(1, "pu0", function() Step(1) end)
end

Probes.addons = function(ply, args)
	-- Every Workshop addon the game knows (title, id, mounted, tags, models, size): read only -> data/pb_live/addons.json
	local out = {}
	for _, a in ipairs(engine.GetAddons and engine.GetAddons() or {}) do
		out[#out + 1] = { Title = a.title, Wsid = tostring(a.wsid), Mounted = a.mounted, Downloaded = a.downloaded, Tags = a.tags,
			Models = a.models, Size = a.size, File = a.file }
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/addons.json", util.TableToJSON(out, true))
	MsgN("[PB-live] addons written: " .. #out)
end

Probes.autotest = function(ply, args)
	-- ACF's own autotester on every baseplate: which tests fail, with their first messages.
	local out = {}
	for _, bp in ipairs(ents.FindByClass("acf_baseplate")) do
		if ACF and ACF.RunAllBaseplateAutotests then
			local ok, results, faults = pcall(ACF.RunAllBaseplateAutotests, bp)
			local o = bp.CPPIGetOwner and bp:CPPIGetOwner()
			local r = { Index = bp:EntIndex(), Owner = IsValid(o) and o:IsPlayer() and o:Nick() or tostring(o), PB = bp.PB_Unit ~= nil,
				Faults = ok and faults or -1, Failed = {} }
			if ok then
				for _, t in ipairs(results) do
					if not t.OK then
						local msgs = {}
						if istable(t.Results) then
							for i = 1, math.min(#t.Results, 3) do
								local f = t.Results[i]
								msgs[#msgs + 1] = (IsValid(f.Ent) and f.Ent:GetClass() .. "#" .. f.Ent:EntIndex() .. ": " or "") .. tostring(f.Msg)
							end
						else msgs[1] = tostring(t.Results) end
						r.Failed[t.Test.ID] = { N = istable(t.Results) and #t.Results or 1, First = msgs }
					end
				end
			else r.Error = tostring(results) end
			out[#out + 1] = r
		end
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/autotest.json", util.TableToJSON(out, true))
	MsgN("[PB-live] autotest written")
end

Probes.ents = function(ply, args)
	-- Everything spawned after map load (not map entities), grouped by prop-protection owner and PB tag.
	local g = {}
	for _, e in ipairs(ents.GetAll()) do
		if e:MapCreationID() == -1 and not e:IsWeapon() and not e:IsPlayer() then
			local o = e.CPPIGetOwner and e:CPPIGetOwner()
			local key = (IsValid(o) and o:IsPlayer() and ("player " .. o:Nick()) or tostring(o)) .. (e.PB_Unit and " [PB unit]" or (e.PB_Squad and " [PB soldier]" or ""))
			local r = g[key] or { N = 0, Seats = 0, Crews = 0, Baseplates = 0, Controllers = 0, Classes = {} }
			g[key] = r
			r.N = r.N + 1
			local c = e:GetClass()
			if e:IsVehicle() then r.Seats = r.Seats + 1 end
			if c == "acf_crew" then r.Crews = r.Crews + 1 end
			if c == "acf_baseplate" then r.Baseplates = r.Baseplates + 1 end
			if c == "acf_controller" then r.Controllers = r.Controllers + 1 end
			r.Classes[c] = (r.Classes[c] or 0) + 1
		end
	end
	for _, r in pairs(g) do
		local l2 = {}
		for c, n in pairs(r.Classes) do l2[#l2 + 1] = c .. "=" .. n end
		table.sort(l2)
		r.Classes = table.concat(l2, " ", 1, math.min(#l2, 12))
	end
	file.CreateDir("pb_live")
	file.Write("pb_live/ents.json", util.TableToJSON(g, true))
end

Probes.clinfo = function(ply, args) -- what the clients report back (userinfo convars), to check the client command path
	local out = {}
	for _, p in ipairs(player.GetHumans()) do out[p:Nick()] = { pb_hud_units = p:GetInfoNum("pb_hud_units", -1), pb_hud = p:GetInfoNum("pb_hud", -1) } end
	file.CreateDir("pb_live")
	file.Write("pb_live/clinfo.json", util.TableToJSON(out, true))
end

Probes.owners = function(ply, args)
	file.CreateDir("pb_live")
	file.Write("pb_live/owners.json", util.TableToJSON(Owners(), true))
	MsgN("[PB-live] owners written: data/pb_live/owners.json")
end

concommand.Add("pb_live_report", function(ply, _, args)
	if not PB.Allowed(ply, "debug") then return end
	local probe = Probes[args[1] or ""]
	if probe then return probe(ply, args) end
	L.Write(args[1] == "seats")
	MsgN("[PB-live] report written: data/pb_live/report.json" .. (args[1] == "seats" and " (with seat hooks)" or ""))
end, nil, "Live testing: write data/pb_live/report.json, or a probe: seats, prof, alloc, hitches, gc, gcspy, calib, war, ... (dev/docs/LIVE.md).")

-- The file command channel (data/pb_live/cmd.txt) is sv_live_cmd.lua.

-- Player paste watch (owner: "my AdvDupe2 tank comes out unlinked / cannot be entered"): when a player's AdvDupe2 paste
-- finishes, record its size and run ACF's autotester 3 s later; any player part removed within 2 minutes of spawning is
-- logged with whoever called Remove(). Results go into data/pb_live/pastes.json (newest first).
L.Pastes = L.Pastes or {}
local function SavePastes()
	file.CreateDir("pb_live")
	file.Write("pb_live/pastes.json", util.TableToJSON(L.Pastes, true))
end
hook.Add("AdvDupe_FinishPasting", "PB_LivePasteWatch", function(data)
	if not CV:GetBool() then return end
	local info = data and data[1]
	local ply = info and info.Player
	local created = info and info.CreatedEntities
	if not (IsValid(ply) and type(created) == "table") then return end
	local rec = { Player = ply:Nick(), At = math.floor(CurTime()), Parts = 0, Baseplates = {}, Removed = {} }
	for _, e in pairs(created) do
		if IsValid(e) then
			rec.Parts = rec.Parts + 1
			e.PB_LivePaste, e.PB_LiveBorn = rec, CurTime()
			if e:GetClass() == "acf_baseplate" then rec.Baseplates[#rec.Baseplates + 1] = e end
		end
	end
	table.insert(L.Pastes, 1, rec)
	L.Pastes[6] = nil
	timer.Simple(3, function()
		rec.Autotest = {}
		for _, bp in ipairs(rec.Baseplates) do
			if IsValid(bp) and ACF and ACF.RunAllBaseplateAutotests then
				local ok, results, faults = pcall(ACF.RunAllBaseplateAutotests, bp)
				local sum = { Faults = ok and faults or -1, Failed = {} }
				for _, t in ipairs(ok and results or {}) do
					if not t.OK then
						local first = istable(t.Results) and t.Results[1]
						sum.Failed[t.Test.ID] = { N = istable(t.Results) and #t.Results or 1,
							First = first and ((IsValid(first.Ent) and first.Ent:GetClass() .. ": " or "") .. tostring(first.Msg)) or tostring(t.Results) }
					end
				end
				rec.Autotest[#rec.Autotest + 1] = sum
			end
		end
		for i, bp in ipairs(rec.Baseplates) do rec.Baseplates[i] = IsValid(bp) and bp:EntIndex() or -1 end
		SavePastes()
	end)
end)
-- Who removed a watched player part: Entity:Remove is wrapped only while pb_live is 1 (a patch registry entry,
-- installed and taken off by the convar).
PB.Patches.Register({ Name = "live_remove",
	Get = function() return FindMetaTable("Entity").Remove end,
	Set = function(f) FindMetaTable("Entity").Remove = f end,
	Make = function(orig)
		return function(me, ...)
			local rec = me.PB_LivePaste
			if rec and CurTime() - (me.PB_LiveBorn or 0) < 120 and #rec.Removed < 10 then
				rec.Removed[#rec.Removed + 1] = { Class = me:GetClass(), After = math.floor(CurTime() - me.PB_LiveBorn),
					By = (debug.traceback("", 2) or ""):gsub("\n", " <"):sub(1, 400) }
				SavePastes()
			end
			return orig(me, ...)
		end
	end })
do -- a server still running the wrapper from before the registry: its original comes back first
	local m = FindMetaTable("Entity")
	if m.PBLiveOrigRemove and m.Remove == m.PBLiveRemoveWrapper then m.Remove = m.PBLiveOrigRemove end
	m.PBLiveOrigRemove, m.PBLiveRemoveWrapper = nil, nil
end
local function RemoveWatch(on)
	if on then PB.Patches.Install("live_remove") else PB.Patches.Restore("live_remove") end
end
L.RemoveWatch = RemoveWatch
RemoveWatch(CV:GetBool())
cvars.AddChangeCallback("pb_live", function(_, _, new) RemoveWatch(new ~= "0") end, "PB_LiveRemoveWatch")

-- Hitch catcher: in singleplayer a slow server tick freezes the client frame. Every tick counts what happened in it
-- (entities created and removed, ACF damage events, PB paste active, PB scheduler ms); a tick over HITCH_MS is kept
-- (last 40) with those counts and its gap from the previous tick. `pb_live_report hitches` writes them.
local HITCH_MS = 100
L.Hitches = L.Hitches or {}
local TC, TR, TD = 0, 0, 0
hook.Add("OnEntityCreated", "PB_LiveHitchC", function() TC = TC + 1 end)
hook.Add("EntityRemoved", "PB_LiveHitchR", function() TR = TR + 1 end)
hook.Add("ACF_OnDamageEntity", "PB_LiveHitchD", function() TD = TD + 1 end)
local HLast, HHeap
hook.Add("Tick", "PB_LiveHitch", function()
	if not CV:GetBool() then HLast = nil return end -- off: one convar read a tick, nothing else
	local now, heap = SysTime(), collectgarbage("count")
	local ms = HLast and (now - HLast) * 1000 or 0
	local heapDrop = HHeap and HHeap - heap or 0 -- a big drop inside one slow tick is the garbage collector's pause
	HLast, HHeap = now, heap
	if ms > HITCH_MS and ms < 20000 then
		local s = PB.Sched and PB.Sched.Stats or {}
		table.insert(L.Hitches, 1, { Ms = math.floor(ms), At = math.floor(CurTime()), Created = TC, Removed = TR, AcfDamage = TD,
			Paste = PB.Paste and PB.Paste.Active and true or false, PBms = s.LastMs and math.floor(s.LastMs * 10) / 10 or nil,
			Units = PB.Units and #PB.Units.List or 0, Ents = #ents.GetAll(), HeapMB = math.floor(heap / 1024), HeapDropMB = math.floor(heapDrop / 1024) })
		L.Hitches[41] = nil
	end
	TC, TR, TD = 0, 0, 0
end)

Probes.features = function() include("pb/dev/smoke_features.lua") end
Probes.buy = function() include("pb/dev/smoke_buy.lua") end
Probes.lib = function() include("pb/dev/use_testbeds.lua") end
Probes.veh = function() include("pb/dev/smoke_veh.lua") end
Probes.tb23 = function() include("pb/dev/only_tb23.lua") end
