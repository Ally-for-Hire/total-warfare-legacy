-- Pure helpers for the menu protocol and the player-facing side: input validation, rate limiting, placement scoring,
-- plain-language error text, problem diagnosis, auto-difficulty and kill-feed merging.
-- No engine calls here (only Lua), so every function is covered by tests/run_tests.lua. sv_net.lua and sv_war.lua
-- do the GMod work and call into this file; nothing a client sends is used before it passes through here.

PB = PB or {}
PB.NetCheck = PB.NetCheck or {}
local NC = PB.NetCheck

local type, floor, min, max, huge = type, math.floor, math.min, math.max, math.huge
local byte, sub, lower, find, gsub, format = string.byte, string.sub, string.lower, string.find, string.gsub, string.format

NC.MaxBases = 8               -- palette size of pb_base; also the cap on armies per map
NC.MaxCmdBytes = 8192         -- compressed command payload
NC.MaxCmdBits = (8192 + 64) * 8
NC.MaxJsonBytes = 32768       -- decompressed command payload
NC.MaxEntIndex = 8192

-- Scalars -----------------------------------------------------------------------------------------------------

function NC.Finite(N) return type(N) == "number" and N == N and N > -huge and N < huge end

--- A finite number clamped to Lo..Hi, or Def (default nil) when the value is not a finite number.
function NC.Num(V, Lo, Hi, Def)
	if not NC.Finite(V) then return Def end
	return min(max(V, Lo), Hi)
end

function NC.Int(V, Lo, Hi, Def)
	if not NC.Finite(V) then return Def end
	return floor(min(max(V, Lo), Hi) + 0.5)
end

--- A printable string of at most Max bytes (control characters removed, UTF-8 never cut mid-character), or nil.
function NC.Str(V, Max)
	if type(V) ~= "string" then return nil end
	local S = gsub(V, "[%c\127]", "")
	S = gsub(S, "^%s+", "")
	S = gsub(S, "%s+$", "")
	if #S > Max then
		S = sub(S, 1, Max)
		for Back = 0, 3 do -- drop an incomplete trailing multi-byte sequence
			local P = #S - Back
			if P < 1 then break end
			local B = byte(S, P)
			if B >= 0xC0 then
				local Need = B >= 0xF0 and 4 or (B >= 0xE0 and 3 or 2)
				if #S - P + 1 < Need then S = sub(S, 1, P - 1) end
				break
			elseif B < 0x80 then break end
		end
	end
	return S
end

--- A usable entity index (1..MaxEntIndex) from untrusted input, or nil.
function NC.EntIndex(V)
	if not NC.Finite(V) or V ~= floor(V) or V < 1 or V > NC.MaxEntIndex then return nil end
	return V
end

--- True when a decoded table is small enough to trust with: depth, node count and string length bounded.
function NC.Bounded(T, MaxDepth, MaxNodes, MaxStr)
	local Nodes = 0
	local function Walk(V, Depth)
		Nodes = Nodes + 1
		if Nodes > MaxNodes then return false end
		local Ty = type(V)
		if Ty == "string" then return #V <= (MaxStr or 512) end
		if Ty == "number" then return V == V end
		if Ty == "boolean" then return true end
		if Ty ~= "table" or Depth >= MaxDepth then return false end
		for K, X in pairs(V) do
			local KT = type(K)
			if KT ~= "string" and KT ~= "number" then return false end
			if KT == "string" and #K > 64 then return false end
			if not Walk(X, Depth + 1) then return false end
		end
		return true
	end
	return Walk(T, 0)
end

-- Rate limiting -----------------------------------------------------------------------------------------------

local Gate = {}
Gate.__index = Gate

--- Token bucket per key plus a per-command cooldown. PerSec/Burst bound the whole command stream of one player.
function NC.NewGate(PerSec, Burst)
	return setmetatable({ Rate = PerSec, Burst = Burst, B = {}, Last = {} }, Gate)
end

function Gate:Allow(Key, Cmd, Cost, Cooldown, Now)
	local E = self.B[Key]
	if not E then E = { Tokens = self.Burst, T = Now } self.B[Key] = E end
	E.Tokens = min(self.Burst, E.Tokens + max(0, Now - E.T) * self.Rate)
	E.T = Now
	if E.Tokens < Cost then return false, "rate" end
	local L = self.Last[Key]
	if not L then L = {} self.Last[Key] = L end
	if Cooldown and Cooldown > 0 then
		local Prev = L[Cmd]
		if Prev and Now >= Prev and Now - Prev < Cooldown then return false, "cooldown", Cooldown - (Now - Prev) end
		L[Cmd] = Now
	end
	E.Tokens = E.Tokens - Cost
	return true
end

function Gate:Forget(Key) self.B[Key], self.Last[Key] = nil, nil end

--- Every client command: who may send it, what it costs, how often. sv_net.lua refuses anything not listed here
--- (tests/run_tests.lua checks that every Commands.<name> in sv_net.lua has a row).
--  Public = any player; otherwise PB.CanEdit. Cost = tokens; Cool = seconds between two uses by one player.
NC.CmdSpec = {
	sub = { Public = true, Cost = 1 }, base_join = { Public = true, Cost = 2, Cool = 0.5 },
	base_spawn = { Cost = 3, Cool = 1 }, base_update = { Cost = 2 }, base_remove = { Cost = 3, Cool = 0.5 },
	base_clear_units = { Cost = 3, Cool = 1 }, base_goto = { Cost = 2, Cool = 1 },
	war_start = { Cost = 8, Cool = 4 }, war_end = { Cost = 6, Cool = 4 }, fix = { Cost = 5, Cool = 2 },
	veh_reseed = { Cost = 6, Cool = 10 }, veh_files = { Cost = 4, Cool = 2 }, veh_add = { Cost = 4, Cool = 1 },
	veh_update = { Cost = 2 }, veh_remove = { Cost = 2, Cool = 0.5 }, veh_test = { Cost = 8, Cool = 5 },
	zone_add = { Cost = 3, Cool = 0.5 }, zone_remove = { Cost = 2, Cool = 0.3 }, zone_update = { Cost = 2 },
	zone_regen = { Cost = 6, Cool = 5 }, zone_clear_auto = { Cost = 4, Cool = 2 },
	nav_rebuild = { Cost = 8, Cool = 10 }, cvar = { Cost = 2 }, save = { Cost = 3, Cool = 2 },
}

-- Config and cvar sanitising ------------------------------------------------------------------------------------

--- Whitelist and clamp a base configuration sent by a client. Unknown keys are dropped; the base ID is never accepted.
function NC.CleanConfig(Cfg, IsInfantryKind)
	if type(Cfg) ~= "table" then return nil end
	local Out = {}
	local Name = NC.Str(Cfg.Name, 32)
	if Name and Name ~= "" then Out.Name = Name end
	if type(Cfg.Color) == "table" then
		local C = Cfg.Color
		Out.Color = {
			x = NC.Num(C.x or C[1], 0, 1, 1), y = NC.Num(C.y or C[2], 0, 1, 1), z = NC.Num(C.z or C[3], 0, 1, 1),
		}
	end
	Out.Alliance = NC.Int(Cfg.Alliance, 0, 99)
	Out.Difficulty = NC.Int(Cfg.Difficulty, 1, 4)
	Out.MaxUnits = NC.Int(Cfg.MaxUnits, 0, 32)
	Out.Exclusion = NC.Num(Cfg.Exclusion, 300, 20000)
	Out.Income = NC.Num(Cfg.Income, 0, 10)
	if type(Cfg.Active) == "boolean" then Out.Active = Cfg.Active end
	if type(Cfg.Persistent) == "boolean" then Out.Persistent = Cfg.Persistent end
	if type(Cfg.AutoDiff) == "boolean" then Out.AutoDiff = Cfg.AutoDiff end
	if type(Cfg.Infantry) == "string" and (Cfg.Infantry == "" or (IsInfantryKind and IsInfantryKind(Cfg.Infantry))) then Out.Infantry = Cfg.Infantry end
	if type(Cfg.Roster) == "table" then
		local R = {}
		for I = 1, min(#Cfg.Roster, 64) do
			local Raw = Cfg.Roster[I]
			local ID = type(Raw) == "string" and #Raw <= 160 and NC.Str(Raw, 160)
			if ID and ID ~= "" then R[#R + 1] = ID end
		end
		Out.Roster = R
	end
	return Out
end

--- Strings the nav_source convar may take; every other string convar is refused.
NC.StringCvars = { nav_source = { auto = true, navmesh = true, ain = true, grid = true } }

--- The value to hand to RunConsoleCommand for pb_<Name>, or nil when the input is not acceptable.
--- Cv needs :GetDefault() (string) and optional :GetMin() / :GetMax().
function NC.CvarValue(Name, Cv, Raw)
	if type(Name) ~= "string" or not Cv then return nil end
	local Allowed = NC.StringCvars[Name]
	if Allowed then
		if type(Raw) == "string" and Allowed[Raw] then return Raw end
		return nil
	end
	if Raw == true then Raw = 1 elseif Raw == false then Raw = 0 end
	if type(Raw) == "string" then Raw = tonumber(Raw) end
	if not NC.Finite(Raw) then return nil end
	local Lo, Hi = Cv.GetMin and Cv:GetMin(), Cv.GetMax and Cv:GetMax()
	if Lo then Raw = max(Raw, Lo) end
	if Hi then Raw = min(Raw, Hi) end
	return format("%.4g", Raw)
end

-- Placement -----------------------------------------------------------------------------------------------------

--- N points evenly around Center, starting at YawDeg, at Radius: where each army would ideally stand.
function NC.WantPoints(Cx, Cy, YawDeg, N, Radius)
	local Out = {}
	for I = 0, N - 1 do
		local A = math.rad(YawDeg + I * 360 / N)
		Out[#Out + 1] = { x = Cx + math.cos(A) * Radius, y = Cy + math.sin(A) * Radius }
	end
	return Out
end

--- Distance wanted between two opposing bases, from the size of the playable area (units).
function NC.WarSeparation(Extent)
	return min(max(Extent * 0.5, 3500), 8000, max(Extent * 0.85, 1500))
end

--- Safe-zone radius for bases that end up Dist apart: the default, shrunk on small maps so zones still fit between.
function NC.ExclusionFor(Dist, Default)
	return min(Default, max(600, Dist * 0.3))
end

--- Longest side of the area covered by Cands (array of tables with x,y).
function NC.Extent(Cands)
	local X0, X1, Y0, Y1 = huge, -huge, huge, -huge
	for I = 1, #Cands do
		local C = Cands[I]
		if C.x < X0 then X0 = C.x end
		if C.x > X1 then X1 = C.x end
		if C.y < Y0 then Y0 = C.y end
		if C.y > Y1 then Y1 = C.y end
	end
	if X1 < X0 then return 0 end
	return max(X1 - X0, Y1 - Y0)
end

--- Choose one candidate for each wanted point: the nearest one that keeps MinSep from everything already placed,
--- shares a connected component with the first pick, and passes Opts.Valid(index) (ground/clearance checks).
--- Opts: Comp (array parallel to Cands), Existing (array of {x,y}), MinSep, Valid, MaxChecks.
--- Returns an array of candidate indices (shorter than Want when the map has no room) and whether MinSep had to relax.
function NC.PickSpots(Cands, Want, Opts)
	Opts = Opts or {}
	local Picked, Anchors, Relaxed = {}, {}, false
	for _, E in ipairs(Opts.Existing or {}) do Anchors[#Anchors + 1] = E end
	local Comp, Valid, MaxChecks = Opts.Comp, Opts.Valid, Opts.MaxChecks or 60
	local MinSep = Opts.MinSep or 0
	local Taken, WantComp = {}, nil

	for _, W in ipairs(Want) do
		local Order = {}
		for I = 1, #Cands do
			if not Taken[I] and (not WantComp or not Comp or Comp[I] == WantComp) then
				local C = Cands[I]
				Order[#Order + 1] = { I, (C.x - W.x) ^ 2 + (C.y - W.y) ^ 2 }
			end
		end
		table.sort(Order, function(A, B) if A[2] ~= B[2] then return A[2] < B[2] end return A[1] < B[1] end)

		local Found
		for Pass = 1, 2 do
			local Sep = Pass == 1 and MinSep or MinSep * 0.5
			local Checks = 0
			for K = 1, #Order do
				local I = Order[K][1]
				local C = Cands[I]
				local Ok = true
				for A = 1, #Anchors do
					local An = Anchors[A]
					if (C.x - An.x) ^ 2 + (C.y - An.y) ^ 2 < Sep * Sep then Ok = false break end
				end
				if Ok then
					Checks = Checks + 1
					if Checks > MaxChecks then break end
					if not Valid or Valid(I) then Found = I break end
				end
			end
			if Found then if Pass == 2 then Relaxed = true end break end
		end
		if not Found then break end
		Picked[#Picked + 1] = Found
		Taken[Found] = true
		Anchors[#Anchors + 1] = Cands[Found]
		if Comp then WantComp = Comp[Found] end
	end
	return Picked, Relaxed
end

-- Auto difficulty ---------------------------------------------------------------------------------------------------

--- How far ahead a side is, -1 (losing badly) .. 1 (crushing): kill balance and its share of the zones against an even split.
function NC.Lead(Kills, Lost, Held, TotalZones, Sides)
	local Fights = Kills + Lost
	local KD = (Kills - Lost) / max(Fights, 10)
	local ZD = 0
	if TotalZones > 0 and Sides > 0 then ZD = (Held / TotalZones - 1 / Sides) * 2 end
	return min(max(0.5 * KD + 0.5 * ZD, -1), 1)
end

--- Keeps a war close: a side that stays far ahead gets a notch easier, one that stays far behind a notch harder.
--- State is the per-base table the caller keeps (Up, Dn, Changed). Needs two readings in a row and a cooldown, so it
--- cannot oscillate; difficulty stays within 2 (Regular) .. 4 (Ace).
function NC.AdaptDifficulty(State, Cur, Lead, Now)
	State.Up, State.Dn = State.Up or 0, State.Dn or 0
	if Lead > 0.35 then State.Up, State.Dn = State.Up + 1, 0
	elseif Lead < -0.35 then State.Dn, State.Up = State.Dn + 1, 0
	else State.Up, State.Dn = 0, 0 end
	if State.Changed and Now - State.Changed < 90 then return Cur end
	local New = Cur
	if State.Up >= 2 then New = max(Cur - 1, 2)
	elseif State.Dn >= 2 then New = min(Cur + 1, 4) end
	if New ~= Cur then State.Changed, State.Up, State.Dn = Now, 0, 0 end
	return New
end

-- Plain-language text -----------------------------------------------------------------------------------------------

local ErrorText = {
	{ "advanced duplicator 2 is not installed", "Advanced Duplicator 2 is not installed on this server, so PB cannot build vehicles yet. Install it from the Steam Workshop (ID 773402917) and change the map." },
	{ "no baseplate", "A vehicle's driving controller is not attached to its baseplate, so that vehicle cannot move. PB skipped it." },
	{ "no acf all-in-one controller", "That dupe has no ACF All-In-One controller, so PB cannot drive it. Pick a dupe that has one." },
	{ "no controller", "A vehicle was built but has no ACF All-In-One controller, so PB cannot drive it." },
	{ "file not found", "That file is no longer on the server." },
	{ "bad path", "That file path is not allowed." },
	{ "cannot read", "PB could not read that dupe file." },
	{ "decode failed", "PB could not read that dupe: it may be damaged or saved by an old Advanced Duplicator version." },
	{ "unsupported advdupe2 revision", "That dupe was saved by an old Advanced Duplicator version. Re-save it with the current one." },
	{ "not an advdupe2 file", "That is not an Advanced Duplicator 2 file." },
	{ "no spawn", "There was no clear ground to build on. Move the base to open ground." },
	{ "nav not ready", "The map is still being prepared for driving. Try again in a few seconds." },
}

--- Turn a raw server error into a sentence a player can act on. Unknown errors are passed through, shortened.
function NC.Humanize(Err)
	if Err == nil then return "" end
	local S = type(Err) == "string" and Err or tostring(Err)
	local L = lower(S)
	for _, Row in ipairs(ErrorText) do
		if find(L, Row[1], 1, true) then return Row[2] end
	end
	S = NC.Str(S, 160) or ""
	return "Something went wrong: " .. S
end

local ORDER_VERB = { capture = "Capturing", defend = "Defending", attack = "Attacking", retreat = "Retreating", hold = "Holding", assault = "Assaulting", flank = "Flanking", escort = "Escorting" }

--- Short label of what a unit is doing right now ("Capturing Bravo").
function NC.OrderText(Type, ZoneName)
	if type(Type) ~= "string" or Type == "" then return "Idle" end
	local Verb = ORDER_VERB[Type]
	if not Verb then
		local W = NC.Str(Type, 12) or ""
		Verb = W == "" and "Moving" or (string.upper(sub(W, 1, 1)) .. sub(W, 2))
	end
	if type(ZoneName) == "string" and ZoneName ~= "" and Type ~= "retreat" and Type ~= "hold" then
		return Verb .. " " .. (NC.Str(ZoneName, 16) or "")
	end
	return Verb
end

-- Problems with a fix button ------------------------------------------------------------------------------------------

local SWEP_LINK = "https://github.com/ACF-Team/ACF-3-SWEPs"
local AD2_LINK = "https://steamcommunity.com/sharedfiles/filedetails/?id=773402917"
local ACF_LINK = "https://github.com/ACF-Team/ACF-3"

--- What is wrong, in order of importance. Facts is a plain table (see War.Facts in sv_war.lua).
--- Each problem: Id, Sev (3 blocks the war, 2 hurts it, 1 is information), Text, and optionally Fix (server fix id),
--- FixLabel, Admin (the fix needs admin rights), Link + LinkLabel (the client copies the link).
function NC.Diagnose(F)
	local P = {}
	local function Add(Row) P[#P + 1] = Row end

	if F.Enabled == false then
		Add({ Id = "paused", Sev = 3, Text = "PB is paused, so nothing is being built or fought.", Fix = "resume", FixLabel = "Resume", Admin = true })
	end
	if not F.HasACF then
		Add({ Id = "no_acf", Sev = 3, Text = "ACF-3 is not installed on this server. PB needs it for every vehicle and gun.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	end
	if F.HasACF and not F.HasPaste then
		Add({ Id = "no_paste", Sev = 3, Text = "Advanced Duplicator 2 is not installed, so PB cannot build vehicles yet. Install it from the Steam Workshop (ID 773402917) and change the map.", Link = AD2_LINK, LinkLabel = "Copy Workshop link" })
	end
	if F.HasACF and (F.LibraryEnabled or 0) == 0 then
		Add({ Id = "no_vehicles", Sev = 3, Text = "No vehicles are available to build. ACF's bundled vehicles were not found or are all switched off.", Fix = "veh_reseed", FixLabel = "Reload ACF's vehicles", Admin = true })
	end
	if F.NavBuilding then
		Add({ Id = "nav_building", Sev = 1, Text = "Preparing the map so vehicles can drive on it. This takes a few seconds." })
	elseif F.NavReady and F.NavSource == "grid" then
		Add({ Id = "nav_grid", Sev = 1, Text = "This map has no navigation mesh, so PB built its own driving grid. That works; a real navmesh is a little smarter around buildings.",
			Fix = "nav_generate", FixLabel = "Generate a navmesh (takes minutes)", Admin = true })
	elseif not F.NavReady and not F.NavBuilding then
		Add({ Id = "nav_missing", Sev = 2, Text = "Navigation is not ready, so vehicles cannot plan routes.", Fix = "nav_rebuild", FixLabel = "Build it now", Admin = true })
	end
	if F.InfantryOn and F.HasACF and not F.HasSweps then
		Add({ Id = "no_sweps", Sev = 1, Text = "The ACF weapon pack is not installed, so infantry use the built-in HL2 RPG fallback. Rockets still hurt armour; the pack gives them proper ACF launchers.",
			Link = SWEP_LINK, LinkLabel = "Copy SWEP pack link" })
	end
	if (F.Bases or 0) == 1 then
		Add({ Id = "one_base", Sev = 2, Text = "Only one army exists, so nothing will fight.", Fix = "add_enemy", FixLabel = "Add an enemy army", Admin = true })
	end
	if (F.Bases or 0) >= 1 and F.NavReady and (F.Zones or 0) == 0 and (F.ZoneCount or 0) > 0 then
		Add({ Id = "no_zones", Sev = 2, Text = "There is nothing to capture yet.", Fix = "zone_regen", FixLabel = "Create capture zones", Admin = true })
	end
	for I, E in ipairs(F.Errors or {}) do
		if I > 3 then break end
		Add({ Id = "spawn_" .. I, Sev = 2, Text = (E.Base or "A base") .. " could not build a vehicle. " .. NC.Humanize(E.Text),
			Fix = "retry", FixLabel = "Try again", Admin = true })
	end
	table.sort(P, function(A, B) if A.Sev ~= B.Sev then return A.Sev > B.Sev end return A.Id < B.Id end)
	return P
end

-- Kill feed -----------------------------------------------------------------------------------------------------------

--- Add Entry to a pending list, merging with an identical earlier entry (same victim and killer kinds, bases, roles,
--- names) so a firefight of thirty soldiers is one line with a count. Bounded to MaxEntries; returns false when dropped.
function NC.FeedAdd(List, Entry, MaxEntries)
	for I = 1, #List do
		local E = List[I]
		if E.VK == Entry.VK and E.VB == Entry.VB and E.VR == Entry.VR and E.KK == Entry.KK and E.KB == Entry.KB
			and E.KR == Entry.KR and E.VN == Entry.VN and E.KN == Entry.KN then
			E.N = min(E.N + (Entry.N or 1), 31)
			return true
		end
	end
	if #List >= MaxEntries then return false end
	List[#List + 1] = { VK = Entry.VK, VB = Entry.VB, VR = Entry.VR, KK = Entry.KK, KB = Entry.KB, KR = Entry.KR,
		VN = Entry.VN, KN = Entry.KN, N = min(Entry.N or 1, 31) }
	return true
end
