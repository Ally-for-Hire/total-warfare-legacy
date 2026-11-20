-- Live play reports for the owner's own game (tools/live.py, docs/LIVE.md). With pb_live 1 the server writes
-- data/pb_live/report.json every REPORT_EVERY s: Lua errors (PB and other addons), tick health, units and their
-- trouble, team kills, paste and prop-protection counters, and why each human's own seats can or cannot be entered.
-- `pb_live_report` writes one now; `pb_live_report seats` also asks every CanPlayerEnterVehicle hook by name which
-- one refuses the player's own seats (explicit only: some hooks show the player a warning when asked).

PB = PB or {}
PB.Live = PB.Live or {}
local L = PB.Live
L.Errors = L.Errors or {}
local CV = CreateConVar("pb_live", "0", FCVAR_ARCHIVE, "1 = write data/pb_live/report.json every 10 s for tools/live.py.", 0, 1)
local REPORT_EVERY, MAX_ERRORS, MAX_SEATS = 10, 40, 8 -- 10 s windows: a 60 s mean hid the bursts a player feels
local SysTime, max, floor = SysTime, math.max, math.floor

local function Reset() L.Ticks, L.TickSum, L.TickMax, L.Over50, L.Over100, L.TeamKills, L.Since = 0, 0, 0, 0, 0, 0, CurTime() end
if not L.Since then Reset() end

-- Server frame health between reports (wall time between ticks: what the player feels as lag).
local LastT
hook.Add("Tick", "PB_LiveTick", function()
	if not CV:GetBool() then LastT = nil return end
	local Now = SysTime()
	if LastT then
		local Ms = (Now - LastT) * 1000
		L.Ticks, L.TickSum, L.TickMax = L.Ticks + 1, L.TickSum + Ms, max(L.TickMax, Ms)
		if Ms > 50 then L.Over50 = L.Over50 + 1 end
		if Ms > 100 then L.Over100 = L.Over100 + 1 end
	end
	LastT = Now
end)

-- Lua errors, deduplicated by their first line; PB's own are flagged.
hook.Add("OnLuaError", "PB_Live", function(Err, Realm, Stack, Name)
	if not CV:GetBool() then return end
	local Text = tostring(Err)
	local Key = Text:sub(1, 140)
	local E = L.Errors[Key]
	if not E then
		if table.Count(L.Errors) >= MAX_ERRORS then return end
		local Top = type(Stack) == "table" and type(Stack[1]) == "table" and (Stack[1].File or Stack[1].short_src) or ""
		local Low = string.lower(Text .. " " .. tostring(Top) .. " " .. tostring(Name))
		E = { Text = Text:sub(1, 300), Addon = tostring(Name or ""), Realm = tostring(Realm or ""), N = 0, PB = Low:find("pb_npc_bases", 1, true) ~= nil or Low:find("lua/pb/", 1, true) ~= nil, First = floor(CurTime()) }
		L.Errors[Key] = E
	end
	E.N, E.Last = E.N + 1, floor(CurTime())
end)

-- Team kills: a soldier or vehicle killed by its own side.
local function SideOf(E)
	if not IsValid(E) then return end
	if E.PB_Squad then return E.PB_Squad.Base end
	if E.PB_Unit then return E.PB_Unit.Base end
	if E.PB_ATM then return E.PB_ATM.Squad and E.PB_ATM.Squad.Base end
end
hook.Add("OnNPCKilled", "PB_LiveTK", function(NPC, Att, Inf)
	if not (CV:GetBool() and NPC.PB_Squad) then return end
	local S = SideOf(Att) or SideOf(Inf)
	if S and not PB.BasesHostile(S, NPC.PB_Squad.Base) then L.TeamKills = L.TeamKills + 1 end
end)
hook.Add("PB_UnitDied", "PB_LiveTK", function(U, K)
	if CV:GetBool() and K and K ~= U and not PB.BasesHostile(K.Base, U.Base) then L.TeamKills = L.TeamKills + 1 end
end)

--- Why a player's own seat would refuse them, without asking hooks (no side effects): ACF crew and legality state.
local function SeatState(Ply, Seat)
	local S = { Class = Seat:GetClass(), Model = Seat:GetModel(), PB = Seat.PB_Unit ~= nil }
	local Con = Seat.CFW_GetContraption and Seat:CFW_GetContraption()
	if Con then
		S.AllCrewKilled = Con.ACF_AllCrewKilled or false
		local Crews, Unlinked = 0, 0
		for E in pairs(Con.ents or {}) do
			if IsValid(E) and E:GetClass() == "acf_crew" then
				Crews = Crews + 1
				if not next(E.Targets or {}) then Unlinked = Unlinked + 1 end
			end
		end
		S.Crews, S.UnlinkedCrews = Crews, Unlinked
	end
	S.SeatRestricted = Seat:GetTable().ACF_Restricted or false
	if Seat.ACF then S.LegalSeat = Seat.ACF.LegalSeat end
	return S
end

--- Asks each CanPlayerEnterVehicle hook on its own which one refuses (explicit command only: hooks may notify).
local function AskHooks(Ply, Seat)
	local Out = {}
	for Name, Fn in pairs(hook.GetTable().CanPlayerEnterVehicle or {}) do
		local Ok, R = pcall(Fn, Ply, Seat, 0)
		if not Ok then Out[tostring(Name)] = "error: " .. tostring(R):sub(1, 120)
		elseif R == false then Out[tostring(Name)] = "REFUSES" end
	end
	local Ok, GM = pcall(function() return GAMEMODE.CanPlayerEnterVehicle and GAMEMODE:CanPlayerEnterVehicle(Ply, Seat, 0) end)
	Out["(gamemode)"] = Ok and tostring(GM) or "error"
	return Out
end

function L.Build(WithHooks)
	local Sched = PB.Sched and PB.Sched.Stats or {}
	local R = {
		Map = game.GetMap(), Time = floor(CurTime()), Window = floor(CurTime() - L.Since),
		Tick = { N = L.Ticks, AvgMs = L.Ticks > 0 and L.TickSum / L.Ticks or 0, MaxMs = L.TickMax, Over50 = L.Over50, Over100 = L.Over100 },
		PB = { AvgMs = Sched.AvgMs, PeakMs = Sched.PeakMs, HeapKB = floor(collectgarbage("count")) },
		TeamKills = L.TeamKills, Errors = {}, Units = {}, Players = {},
		Counters = {
			Recycled = PB.Units and PB.Units.Recycled or 0, GaveUp = PB.Units and PB.Units.GaveUp or 0,
			Stalls = PB.Units and PB.Units.StallWhy or {}, WaterEscapes = PB.Units and PB.Units.WaterEscapes or 0, Drowned = PB.Units and PB.Units.Drowned or 0,
			NavStrictMiss = PB.Nav and PB.Nav.Stats and PB.Nav.Stats.StrictMiss or 0,
			PPRejected = PB.ACFGuards and PB.ACFGuards.CPPISwallowed or 0, PPWorld = PB.ACFGuards and PB.ACFGuards.CPPIWorld or 0,
			NPCs = PB.Infantry and PB.Infantry.NPCCount and PB.Infantry.NPCCount() or 0,
			InfantryEngine = PB.CV.InfantryEngine and PB.CV.InfantryEngine:GetInt() or 0, Soldiers = #ents.FindByClass("pb_soldier"),
			-- Soak gate (PLAN Phase 7): whole-server entity and hook counts and PB's own task count stay flat over hours.
			Ents = #ents.GetAll(), PBTasks = table.Count(PB.Sched.Tasks or {}),
			Hooks = (function() local N = 0 for _, T in pairs(hook.GetTable()) do N = N + table.Count(T) end return N end)(),
		},
		Paste = PB.Vehicles and PB.Vehicles.PasteStats and { Count = PB.Vehicles.PasteStats.Count, MaxMs = PB.Vehicles.PasteStats.MaxMs, Fallbacks = PB.Vehicles.PasteStats.Fallbacks } or nil,
	}
	R.GiveUps = PB.Units and PB.Units.GiveUps or {}
	R.Recycles = PB.Units and PB.Units.Recycles or {}
	R.Gov = PB.Gov and { Scale = PB.Gov.Scale, Why = PB.Gov.LastWhy, Log = PB.Gov.Log } or nil
	R.Sleep = PB.Units and { Sleeps = PB.Units.Sleeps or 0, Wakes = PB.Units.Wakes or {}, Ghosts = PB.Units.Ghosts or 0, SettleBlind = PB.Units.SettleBlind or 0, Rescued = PB.Units.Rescued or 0, Relocations = PB.Units.Relocations or 0 } or nil
	R.Brain = PB.Brain and { Stats = PB.Brain.Stats, Last = { unpack(PB.Brain.Log or {}, 1, 10) } } or nil
	R.Nav = { Source = PB.Nav.Source, Nodes = PB.Nav.Count, Lanes = PB.VNav and PB.VNav.Ready or false, LaneStats = PB.VNav and PB.VNav.Stats }
	for _, E in pairs(L.Errors) do R.Errors[#R.Errors + 1] = E end
	table.sort(R.Errors, function(A, B) return A.N > B.N end)
	for _, U in ipairs(PB.Units and PB.Units.All() or {}) do
		if U.Alive then
			R.Units[#R.Units + 1] = { Name = U.Entry and U.Entry.Name, Base = IsValid(U.Base) and U.Base:GetFactionName() or "?", Why = U.Why,
				Stuck = U.StuckTotal, FF = U.FFHeld, Hold = U.InHold or false, Casemate = U.Casemate, Dormant = U.Dormant or false, Ghost = U.Ghost or false, GhostDist = math.floor(U.GhostDist or 0),
				SleptS = math.floor((U.SleptTotal or 0) + (U.Dormant and CurTime() - (U.SleptAt or CurTime()) or 0)) }
		end
	end
	R.Focused = true
	for _, Ply in ipairs(player.GetHumans()) do if Ply:GetInfoNum("pb_live_focus", 1) == 0 then R.Focused = false end end
	for _, Ply in ipairs(player.GetHumans()) do
		local P = { Name = Ply:Nick(), InVehicle = Ply:InVehicle(), Seats = {} }
		for _, E in ipairs(ents.GetAll()) do
			if #P.Seats >= MAX_SEATS then break end
			if E:IsVehicle() and E.CPPIGetOwner and E:CPPIGetOwner() == Ply then
				local S = SeatState(Ply, E)
				if WithHooks then S.Hooks = AskHooks(Ply, E) end
				P.Seats[#P.Seats + 1] = S
			end
		end
		R.Players[#R.Players + 1] = P
	end
	return R
end

function L.Write(WithHooks)
	file.CreateDir("pb_live")
	file.Write("pb_live/report.json", util.TableToJSON(L.Build(WithHooks), true))
	Reset()
end

timer.Create("PB_LiveReport", REPORT_EVERY, 0, function() if CV:GetBool() then L.Write(false) end end)

--- Every seat and crew entity with its prop-protection owner (who owns what decides links, armour and entry).
local function Owners()
	local Out = {}
	for _, E in ipairs(ents.GetAll()) do
		if E:IsVehicle() or E:GetClass() == "acf_crew" then
			local O = E.CPPIGetOwner and E:CPPIGetOwner()
			local NP = NADMOD and NADMOD.Props and NADMOD.Props[E:EntIndex()]
			Out[#Out + 1] = { Ent = tostring(E), Owner = tostring(O), Nadmod = NP and tostring(NP.Name) or "none", PB = E.PB_Unit ~= nil,
				Links = E:GetClass() == "acf_crew" and table.Count(E.Targets or {}) or nil, Spawner = tostring(E.PB_LiveSpawner) }
			if #Out >= 60 then break end
		end
	end
	return Out
end

-- Lag profile: times every per-tick hook of every addon by name for Seconds, plus an entity census (by class, and
-- awake physics objects: what the physics solver is actually simulating) and the engine's own server frame time.
local PROF_EVENTS = { "Think", "Tick", "PlayerTick", "SetupMove", "Move", "FinishMove", "PlayerPostThink", "ShouldCollide",
	"EntityTakeDamage", "OnEntityCreated", "PlayerThink", "PhysicsCollide", "Tick" }
local function FrameMs() if engine.ServerFrameTime then local A, B = engine.ServerFrameTime() return A * 1000, (B or 0) * 1000 end return -1, -1 end
function L.Profile(Seconds, Done)
	for _, S in ipairs(L.ProfSaved or {}) do hook.Add(S[1], S[2], S[3]) end -- a run that died left its wrappers
	local Saved, Cost, Calls = {}, {}, {}
	L.ProfSaved = Saved
	local Seen = {}
	for _, Ev in ipairs(PROF_EVENTS) do
		if not Seen[Ev] then
			Seen[Ev] = true
			for Name, Fn in pairs(table.Copy(hook.GetTable()[Ev] or {})) do
				-- Only hooks named by a string: a hook keyed by an object (an entity) is called with that object as self,
				-- and re-adding a wrapper under such a key broke ACF crew live (every crew Think errored until a map
				-- reload, with DLib's hook library). Object-keyed hooks are left alone and not profiled.
				if isfunction(Fn) and isstring(Name) and Name ~= "PB_LiveTick" then
					local Key = Ev .. " / " .. tostring(Name)
					Saved[#Saved + 1] = { Ev, Name, Fn }
					hook.Add(Ev, Name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local T = SysTime()
						local A, B, C, D, E, F = Fn(...)
						Cost[Key], Calls[Key] = (Cost[Key] or 0) + (SysTime() - T), (Calls[Key] or 0) + 1
						return A, B, C, D, E, F
					end)
				end
			end
		end
	end
	local F0 = FrameMs()
	local T0, Ticks = SysTime(), 0
	hook.Add("Tick", "PB_LiveProfTicks", function() Ticks = Ticks + 1 end)
	timer.Simple(Seconds, function()
		for _, S in ipairs(Saved) do hook.Add(S[1], S[2], S[3]) end
		L.ProfSaved = nil
		hook.Remove("Tick", "PB_LiveProfTicks")
		local Wall = SysTime() - T0
		local Hooks = {}
		for K, V in pairs(Cost) do Hooks[#Hooks + 1] = { Hook = K, MsPerSec = V * 1000 / Seconds, Calls = Calls[K] } end
		table.sort(Hooks, function(A, B) return A.MsPerSec > B.MsPerSec end)
		local HookSum = 0
		for _, H in ipairs(Hooks) do HookSum = HookSum + H.MsPerSec end
		while #Hooks > 25 do table.remove(Hooks) end
		local Classes, Awake, AwakeBy, Total = {}, 0, {}, 0
		for _, E in ipairs(ents.GetAll()) do
			Total = Total + 1
			local C = E:GetClass()
			Classes[C] = (Classes[C] or 0) + 1
			local P = E:GetPhysicsObject()
			if IsValid(P) and P:IsMotionEnabled() and not P:IsAsleep() then
				Awake = Awake + 1
				AwakeBy[C] = (AwakeBy[C] or 0) + 1
			end
		end
		local function Top(T, N)
			local L2 = {}
			for K, V in pairs(T) do L2[#L2 + 1] = { K, V } end
			table.sort(L2, function(A, B) return A[2] > B[2] end)
			while #L2 > N do table.remove(L2) end
			return L2
		end
		local F1, F1S = FrameMs()
		Done({ Seconds = Seconds, Hooks = Hooks, Entities = Total, Classes = Top(Classes, 20), Awake = Awake, AwakeBy = Top(AwakeBy, 15),
			ServerFrameMs = F1, ServerFrameStdMs = F1S, ServerFrameMsBefore = F0, TicksPerSec = Ticks / Wall, TickRate = 1 / engine.TickInterval(),
			HooksMsPerSec = HookSum,
			NPCs = #ents.FindByClass("npc_*"), Ragdolls = #ents.FindByClass("prop_ragdoll") })
	end)
end

-- Who spawned what (sandbox's own record, independent of prop protection).
hook.Add("PlayerSpawnedVehicle", "PB_LiveSpawner", function(Ply, E) E.PB_LiveSpawner = Ply end)

concommand.Add("pb_live_report", function(Ply, _, Args)
	if IsValid(Ply) and not (Ply:IsListenServerHost() or Ply:IsAdmin()) then return end
	if Args[1] == "prof" then
		MsgN("[PB-live] profiling 5 s ...")
		L.Profile(5, function(R)
			file.CreateDir("pb_live")
			file.Write("pb_live/prof.json", util.TableToJSON(R, true))
			MsgN("[PB-live] profile written: data/pb_live/prof.json")
		end)
		return
	end
	if Args[1] == "pastetest" then
		-- Pastes a crewed library tank as the host player through AdvDupe2 (the path a player's own paste takes) and
		-- measures what the owner sees broken: crew links, gun-ammo links, convex armour, entity data. "bare" switches
		-- PB's global CPPI wrapper off for that paste, so the two runs say whether PB is involved.
		local Host = IsValid(Ply) and Ply or player.GetHumans()[1]
		if not (IsValid(Host) and AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Paste) then MsgN("[PB-live] pastetest: no player or AdvDupe2") return end
		local Pick
		if Args[2] == "file" then -- a player's own dupe file under data/: pastetest file advdupe2/<path>.txt
			local Rel = table.concat(Args, " ", 3)
			Pick = { Name = Rel, File = Rel, Root = "DATA" }
		end
		for _, E in pairs(PB.Vehicles.Library or {}) do if not Pick and E.Name == "T-85M" then Pick = E end end
		for _, E in pairs(PB.Vehicles.Library or {}) do if not Pick and E.Role == "MBT" then Pick = E end end
		local Raw = Pick and file.Read(Pick.File or Pick.ID, Pick.Root or "DATA")
		local Dupe = Raw and PB.Codec.Decode(Raw)
		if not Dupe then MsgN("[PB-live] pastetest: no dupe") return end
		local Bare = Args[2] == "bare"
		local Meta, G = FindMetaTable("Entity"), PB.ACFGuards
		local Wrapped = Bare and G and G.CPPIOriginal and Meta.CPPISetOwner == G.CPPIGuarded
		if Wrapped then Meta.CPPISetOwner = G.CPPIOriginal end
		local Where = Host:GetPos() + Host:GetForward() * 700 + Vector(0, 0, 80)
		local Ok, Created = pcall(AdvDupe2.duplicator.Paste, Host, Dupe.Entities, Dupe.Constraints or {}, Where, Angle(0, Host:EyeAngles().y, 0), nil, true)
		if Wrapped then Meta.CPPISetOwner = G.CPPIGuarded end
		if not Ok then MsgN("[PB-live] pastetest: paste error " .. tostring(Created)) return end
		timer.Simple(3, function()
			local R = { Dupe = Pick.Name, Bare = Bare, Ents = 0, Crews = 0, CrewsUnlinked = 0, Guns = 0, GunsNoAmmo = 0, Convexes = 0,
				DefaultConvexes = 0, NoEntityMods = 0, NotOwned = 0, ArmorMeshMods = 0 }
			for _, E in pairs(Created or {}) do
				if IsValid(E) then
					R.Ents = R.Ents + 1
					local C = E:GetClass()
					if C == "acf_crew" then R.Crews = R.Crews + 1 if not next(E.Targets or {}) then R.CrewsUnlinked = R.CrewsUnlinked + 1 end end
					if C == "acf_gun" then R.Guns = R.Guns + 1 if not next(E.Crates or {}) then R.GunsNoAmmo = R.GunsNoAmmo + 1 end end
					local M = E.ACF_Volumetric_Mesh
					for _, Cv in ipairs(M and M.Convexes or {}) do
						R.Convexes = R.Convexes + 1
						if Cv.Material == nil or Cv.Material == "Default" then R.DefaultConvexes = R.DefaultConvexes + 1 end
					end
					if not E.EntityMods or not next(E.EntityMods) then R.NoEntityMods = R.NoEntityMods + 1 end
					if E.EntityMods and E.EntityMods.ACF_ArmorMesh then R.ArmorMeshMods = R.ArmorMeshMods + 1 end
					if E.CPPIGetOwner and E:CPPIGetOwner() ~= Host then R.NotOwned = R.NotOwned + 1 end
				end
			end
			file.CreateDir("pb_live")
			file.Write("pb_live/pastetest" .. (Bare and "_bare" or "") .. ".json", util.TableToJSON(R, true))
			MsgN("[PB-live] pastetest written")
			-- Dupe entities that did not come out, with the factory's reason (ACF returns nil + why instead of throwing).
			R.Missing = {}
			for Idx, V in pairs(Dupe.Entities) do
				if not IsValid(Created and Created[Idx]) and #R.Missing < 15 then
					local Why = "?"
					local EC = duplicator.FindEntityClass(V.Class)
					if EC and EC.Func then
						local Args = {}
						for I, Key in ipairs(EC.Args or {}) do
							if Key == "Pos" or Key == "pos" then Args[I] = Where elseif Key == "Angle" or Key == "Ang" or Key == "ang" then Args[I] = Angle()
							elseif Key == "Data" then Args[I] = V else Args[I] = V[Key] end
						end
						local Ok3, Ent3, Why3 = pcall(EC.Func, Host, unpack(Args, 1, #(EC.Args or {})))
						Why = Ok3 and (IsValid(Ent3) and "spawns fine on its own" or tostring(Why3)) or ("error: " .. tostring(Ent3))
						if Ok3 and IsValid(Ent3) then Ent3:Remove() end
					else Why = "no duplicator class" end
					R.Missing[#R.Missing + 1] = { Index = Idx, Class = V.Class, Why = Why:sub(1, 200) }
				end
			end
			-- Links the dupe asks for that did not take: ask Link() itself why (engine -> gearboxes, gun -> crates).
			R.LinkRefusals = {}
			for Idx, V in pairs(Dupe.Entities) do
				local E, U = Created and Created[Idx], V.ACF_UserData
				if IsValid(E) and type(U) == "table" and E.Link and #R.LinkRefusals < 12 then
					for _, Field in ipairs({ "Gearboxes", "Crates", "FuelTanks", "Engines" }) do
						for _, TIdx in ipairs(type(U[Field]) == "table" and U[Field] or {}) do
							local T = Created[TIdx]
							if not IsValid(T) then
								R.LinkRefusals[#R.LinkRefusals + 1] = { From = V.Class, Field = Field, Target = TIdx, Why = "target was not created" }
							else
								local Ok4, Res, Msg = pcall(E.Link, E, T)
								if not (Ok4 and Res) then
									R.LinkRefusals[#R.LinkRefusals + 1] = { From = V.Class, To = T:GetClass(), Field = Field, Why = Ok4 and tostring(Msg) or ("error: " .. tostring(Res)) }
								end
							end
						end
					end
				end
			end
			-- ACF's own verdict on the direct paste, to compare with the tool paste (pastes.json)
			for _, E in pairs(Created or {}) do
				if IsValid(E) and E:GetClass() == "acf_baseplate" and ACF and ACF.RunAllBaseplateAutotests then
					local Ok2, Res, Faults = pcall(ACF.RunAllBaseplateAutotests, E)
					R.AutotestFaults, R.AutotestFailed = Ok2 and Faults or -1, {}
					for _, T in ipairs(Ok2 and Res or {}) do if not T.OK then R.AutotestFailed[T.Test.ID] = istable(T.Results) and #T.Results or 1 end end
				end
			end
			file.Write("pb_live/pastetest" .. (Bare and "_bare" or "") .. ".json", util.TableToJSON(R, true))
			timer.Simple(30, function() for _, E in pairs(Created or {}) do if IsValid(E) then E:Remove() end end end)
		end)
		return
	end
	if Args[1] == "armor" then
		-- Volumetric armour audit: convexes left on the "Default" material are effectively unarmoured. "Lost" counts
		-- entities whose saved materials (ACF_ArmorMesh) name armour but whose live convexes are all Default: a restore
		-- that failed, as opposed to a dupe that never had armour data.
		local Out = {}
		local function Audit(Key, E)
			local M = E.ACF_Volumetric_Mesh
			if not M then return end
			local R = Out[Key] or { Ents = 0, Convexes = 0, Default = 0, NoData = 0, Lost = 0 }
			Out[Key] = R
			R.Ents = R.Ents + 1
			local Def = 0
			for _, C in ipairs(M.Convexes or {}) do
				R.Convexes = R.Convexes + 1
				if C.Material == nil or C.Material == "Default" then R.Default, Def = R.Default + 1, Def + 1 end
			end
			local Saved = E.EntityMods and E.EntityMods.ACF_ArmorMesh
			if not Saved and not (E.EntityMods and E.EntityMods.ACF_Armor) then R.NoData = R.NoData + 1 end
			if Saved and Saved.Materials and Def == #(M.Convexes or {}) and Def > 0 then
				for _, Mat in pairs(Saved.Materials) do if Mat ~= "Default" then R.Lost = R.Lost + 1 break end end
			end
		end
		for _, E in ipairs(ents.GetAll()) do
			if E.PB_Unit then Audit("pb", E)
			else
				local O = E.CPPIGetOwner and E:CPPIGetOwner()
				if IsValid(O) and O:IsPlayer() then Audit("player " .. O:Nick(), E) end
			end
		end
		file.CreateDir("pb_live")
		file.Write("pb_live/armor.json", util.TableToJSON(Out, true))
		MsgN("[PB-live] armour audit written: data/pb_live/armor.json")
		return
	end
	if Args[1] == "alloc" then
		-- Garbage per hook: every per-tick hook of every addon, KB allocated per second (a GC step inside a call can
		-- make one call negative; only growth is summed). Plus the whole heap's growth rate over the window.
		local Saved, KB, Calls, Seen = {}, {}, {}, {}
		local Events = { "Think", "Tick", "PlayerTick", "SetupMove", "Move", "FinishMove", "PlayerPostThink", "ShouldCollide",
			"EntityTakeDamage", "OnEntityCreated", "PhysicsCollide", "PlayerThink", "ACF_OnDamageEntity", "EntityRemoved", "ACF_OnTick" }
		for _, Ev in ipairs(Events) do
			if not Seen[Ev] then
				Seen[Ev] = true
				for Name, Fn in pairs(table.Copy(hook.GetTable()[Ev] or {})) do
					if isfunction(Fn) and isstring(Name) then -- object-keyed hooks are left alone (see the prof probe)
						local Key = Ev .. " / " .. tostring(Name)
						Saved[#Saved + 1] = { Ev, Name, Fn }
						hook.Add(Ev, Name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
							local M = collectgarbage("count")
							local A, B, C, D, E, F = Fn(...)
							local G = collectgarbage("count") - M
							if G > 0 then KB[Key] = (KB[Key] or 0) + G end
							Calls[Key] = (Calls[Key] or 0) + 1
							return A, B, C, D, E, F
						end)
					end
				end
			end
		end
		local T0, H0, Grown, HLastA = SysTime(), collectgarbage("count"), 0, collectgarbage("count")
		hook.Add("Tick", "PB_LiveAllocHeap", function()
			local H = collectgarbage("count")
			if H > HLastA then Grown = Grown + (H - HLastA) end
			HLastA = H
		end)
		timer.Simple(10, function()
			for _, S2 in ipairs(Saved) do hook.Add(S2[1], S2[2], S2[3]) end
			hook.Remove("Tick", "PB_LiveAllocHeap")
			local Wall = SysTime() - T0
			local Out = {}
			for K, V in pairs(KB) do Out[#Out + 1] = { Hook = K, KBps = V / Wall, Calls = Calls[K] } end
			table.sort(Out, function(A, B) return A.KBps > B.KBps end)
			while #Out > 30 do table.remove(Out) end
			local Sum = 0
			for _, O in ipairs(Out) do Sum = Sum + O.KBps end
			file.CreateDir("pb_live")
			file.Write("pb_live/alloc.json", util.TableToJSON({ HeapGrowthKBps = Grown / Wall, HooksKBps = Sum, Top = Out }, true))
			MsgN("[PB-live] alloc profile written")
		end)
		return
	end
	if Args[1] == "gc" then
		-- GC probe: do Vector/Angle userdata carry finalizers, what one full collect costs, and a hitch A/B of the
		-- collector's step multiplier (default for W s, then 400 for W s; restored after). -> data/pb_live/gc.json
		local W = tonumber(Args[2]) or 90
		local function HasGC(N) local M = FindMetaTable(N) return M and M.__gc ~= nil or false end
		local Out = { VectorGC = HasGC("Vector"), AngleGC = HasGC("Angle"), EntityGC = HasGC("Entity"), HeapBeforeMB = math.floor(collectgarbage("count") / 1024) }
		local T0 = SysTime()
		collectgarbage("collect")
		Out.FullCollectMs = math.floor((SysTime() - T0) * 1000)
		Out.HeapAfterMB = math.floor(collectgarbage("count") / 1024)
		local Prev = collectgarbage("setstepmul", 200) collectgarbage("setstepmul", Prev)
		Out.StepMulDefault = Prev
		local Phase, Last, Res = 1, nil, { { Mul = Prev, Over = 0, Worst = 0, Ticks = 0 }, { Mul = 400, Over = 0, Worst = 0, Ticks = 0 } }
		hook.Add("Tick", "PB_LiveGC", function()
			local Now = SysTime()
			if Last then
				local R, D = Res[Phase], (Now - Last) * 1000
				R.Ticks = R.Ticks + 1
				if D > 100 then R.Over = R.Over + 1 end
				if D > R.Worst then R.Worst = math.floor(D) end
			end
			Last = Now
		end)
		MsgN("[PB-live] gc probe: full collect " .. Out.FullCollectMs .. " ms; A/B running " .. (W * 2) .. " s")
		timer.Simple(W, function()
			Phase = 2
			collectgarbage("setstepmul", 400)
			timer.Simple(W, function()
				hook.Remove("Tick", "PB_LiveGC")
				collectgarbage("setstepmul", Prev)
				Out.AB = Res
				file.CreateDir("pb_live")
				file.Write("pb_live/gc.json", util.TableToJSON(Out, true))
				MsgN("[PB-live] gc probe written")
			end)
		end)
		return
	end
	if Args[1] == "gcspy" then
		-- Who calls collectgarbage (anything but "count"/no-op reads), how long it takes, and whether the slow ticks
		-- contained such a call or a heap drop. Wraps the global for W s (default 120). -> data/pb_live/gcspy.json
		local W = tonumber(Args[2]) or 120
		local Orig = L.GCOrig or collectgarbage
		L.GCOrig = Orig
		local Calls, InTick, Slow, Last, LastHeap = {}, false, {}, nil, Orig("count")
		collectgarbage = function(Opt, ...)
			if Opt == "count" then return Orig(Opt, ...) end
			local T0 = SysTime()
			local A, B = Orig(Opt, ...)
			local Ms = (SysTime() - T0) * 1000
			local Info = debug.getinfo(2, "Sl")
			local K = tostring(Opt) .. " @ " .. (Info and (Info.short_src .. ":" .. (Info.currentline or 0)) or "?")
			local C = Calls[K] or { N = 0, Ms = 0, Worst = 0 }
			Calls[K] = C
			C.N, C.Ms = C.N + 1, C.Ms + Ms
			if Ms > C.Worst then C.Worst = math.floor(Ms) end
			InTick = InTick or Ms > 20 and K
			return A, B
		end
		gcinfo = gcinfo -- unchanged; gcinfo() only reads
		hook.Add("Tick", "PB_LiveGCSpy", function()
			local Now, Heap = SysTime(), Orig("count")
			if Last and (Now - Last) > 0.1 then
				Slow[#Slow + 1] = { Ms = math.floor((Now - Last) * 1000), HeapMB = math.floor(Heap / 1024), DropMB = math.floor((LastHeap - Heap) / 1024), Call = InTick or nil }
			end
			Last, LastHeap, InTick = Now, Heap, false
		end)
		MsgN("[PB-live] gcspy running " .. W .. " s")
		timer.Simple(W, function()
			hook.Remove("Tick", "PB_LiveGCSpy")
			collectgarbage = Orig
			local Out = {}
			for K, C in pairs(Calls) do Out[#Out + 1] = { Where = K, N = C.N, TotalMs = math.floor(C.Ms), Worst = C.Worst } end
			table.sort(Out, function(A, B) return A.TotalMs > B.TotalMs end)
			file.CreateDir("pb_live")
			file.Write("pb_live/gcspy.json", util.TableToJSON({ Calls = Out, Slow = Slow }, true))
			MsgN("[PB-live] gcspy written")
		end)
		return
	end
	if Args[1] == "war" then
		-- War placement diagnosis: bases and each human's aim point with their sky trace, contents, outdoors verdict and
		-- nearest nav node / piece; per nav piece: nodes, nodes under real sky, height range. -> data/pb_live/war.json
		local Nav = PB.Nav
		local function SkyAt(P)
			local T = util.TraceLine({ start = P + Vector(0, 0, 40), endpos = P + Vector(0, 0, 32768), mask = MASK_SOLID_BRUSHONLY })
			return { Hit = T.Hit, HitSky = T.HitSky, StartSolid = T.StartSolid, HitZ = math.floor(T.HitPos.z), Tex = T.HitTexture,
				Contents = util.PointContents(P + Vector(0, 0, 24)), Outdoors = PB.WarOutdoors and PB.WarOutdoors(P) or "n/a" }
		end
		local function NavAt(P)
			local N = Nav and Nav.Ready and Nav.Nearest(P)
			if not N then return nil end
			return { Comp = Nav.Comp[N], Dry = Nav.DryComp and Nav.DryComp[N], NodeZ = math.floor(Nav.Pos[N].z), Dist = math.floor(Nav.Pos[N]:Distance(P)) }
		end
		local function Where(P) return { X = math.floor(P.x), Y = math.floor(P.y), Z = math.floor(P.z), Sky = SkyAt(P), Nav = NavAt(P) } end
		local Out = { Map = game.GetMap(), NavSource = Nav and Nav.Source, NavCount = Nav and Nav.Count, Bases = {}, Humans = {}, Comps = {} }
		for _, B in ipairs(PB.ActiveBases()) do
			local W = Where(B:GetPos())
			W.Name = B:GetFactionName()
			Out.Bases[#Out.Bases + 1] = W
		end
		for _, Ply in ipairs(player.GetHumans()) do
			local Tr = Ply:GetEyeTrace()
			Out.Humans[#Out.Humans + 1] = { Feet = Where(Ply:GetPos()), Aim = Tr and Tr.Hit and Where(Tr.HitPos) or nil, AimSky = Tr and Tr.HitSky }
		end
		if Nav and Nav.Ready then
			local Comps, Stride = {}, math.max(1, math.floor(Nav.Count / 3000))
			for N = 1, Nav.Count, Stride do
				local C = Nav.Comp[N]
				if C then
					local E = Comps[C]
					if not E then E = { Comp = C, N = 0, Sky = 0, MinZ = math.huge, MaxZ = -math.huge } Comps[C] = E end
					local P = Nav.Pos[N]
					E.N, E.MinZ, E.MaxZ = E.N + 1, math.min(E.MinZ, math.floor(P.z)), math.max(E.MaxZ, math.floor(P.z))
					if PB.WarOutdoors and PB.WarOutdoors(P) then E.Sky = E.Sky + 1 end
				end
			end
			for _, E in pairs(Comps) do Out.Comps[#Out.Comps + 1] = E end
			table.sort(Out.Comps, function(A, B) return A.N > B.N end)
			while #Out.Comps > 12 do table.remove(Out.Comps) end
		end
		file.CreateDir("pb_live")
		file.Write("pb_live/war.json", util.TableToJSON(Out, true))
		MsgN("[PB-live] war diagnosis written")
		return
	end
	if Args[1] == "calib" then
		-- Engine call costs in this game (docs/BENCH.md): microseconds and KB of garbage per call for the calls PB makes,
		-- on a live PB vehicle when there is one (else any prop), plus the repeatable AIO controller calls. The bench
		-- (tools/bench/pb_bench.lua --calib) turns its call counts into milliseconds with these. One burst of ~30-80 ms.
		local N = tonumber(Args[2]) or 2000
		local U
		for _, X in ipairs(PB.Units and PB.Units.All() or {}) do if X.Alive and X.Activated and IsValid(X.Baseplate) then U = X break end end
		local E = U and U.Baseplate
		if not IsValid(E) then for _, X in ipairs(ents.FindByClass("prop_physics")) do E = X break end end
		if not IsValid(E) then MsgN("[PB-live] calib: no PB vehicle or prop to measure on") return end
		local Phys = E:GetPhysicsObject()
		local P0 = E:GetPos()
		local LTr = { start = P0 + Vector(0, 0, 60), endpos = P0 + Vector(600, 0, 60), mask = MASK_SOLID, output = {} }
		local HTr = { start = P0 + Vector(0, 0, 60), endpos = P0 + Vector(600, 0, 60), mins = Vector(-60, -60, 0), maxs = Vector(60, 60, 60), mask = MASK_SOLID, output = {} }
		local Off = Vector(10, 0, 0)
		local Cases = {
			{ "GetPos", function() return E:GetPos() end },
			{ "GetVelocity", function() return E:GetVelocity() end },
			{ "GetAngles", function() return E:GetAngles() end },
			{ "GetForward", function() return E:GetForward() end },
			{ "LocalToWorld", function() return E:LocalToWorld(Off) end },
			{ "GetClass", function() return E:GetClass() end },
			{ "GetPhysicsObject", function() return E:GetPhysicsObject() end },
			{ "Phys.GetMass", function() return Phys:GetMass() end },
			{ "Phys.IsMotionEnabled", function() return Phys:IsMotionEnabled() end },
			{ "util.TraceLine", function() return util.TraceLine(LTr) end },
			{ "util.TraceHull", function() return util.TraceHull(HTr) end },
			{ "util.PointContents", function() return util.PointContents(P0) end },
			{ "Vector", function() return Vector(1, 2, 3) end },
			{ "Angle", function() return Angle(1, 2, 3) end },
			{ "player.GetAll", function() return player.GetAll() end },
		}
		if U and IsValid(U.Ctrl) and U.T then
			local C, T = U.Ctrl, U.T
			Cases[#Cases + 1] = { "ProcessTurrets", function() return C:ProcessTurrets(T, T.HitPos or P0) end, 40 }
			Cases[#Cases + 1] = { "ProcessDrivetrain", function() return C:ProcessDrivetrain(T) end, 40 }
		end
		local Out = { On = U and "PB vehicle" or "prop", N = N, Costs = {} }
		local Empty = function() end
		local T0 = SysTime()
		for _ = 1, N do Empty() end
		local Base = (SysTime() - T0) / N
		for _, Cs in ipairs(Cases) do
			local Name, Fn, Reps = Cs[1], Cs[2], Cs[3] or N
			collectgarbage("stop")
			local K0, S0 = collectgarbage("count"), SysTime()
			for _ = 1, Reps do Fn() end
			local Dt, DK = SysTime() - S0, collectgarbage("count") - K0
			collectgarbage("restart")
			Out.Costs[Name] = { Us = math.max(Dt / Reps - Base, 0) * 1e6, KB = DK / Reps }
		end
		-- The bench reads this as a Lua table (no JSON parser there).
		local Lines = { "return {" }
		for Name, C in pairs(Out.Costs) do Lines[#Lines + 1] = string.format("[%q] = { Us = %.4f, KB = %.5f },", Name, C.Us, C.KB) end
		Lines[#Lines + 1] = "}"
		file.CreateDir("pb_live")
		file.Write("pb_live/calib.txt", table.concat(Lines, "\n"))
		file.Write("pb_live/calib.json", util.TableToJSON(Out, true))
		MsgN("[PB-live] calib written (" .. Out.On .. ")")
		return
	end
	if Args[1] == "hitches" then
		file.CreateDir("pb_live")
		file.Write("pb_live/hitches.json", util.TableToJSON(L.Hitches, true))
		MsgN("[PB-live] hitches written")
		return
	end
	if Args[1] == "trim" then -- render trim for every live PB vehicle now (new ones get it when ready)
		local N = 0
		for _, U in ipairs(PB.Units and PB.Units.All() or {}) do N = N + (PB.Units.Trim and PB.Units.Trim(U) or 0) end
		MsgN("[PB-live] trimmed " .. N .. " hidden parts")
		return
	end
	if Args[1] == "renderab" then
		-- Render A/B: 5 s windows of client frame times and server ticks with everything drawn, with PB vehicles hidden,
		-- and with PB vehicles and soldiers hidden; then everything is drawn again. -> data/pb_live/renderab.json
		local Humans = player.GetHumans()
		local function Hide(Kind, On)
			for _, E in ipairs(ents.GetAll()) do
				if (Kind == "veh" and E.PB_Unit) or (Kind == "inf" and (E.PB_Squad or (IsValid(E:GetParent()) and E:GetParent().PB_Squad))) then
					if On then if not E:GetNoDraw() then E.PB_LiveHidden = true E:SetNoDraw(true) end
					elseif E.PB_LiveHidden then E.PB_LiveHidden = nil E:SetNoDraw(false) end
				end
			end
		end
		local Ticks, Last, Win = {}, SysTime(), nil
		hook.Add("Tick", "PB_LiveRenderAB", function()
			local Now = SysTime()
			if Win then local W = Ticks[Win] or {} Ticks[Win] = W W[#W + 1] = Now - Last end
			Last = Now
		end)
		local function Window(Tag, After)
			Win = Tag
			for _, P in ipairs(Humans) do P:ConCommand("pb_live_cl_fps " .. Tag) end
			timer.Simple(5.5, After)
		end
		local function TickStats(Tag)
			local W, Sum, Max = Ticks[Tag] or {}, 0, 0
			for _, D in ipairs(W) do Sum, Max = Sum + D, math.max(Max, D) end
			return { Ticks = #W, PerSec = Sum > 0 and #W / Sum or 0, WorstMs = Max * 1000 }
		end
		Window("all", function()
			Hide("veh", true)
			Window("noveh", function()
				Hide("inf", true)
				Window("nopb", function()
					Win = nil
					hook.Remove("Tick", "PB_LiveRenderAB")
					Hide("veh", false) Hide("inf", false)
					timer.Simple(1, function()
						local Out = { Server = { all = TickStats("all"), noveh = TickStats("noveh"), nopb = TickStats("nopb") }, Client = {} }
						for _, T in ipairs({ "all", "noveh", "nopb" }) do
							Out.Client[T] = util.JSONToTable(file.Read("pb_live/fps_" .. T .. ".json", "DATA") or "") or {}
						end
						file.Write("pb_live/renderab.json", util.TableToJSON(Out, true))
						MsgN("[PB-live] render A/B written")
					end)
				end)
			end)
		end)
		return
	end
	if Args[1] == "physab" then
		-- A/B of PB vehicles' physics cost: 3 s of tick times as they are, 3 s with every PB part frozen, then restored.
		local Parts = {}
		for _, U in ipairs(PB.Units and PB.Units.All() or {}) do
			for _, E in ipairs(U.Ents or {}) do
				local P = IsValid(E) and E:GetPhysicsObject()
				if IsValid(P) and P:IsMotionEnabled() then Parts[#Parts + 1] = P end
			end
		end
		local Win = { {}, {} }
		local Phase, Last = 1, SysTime()
		hook.Add("Tick", "PB_LivePhysAB", function()
			local Now = SysTime()
			local W = Win[Phase]
			if W then W[#W + 1] = (Now - Last) * 1000 end
			Last = Now
		end)
		local function Stats(W)
			local Sum, Max, Over = 0, 0, 0
			for _, Ms in ipairs(W) do Sum, Max = Sum + Ms, math.max(Max, Ms) if Ms > 50 then Over = Over + 1 end end
			return { Ticks = #W, AvgMs = #W > 0 and Sum / #W or 0, MaxMs = Max, Over50 = Over }
		end
		timer.Simple(3, function()
			Phase = 2
			for _, P in ipairs(Parts) do if IsValid(P) then P:EnableMotion(false) end end
			timer.Simple(3, function()
				Phase = 3
				hook.Remove("Tick", "PB_LivePhysAB")
				for _, P in ipairs(Parts) do if IsValid(P) then P:EnableMotion(true) P:Wake() end end
				file.CreateDir("pb_live")
				file.Write("pb_live/physab.json", util.TableToJSON({ Parts = #Parts, Live = Stats(Win[1]), Frozen = Stats(Win[2]) }, true))
				MsgN("[PB-live] physics A/B written")
			end)
		end)
		return
	end
	if Args[1] == "autotest" then
		-- ACF's own autotester on every baseplate: which tests fail, with their first messages.
		local Out = {}
		for _, BP in ipairs(ents.FindByClass("acf_baseplate")) do
			if ACF and ACF.RunAllBaseplateAutotests then
				local Ok, Results, Faults = pcall(ACF.RunAllBaseplateAutotests, BP)
				local O = BP.CPPIGetOwner and BP:CPPIGetOwner()
				local R = { Index = BP:EntIndex(), Owner = IsValid(O) and O:IsPlayer() and O:Nick() or tostring(O), PB = BP.PB_Unit ~= nil,
					Faults = Ok and Faults or -1, Failed = {} }
				if Ok then
					for _, T in ipairs(Results) do
						if not T.OK then
							local Msgs = {}
							if istable(T.Results) then
								for I = 1, math.min(#T.Results, 3) do
									local F = T.Results[I]
									Msgs[#Msgs + 1] = (IsValid(F.Ent) and F.Ent:GetClass() .. "#" .. F.Ent:EntIndex() .. ": " or "") .. tostring(F.Msg)
								end
							else Msgs[1] = tostring(T.Results) end
							R.Failed[T.Test.ID] = { N = istable(T.Results) and #T.Results or 1, First = Msgs }
						end
					end
				else R.Error = tostring(Results) end
				Out[#Out + 1] = R
			end
		end
		file.CreateDir("pb_live")
		file.Write("pb_live/autotest.json", util.TableToJSON(Out, true))
		MsgN("[PB-live] autotest written")
		return
	end
	if Args[1] == "ents" then
		-- Everything spawned after map load (not map entities), grouped by prop-protection owner and PB tag.
		local G = {}
		for _, E in ipairs(ents.GetAll()) do
			if E:MapCreationID() == -1 and not E:IsWeapon() and not E:IsPlayer() then
				local O = E.CPPIGetOwner and E:CPPIGetOwner()
				local Key = (IsValid(O) and O:IsPlayer() and ("player " .. O:Nick()) or tostring(O)) .. (E.PB_Unit and " [PB unit]" or (E.PB_Squad and " [PB soldier]" or ""))
				local R = G[Key] or { N = 0, Seats = 0, Crews = 0, Baseplates = 0, Controllers = 0, Classes = {} }
				G[Key] = R
				R.N = R.N + 1
				local C = E:GetClass()
				if E:IsVehicle() then R.Seats = R.Seats + 1 end
				if C == "acf_crew" then R.Crews = R.Crews + 1 end
				if C == "acf_baseplate" then R.Baseplates = R.Baseplates + 1 end
				if C == "acf_controller" then R.Controllers = R.Controllers + 1 end
				R.Classes[C] = (R.Classes[C] or 0) + 1
			end
		end
		for _, R in pairs(G) do
			local L2 = {}
			for C, N in pairs(R.Classes) do L2[#L2 + 1] = C .. "=" .. N end
			table.sort(L2)
			R.Classes = table.concat(L2, " ", 1, math.min(#L2, 12))
		end
		file.CreateDir("pb_live")
		file.Write("pb_live/ents.json", util.TableToJSON(G, true))
		return
	end
	if Args[1] == "clinfo" then -- what the clients report back (userinfo convars), to check the client command path
		local Out = {}
		for _, P in ipairs(player.GetHumans()) do Out[P:Nick()] = { pb_hud_units = P:GetInfoNum("pb_hud_units", -1), pb_hud = P:GetInfoNum("pb_hud", -1) } end
		file.CreateDir("pb_live")
		file.Write("pb_live/clinfo.json", util.TableToJSON(Out, true))
		return
	end
	if Args[1] == "owners" then
		file.CreateDir("pb_live")
		file.Write("pb_live/owners.json", util.TableToJSON(Owners(), true))
		MsgN("[PB-live] owners written: data/pb_live/owners.json")
		return
	end
	L.Write(Args[1] == "seats")
	MsgN("[PB-live] report written: data/pb_live/report.json" .. (Args[1] == "seats" and " (with seat hooks)" or ""))
end, nil, "Live testing: write data/pb_live/report.json, or a probe: seats, prof, alloc, hitches, gc, gcspy, calib, war, ... (docs/LIVE.md).")

-- File command channel (tools/live.py): `gmod.exe -hijack` does not reach every client (a Steam-launched 64-bit game
-- ignored it), so live.py also writes commands to data/pb_live/cmd.txt. Only PB's own commands and console logging run.
local ALLOWED = { "^pb_", "^con_logfile$" } -- pb_live_cl_prof is a client command: in singleplayer the console is shared
timer.Create("PB_LiveCmd", 2, 0, function()
	local T = file.Read("pb_live/cmd.txt", "DATA")
	if not T or T == "" then return end
	file.Write("pb_live/cmd.txt", "")
	for Line in T:gmatch("[^\r\n]+") do
		-- "cl <pb command>" runs a PB client command on every human client (client profiling, HUD checks).
		local ClCmd = Line:match("^%s*cl%s+(pb_.*)$")
		local Cmd = not ClCmd and Line:match("^%s*(%S+)")
		if ClCmd then
			for _, P in ipairs(player.GetHumans()) do P:ConCommand(ClCmd) end
			MsgN("[PB-live] sent to clients: " .. ClCmd)
		end
		local Ok = false
		for _, P in ipairs(ALLOWED) do if Cmd and Cmd:find(P) then Ok = true end end
		if Ok then
			game.ConsoleCommand(Line .. "\n")
			MsgN("[PB-live] ran: " .. Line)
		elseif not ClCmd then
			MsgN("[PB-live] refused (not a PB command): " .. Line)
		end
	end
end)

-- Player paste watch (owner: "my AdvDupe2 tank comes out unlinked / cannot be entered"): when a player's AdvDupe2 paste
-- finishes, record its size and run ACF's autotester 3 s later; any player part removed within 2 minutes of spawning is
-- logged with whoever called Remove(). Results go into data/pb_live/pastes.json (newest first).
L.Pastes = L.Pastes or {}
local function SavePastes()
	file.CreateDir("pb_live")
	file.Write("pb_live/pastes.json", util.TableToJSON(L.Pastes, true))
end
hook.Add("AdvDupe_FinishPasting", "PB_LivePasteWatch", function(Data)
	if not CV:GetBool() then return end
	local Info = Data and Data[1]
	local Ply = Info and Info.Player
	local Created = Info and Info.CreatedEntities
	if not (IsValid(Ply) and type(Created) == "table") then return end
	local Rec = { Player = Ply:Nick(), At = math.floor(CurTime()), Parts = 0, Baseplates = {}, Removed = {} }
	for _, E in pairs(Created) do
		if IsValid(E) then
			Rec.Parts = Rec.Parts + 1
			E.PB_LivePaste, E.PB_LiveBorn = Rec, CurTime()
			if E:GetClass() == "acf_baseplate" then Rec.Baseplates[#Rec.Baseplates + 1] = E end
		end
	end
	table.insert(L.Pastes, 1, Rec)
	L.Pastes[6] = nil
	timer.Simple(3, function()
		Rec.Autotest = {}
		for _, BP in ipairs(Rec.Baseplates) do
			if IsValid(BP) and ACF and ACF.RunAllBaseplateAutotests then
				local Ok, Results, Faults = pcall(ACF.RunAllBaseplateAutotests, BP)
				local Sum = { Faults = Ok and Faults or -1, Failed = {} }
				for _, T in ipairs(Ok and Results or {}) do
					if not T.OK then
						local First = istable(T.Results) and T.Results[1]
						Sum.Failed[T.Test.ID] = { N = istable(T.Results) and #T.Results or 1,
							First = First and ((IsValid(First.Ent) and First.Ent:GetClass() .. ": " or "") .. tostring(First.Msg)) or tostring(T.Results) }
					end
				end
				Rec.Autotest[#Rec.Autotest + 1] = Sum
			end
		end
		for I, BP in ipairs(Rec.Baseplates) do Rec.Baseplates[I] = IsValid(BP) and BP:EntIndex() or -1 end
		SavePastes()
	end)
end)
do
	local EMeta = FindMetaTable("Entity")
	local Orig = EMeta.PBLiveOrigRemove or EMeta.Remove
	EMeta.PBLiveOrigRemove = Orig
	EMeta.Remove = function(Self, ...)
		local Rec = Self.PB_LivePaste
		if Rec and CurTime() - (Self.PB_LiveBorn or 0) < 120 and #Rec.Removed < 10 then
			Rec.Removed[#Rec.Removed + 1] = { Class = Self:GetClass(), After = math.floor(CurTime() - Self.PB_LiveBorn),
				By = (debug.traceback("", 2) or ""):gsub("\n", " <"):sub(1, 400) }
			SavePastes()
		end
		return Orig(Self, ...)
	end
end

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
	local Now, Heap = SysTime(), collectgarbage("count")
	local Ms = HLast and (Now - HLast) * 1000 or 0
	local HeapDrop = HHeap and HHeap - Heap or 0 -- a big drop inside one slow tick is the garbage collector's pause
	HLast, HHeap = Now, Heap
	if Ms > HITCH_MS and Ms < 20000 then
		local S = PB.Sched and PB.Sched.Stats or {}
		table.insert(L.Hitches, 1, { Ms = math.floor(Ms), At = math.floor(CurTime()), Created = TC, Removed = TR, AcfDamage = TD,
			Paste = PB.Paste and PB.Paste.Active and true or false, PBms = S.LastMs and math.floor(S.LastMs * 10) / 10 or nil,
			Units = PB.Units and #PB.Units.List or 0, Ents = #ents.GetAll(), HeapMB = math.floor(Heap / 1024), HeapDropMB = math.floor(HeapDrop / 1024) })
		L.Hitches[41] = nil
	end
	TC, TR, TD = 0, 0, 0
end)
