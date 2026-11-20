-- The player-facing war flow: one-click "start a war" (server picks the ground, names and colours), the problem list with
-- fix buttons, the auto-difficulty director, and the welcome notice. Pure decisions live in sv_netcheck.lua (tested);
-- this file does the GMod calls. Every function is safe to call with a bad argument and never throws into the game.

PB.War = PB.War or {}
local War = PB.War
local NC = PB.NetCheck

local Pending = {}   -- [player] = { Args, Until }: a war requested before navigation finished
local PENDING_TIMEOUT = 90

local function Say(Ply, Text, Bad)
	if IsValid(Ply) and PB.NotifyPlayer then PB.NotifyPlayer(Ply, Text, Bad and Color(255, 110, 90) or Color(130, 230, 140)) end
end
War.Say = Say

-- Facts and problems ----------------------------------------------------------------------------------------------

local FactsCache, FactsAt = nil, -1

--- Everything NC.Diagnose needs, gathered once per second at most.
function War.Facts()
	local Now = CurTime()
	if FactsCache and Now - FactsAt < 1 then return FactsCache end
	local Nav = PB.Nav or {}
	local Bases = PB.ActiveBases()
	local Errors = {}
	for _, B in ipairs(Bases) do
		local E = B.PBState and B.PBState.LastError
		if E then Errors[#Errors + 1] = { Base = B:GetFactionName(), Text = E } end
	end
	local Total, Enabled = 0, 0
	for _, E in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		Total = Total + 1
		if E.Enabled and not E.Unsupported then Enabled = Enabled + 1 end
	end
	local Inf = PB.Infantry
	FactsCache = {
		Enabled = PB.CV.Enabled:GetBool(), HasACF = ACF ~= nil, HasPaste = PB.Paste ~= nil or AdvDupe2 ~= nil,
		HasSweps = Inf and Inf.HasSweps and Inf.HasSweps() or false, InfantryOn = PB.CV.Infantry:GetBool(),
		NavReady = Nav.Ready == true, NavSource = Nav.Source, NavBuilding = PB.Sched.JobRunning("nav_build"),
		Bases = #Bases, Zones = #PB.Zones.All(), ZoneCount = PB.CV.ZoneCount:GetInt(),
		LibraryTotal = Total, LibraryEnabled = Enabled, Errors = Errors,
	}
	FactsAt = Now
	return FactsCache
end

function War.Problems(CanEdit)
	local List = NC.Diagnose(War.Facts())
	if PB.Grief then for _, R in ipairs(PB.Grief.Problems()) do List[#List + 1] = R end end
	for _, T in ipairs(PB.Sched.Tripped and PB.Sched.Tripped(CurTime()) or {}) do
		List[#List + 1] = { Id = "tripped_" .. T.Name, Sev = 2, Text = string.format(
			"PB's \"%s\" keeps failing, so it is switched off for %d s and then retried by itself. The server console has the error.", T.Name, math.ceil(T.Left)) }
	end
	if CanEdit then return List end
	-- Players who cannot press the fixes still see what is wrong, with a pointer to an admin instead of a button.
	local Out = {}
	for _, P in ipairs(List) do
		if P.Admin then
			Out[#Out + 1] = { Id = P.Id, Sev = P.Sev, Text = P.Text .. " Ask an admin to fix it.", AskAdmin = true } -- the client may translate both parts
		else
			Out[#Out + 1] = P
		end
	end
	return Out
end

-- Placement ----------------------------------------------------------------------------------------------------------

local DownTrace = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local HullTrace = { mask = MASK_SOLID, mins = Vector(-70, -70, 4), maxs = Vector(70, 70, 120), output = {} }

--- Flat, dry, clear ground at (or just under/over) Pos. Returns the ground position or nil.
local function Ground(Pos)
	DownTrace.start, DownTrace.endpos = Pos + Vector(0, 0, 160), Pos - Vector(0, 0, 400)
	local R = util.TraceLine(DownTrace)
	if not R.Hit or R.HitSky or R.StartSolid or R.HitNormal.z < 0.9 then return end
	local G = R.HitPos
	if bit.band(util.PointContents(G + Vector(0, 0, 24)), CONTENTS_WATER) ~= 0 then return end
	HullTrace.start, HullTrace.endpos = G, G
	local H = util.TraceHull(HullTrace)
	if H.StartSolid or H.Hit then return end
	return G
end

-- Open sky above a point: the war belongs on the surface. A generated navmesh can cover large areas under or inside the
-- map (gm_desertdriving_2017: the whole war was placed underground on the "largest" piece).
local SkyTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local UpA, UpB = Vector(0, 0, 40), Vector(0, 0, 32768)
local WetP = Vector()
local function Outdoors(P)
	-- Dry ground under open sky: a lake surface is open sky too, and most vehicles drown there.
	WetP:SetUnpacked(P.x, P.y, P.z + 24)
	local Cont = util.PointContents and util.PointContents(WetP) or 0
	if bit.band(Cont, CONTENTS_WATER) ~= 0 or bit.band(Cont, CONTENTS_SOLID) ~= 0 then return false end
	SkyTr.start, SkyTr.endpos = P + UpA, P + UpB
	util.TraceLine(SkyTr)
	local O = SkyTr.output
	-- Only a real skybox hit counts. A trace that hits nothing has left the world: from under the map the void above a
	-- point "hits nothing" too.
	return O.HitSky == true and not O.StartSolid
end
PB.WarOutdoors = Outdoors

local function NavCandidates(Anchor)
	local Nav = PB.Nav
	if not (Nav and Nav.Ready and Nav.Count > 0) then return end
	local Root = Nav.Nearest(Anchor)
	local CompOf = Nav.DryComp or Nav.Comp -- dry pieces: no war split across water
	local Comp = Root and CompOf[Root]
	-- The piece under the crosshair is the war's piece: the player aimed at it, so it is on the surface they can see.
	-- Its open-sky nodes when it has enough of them, else all of its nodes (some maps report no sky to traces). Other
	-- pieces (a generated navmesh can have large ones under or inside the map) are never used for an aimed start.
	if Comp and Nav.Pos[Root]:DistToSqr(Anchor) < 1500 * 1500 then
		local All, Sky = {}, {}
		local Stride = math.max(1, math.floor(Nav.Count / 3000))
		for N = 1, Nav.Count, Stride do
			if CompOf[N] == Comp then
				All[#All + 1] = N
				if Outdoors(Nav.Pos[N]) then Sky[#Sky + 1] = N end
			end
		end
		local Use = #Sky >= math.max(20, #All * 0.2) and Sky or All
		local Cands, Comps = {}, {}
		local Keep = math.max(1, math.floor(#Use / 700))
		for I = 1, #Use, Keep do
			local N = Use[I]
			Cands[#Cands + 1] = Nav.Pos[N]
			Comps[#Cands] = Nav.Comp[N]
		end
		if #Cands > 0 then return Cands, Comps end
	end
	local Stride = math.max(1, math.floor(Nav.Count / 1500))
	-- Sample the graph, counting nodes under open sky per connected piece.
	local Sky, SkyBest, SkyBestN, Outdoor = {}, nil, 0, {}
	for N = 1, Nav.Count, Stride do
		local C = CompOf[N]
		if C and Outdoors(Nav.Pos[N]) then
			Outdoor[#Outdoor + 1] = N
			Sky[C] = (Sky[C] or 0) + 1
			if Sky[C] > SkyBestN then SkyBest, SkyBestN = C, Sky[C] end
		end
	end
	if SkyBestN > 0 then
		-- The player's own piece when it has room under the sky; else the piece with the most open ground.
		if not (Comp and (Sky[Comp] or 0) >= math.min(40, SkyBestN * 0.4)) then Comp = SkyBest end
		local Cands, Comps = {}, {}
		local Keep = math.max(1, math.floor(#Outdoor / 700))
		for I = 1, #Outdoor, Keep do
			local N = Outdoor[I]
			if CompOf[N] == Comp then Cands[#Cands + 1] = Nav.Pos[N] Comps[#Cands] = Nav.Comp[N] end
		end
		return Cands, Comps
	end
	-- No sky anywhere (an indoor map): the largest connected piece, as before.
	local Counts, Best, BestN = {}, nil, 0
	for N = 1, Nav.Count do
		local C = Nav.Comp[N]
		if C then
			Counts[C] = (Counts[C] or 0) + 1
			if Counts[C] > BestN then Best, BestN = C, Counts[C] end
		end
	end
	if not Comp or (Counts[Comp] or 0) < BestN * 0.4 then Comp = Best end
	if not Comp then return end
	local Cands, Comps = {}, {}
	local Stride2 = math.max(1, math.floor(Nav.Count / 700))
	for N = 1, Nav.Count, Stride2 do
		if Nav.Comp[N] == Comp then Cands[#Cands + 1] = Nav.Pos[N] Comps[#Cands] = Comp end
	end
	return Cands, Comps
end

PB.WarNavCandidates = NavCandidates

-- Without navigation yet: rings of ground points around the anchor.
local function RingCandidates(Anchor, Radius)
	local Cands = {}
	for Ring = 1, 4 do
		for A = 0, 359, 15 do
			local R = Radius * Ring / 3
			Cands[#Cands + 1] = Vector(Anchor.x + math.cos(math.rad(A)) * R, Anchor.y + math.sin(math.rad(A)) * R, Anchor.z)
		end
	end
	return Cands
end

-- Hand-placed spawn pairs for known maps (data only; from docs/R7_FINDINGS.md section c, TPG upstream). Never trusted:
-- a preset is used only when every point has a nav node within PRESET_REACH, then the normal ground checks still apply.
PB.MapPresets = PB.MapPresets or {
	gm_emp_arid = { { 13127, -11026 }, { -11004, 12164 } }, gm_emp_bush = { { -11392, -11104 }, { 10060, 11788 } },
	gm_emp_manticore = { { -6670, -3958 }, { 10288, 2047 } }, gm_emp_midbridge = { { 632, -9715 }, { -628, 9755 } },
	gm_emp_palmbay = { { -6577, -8994 }, { 8857, 10746 } }, gm_emp_commandergrad = { { 3216, 12558 }, { -7078, -13608 } },
	gm_bigcity_improved = { { -10163, 11922 }, { 11937, -7932 } },
}
local PRESET_REACH = 2500
local PRESET_MAX_SEP, PRESET_SEP = 10000, 9000
local WAR_POINTS, WAR_INCOME = 600, 1 -- starts with a couple of vehicles and builds slowly: mostly poking, a big push sometimes

local function PresetWants(Cands, Count)
	local P = PB.MapPresets[game.GetMap()]
	if not (P and Count == 2 and Cands and #Cands > 0) then return end
	local Want = {}
	local X1, Y1, X2, Y2 = P[1] and P[1][1], P[1] and P[1][2], P[2] and P[2][1], P[2] and P[2][2]
	if not (NC.Finite(X1) and NC.Finite(Y1) and NC.Finite(X2) and NC.Finite(Y2)) then return end
	-- Presets are whole-map team spawns; PB armies fight best ~9000 u apart. Keep the axis, pull both ends in.
	local D = math.sqrt((X2 - X1) ^ 2 + (Y2 - Y1) ^ 2)
	if D > PRESET_MAX_SEP then
		local Mx, My, K = (X1 + X2) / 2, (Y1 + Y2) / 2, PRESET_SEP / D
		X1, Y1, X2, Y2 = Mx + (X1 - Mx) * K, My + (Y1 - My) * K, Mx + (X2 - Mx) * K, My + (Y2 - My) * K
	end
	local Pts = { { X1, Y1 }, { X2, Y2 } }
	for I = 1, 2 do
		local X, Y = Pts[I][1], Pts[I][2]
		local Near = math.huge
		for _, C in ipairs(Cands) do Near = math.min(Near, (C.x - X) ^ 2 + (C.y - Y) ^ 2) end
		if Near > PRESET_REACH ^ 2 then return end -- map version differs or the point is off the drivable area
		Want[I] = { x = X, y = Y }
	end
	return Want
end

local function BaseAt(Ground, Face, Ply, Cfg)
	local Base = ents.Create("pb_base")
	if not IsValid(Base) then return end
	Base:SetPos(Ground + Vector(0, 0, 2))
	Base:SetAngles(Angle(0, (Face - Ground):Angle().y, 0))
	Base:Spawn()
	Base:Activate()
	if not IsValid(Base) then return end
	if IsValid(Ply) then Base.PBState.OwnerSID = Ply:SteamID64() end
	if Cfg then Base:ApplyConfig(Cfg) end
	return Base
end

local function ScheduleZones()
	local function Try()
		if PB.Nav and PB.Nav.Ready and not PB.Sched.JobRunning("zones_gen") then PB.Zones.AutoGenerate() end
	end
	timer.Simple(2.5, Try)
end

--- Places Count new armies. Add = the war already exists (pick the spot relative to the existing bases).
local function Place(Ply, Count, Add, UseNav)
	local Existing = PB.ActiveBases()
	-- "Here" is where the player is aiming (the crosshair's point on the map); the sky or nothing falls back to their feet.
	local Tr = Ply:GetEyeTrace()
	local Aimed = Tr and Tr.Hit and not Tr.HitSky
	local Here = Aimed and Tr.HitPos or Ply:GetPos()
	local Yaw = Ply:EyeAngles().y
	local Excl = PB.CV.Exclusion:GetFloat()

	local Anchor = Here
	if Add and Existing[1] then Anchor = Existing[1]:GetPos() end
	local Cands, Comps
	if UseNav then Cands, Comps = NavCandidates(Anchor) end
	local Sep
	if Cands and #Cands > 0 then
		Sep = NC.WarSeparation(NC.Extent(Cands))
	else
		Sep = 6000
		Cands, Comps = RingCandidates(Add and Anchor or Here, Sep), nil
	end

	local Want, Center = nil, Here
	local Anchors = {}
	for _, B in ipairs(Existing) do Anchors[#Anchors + 1] = { x = B:GetPos().x, y = B:GetPos().y } end
	if not Add then
		-- A map preset only when the player did not aim anywhere (looking at the sky): an aimed start goes where it points.
		Want = not Aimed and PresetWants(Cands, Count) or nil
		if Want then
			Sep = math.sqrt((Want[1].x - Want[2].x) ^ 2 + (Want[1].y - Want[2].y) ^ 2)
			Center = Vector((Want[1].x + Want[2].x) / 2, (Want[1].y + Want[2].y) / 2, Here.z)
		elseif Count == 2 then
			-- Two armies, the war where the player is aiming: one base either side of the crosshair point, across the line
			-- of sight (the front runs through the point the player picked), as far apart as the area allows.
			Sep = math.min(Sep, PRESET_SEP)
			Want = NC.WantPoints(Here.x, Here.y, Yaw + 90, 2, Sep / 2)
		else
			Want = NC.WantPoints(Here.x, Here.y, Yaw, Count, Sep / 2)
		end
	elseif #Existing == 1 then
		local E = Existing[1]:GetPos()
		local Dx, Dy = Here.x - E.x, Here.y - E.y
		local L = math.sqrt(Dx * Dx + Dy * Dy)
		if L < 500 then Dx, Dy, L = math.cos(math.rad(Yaw)), math.sin(math.rad(Yaw)), 1 end
		Want = { { x = E.x + Dx / L * Sep, y = E.y + Dy / L * Sep } }
		Center = E
	else
		local Cx, Cy = 0, 0
		for _, A in ipairs(Anchors) do Cx, Cy = Cx + A.x, Cy + A.y end
		Cx, Cy = Cx / #Anchors, Cy / #Anchors
		local Ax, Ay = Anchors[2].x - Anchors[1].x, Anchors[2].y - Anchors[1].y
		local L = math.max(1, math.sqrt(Ax * Ax + Ay * Ay))
		local Side = (#Existing % 2 == 0) and 1 or -1
		Want = { { x = Cx - Ay / L * Sep * 0.5 * Side, y = Cy + Ax / L * Sep * 0.5 * Side } }
		Center = Vector(Cx, Cy, Existing[1]:GetPos().z)
	end

	local GroundOf = {}
	local Picked, Relaxed = NC.PickSpots(Cands, Want, {
		Comp = Comps, Existing = Anchors, MinSep = math.max(Sep * 0.55, 1200),
		Valid = function(I) local G = Ground(Cands[I]) if G then GroundOf[I] = G return true end end,
	})
	if #Picked < #Want then return nil, "There is no clear, flat ground big enough for another army near here. Try again from a more open part of the map." end

	local Made = {}
	for _, I in ipairs(Picked) do
		-- A war someone just started should be fighting within a minute: a starting purse and faster income.
		local B = BaseAt(GroundOf[I], Center, Ply, { Income = WAR_INCOME })
		if B then B:SetPoints(math.max(B:GetPoints(), WAR_POINTS)) end
		if not B then
			for _, M in ipairs(Made) do if IsValid(M) then M:Remove() end end
			return nil, "The server could not create a base (entity limit?). Nothing was changed."
		end
		Made[#Made + 1] = B
	end

	-- On a small map the bases are closer than the default safe radius allows: shrink it so zones fit between them.
	local All = PB.ActiveBases()
	for _, B in ipairs(Made) do
		local Nearest = math.huge
		for _, O in ipairs(All) do
			if O ~= B then Nearest = math.min(Nearest, O:GetPos():Distance(B:GetPos())) end
		end
		if Nearest < math.huge then B:SetExclusion(NC.ExclusionFor(Nearest, Excl)) end
	end
	ScheduleZones()
	return Made, nil, Relaxed
end

local function Names(List)
	local T = {}
	for _, B in ipairs(List) do T[#T + 1] = B:GetFactionName() end
	return table.concat(T, " vs ")
end

--- Start (or extend) a war around Ply. Safe to call repeatedly; the caller has already checked permission and rate.
function War.Start(Ply, Args, FromPending)
	if not IsValid(Ply) then return end
	local Add = Args.add == true
	local Have = #PB.ActiveBases()
	local Sides = NC.Int(Args.sides, 2, 4, 2)
	local Need = Add and 1 or math.max(Sides - Have, 0)

	if Have + math.max(Need, 0) > NC.MaxBases then
		return Say(Ply, "That is the most armies this map can hold (" .. NC.MaxBases .. "). Use End war to start over.", true)
	end
	if Need == 0 then
		return Say(Ply, "A war is already running. Press Join to pick a side, or Add another side.", false)
	end

	local NavOk = PB.Nav and PB.Nav.Ready
	if not NavOk and not FromPending then
		Pending[Ply] = { Args = Args, Until = CurTime() + PENDING_TIMEOUT }
		if PB.Nav and not PB.Sched.JobRunning("nav_build") then PB.Nav.Build() end
		return Say(Ply, "Getting the map ready for driving. Your war starts by itself the moment that is done.", false)
	end

	local Made, Err = Place(Ply, Need, Add, NavOk)
	if not Made then return Say(Ply, Err, true) end

	local All = PB.ActiveBases()
	if PB.Notify then PB.Notify("War started: " .. Names(All), Color(255, 220, 90)) end
	Say(Ply, "War started: " .. Names(All) .. ". Nobody shoots you unless you attack them. Open the menu to join a side.", false)
	return Made
end

hook.Add("PB_NavReady", "PB_WarPending", function()
	for Ply, P in pairs(Pending) do
		Pending[Ply] = nil
		if IsValid(Ply) and PB.CanEdit(Ply) then War.Start(Ply, P.Args, true) end
	end
end)

PB.Sched.Every("war_pending", 3, function(Now)
	for Ply, P in pairs(Pending) do
		if not IsValid(Ply) then Pending[Ply] = nil
		elseif Now > P.Until then
			Pending[Ply] = nil
			Say(Ply, "Navigation took too long, so the war starts with simpler placement.", true)
			War.Start(Ply, P.Args, true)
		end
	end
end)

function War.End(Ply)
	local N = 0
	for _, B in ipairs(PB.ActiveBases()) do B:Remove() N = N + 1 end
	PB.Zones.ClearAuto()
	hook.Run("PB_ZonesChanged")
	Say(Ply, N > 0 and ("War ended: " .. N .. " bases and all their units were removed.") or "There was no war to end.", N == 0)
end

concommand.Add("pb_war_start", function(Ply)
	local Host = IsValid(Ply) and Ply or player.GetHumans()[1]
	if not IsValid(Host) or (IsValid(Ply) and not (Ply:IsListenServerHost() or PB.CanEdit(Ply))) then return end
	War.Start(Host, { sides = 2 })
end, nil, "Start a war where the (host) player is aiming, same as the menu's Start a war here.")

concommand.Add("pb_war_end", function(Ply)
	if IsValid(Ply) and not (Ply:IsListenServerHost() or PB.CanEdit(Ply)) then return end
	War.End(Ply)
end, nil, "End the current war: every PB base, its units and the auto zones are removed.")

--- The side that needs a hand most: fewest vehicles, then least supply.
function War.WeakestBase()
	local Best, BestScore
	for _, B in ipairs(PB.ActiveBases()) do
		local Score = B:GetUnitCount() * 100 + B:GetPoints() / 10 + B:GetZonesHeld() * 50
		if not Best or Score < BestScore then Best, BestScore = B, Score end
	end
	return Best
end

-- Fixes (what the buttons in the problem list run). Server-side ids; the client only names one. ------------------------

local Fixes = {}
War.Fixes = Fixes

Fixes.resume = function() RunConsoleCommand("pb_enabled", "1") return true, "PB resumed." end
Fixes.veh_reseed = function() PB.Vehicles.SeedBundled() return true, "Reloaded ACF's bundled vehicles." end
Fixes.nav_rebuild = function() PB.Nav.Build(true) return true, "Building navigation now." end
Fixes.zone_regen = function()
	local Ok, Err = PB.Zones.AutoGenerate()
	if Ok then return true, "Creating capture zones..." end
	return false, "Zones cannot be made yet: " .. NC.Humanize(Err)
end
Fixes.add_enemy = function(Ply) War.Start(Ply, { add = true }) return true end
Fixes.grief_clear = function() local N = PB.Grief and PB.Grief.Clear() or 0 return true, "Removed " .. N .. " prop" .. (N == 1 and "" or "s") .. " from the bases' spawn areas." end
Fixes.retry = function()
	for _, E in pairs(PB.Vehicles.Library) do E.Error = nil end
	for _, B in ipairs(PB.ActiveBases()) do
		if B.PBState then B.PBState.LastError, B.PBState.BackoffUntil = nil, nil end
		if PB.Commander then PB.Commander.Replan(B) end
	end
	FactsAt = -1
	return true, "Trying again."
end
-- nav_generate is the engine's own command: it freezes the server for minutes, so it only runs when the admin is alone.
Fixes.nav_generate = function(Ply)
	if #player.GetHumans() > 1 then
		return false, "Other players are connected and generating a navmesh freezes the server for minutes. Do it when you are alone."
	end
	RunConsoleCommand("nav_generate")
	return true, "Navmesh generation started; the server may freeze for a few minutes. When the console says it is done, press Build navigation. If nothing happens the server console needs sv_cheats 1 for this command (PB never changes that for you)."
end

--- Runs the fix of a problem that exists right now. The client only sends a problem id; it can never pick an arbitrary function.
function War.RunFix(Ply, Id)
	if type(Id) ~= "string" then return end
	FactsAt = -1
	for _, P in ipairs(War.Problems(true)) do -- the full list, as an editor sees it (the command is admin-only)
		if P.Id == Id and P.Fix and Fixes[P.Fix] then
			local Ok, Done, Msg = pcall(Fixes[P.Fix], Ply)
			if not Ok then
				ErrorNoHalt("[PB] fix " .. P.Fix .. ": " .. tostring(Done) .. "\n")
				return Say(Ply, "That fix did not work. The server console has the details.", true)
			end
			if Msg then Say(Ply, Msg, not Done) end
			FactsAt = -1
			return
		end
	end
	Say(Ply, "That problem is already gone.", false)
end

-- Problem announcements to admins (once per problem) --------------------------------------------------------------------

local Announced = {}

PB.Sched.Every("war_problems", 5, function()
	if #player.GetHumans() == 0 then return end
	local Now = {}
	for _, P in ipairs(NC.Diagnose(War.Facts())) do
		if P.Sev >= 2 then
			Now[P.Id] = true
			if not Announced[P.Id] then
				Announced[P.Id] = true
				if PB.Notify then PB.Notify(P.Text .. " (open the PB menu: !pb)", Color(255, 170, 70), true) end
			end
		end
	end
	for Id in pairs(Announced) do if not Now[Id] then Announced[Id] = nil end end
end)

-- Auto difficulty --------------------------------------------------------------------------------------------------------

PB.Sched.Every("war_director", 30, function(Now)
	local Bases = PB.ActiveBases()
	if #Bases < 2 then return end
	local Total = #PB.Zones.All()
	for _, B in ipairs(Bases) do
		local S = B.PBState
		if S and S.AutoDiff ~= false and B:GetBaseActive() and S.Stats then
			S.Dir = S.Dir or { K0 = S.Stats.Kills, L0 = S.Stats.Lost }
			local D = S.Dir
			local Lead = NC.Lead(S.Stats.Kills - D.K0, S.Stats.Lost - D.L0, B:GetZonesHeld(), Total, #Bases)
			local Cur = B:GetDifficulty()
			local New = NC.AdaptDifficulty(D, Cur, Lead, Now)
			if New ~= Cur then
				B:SetDifficulty(New)
				D.K0, D.L0 = S.Stats.Kills, S.Stats.Lost
				S.DiffNote = (New > Cur) and "sharpened to keep the war close" or "eased to keep the war close"
				print(string.format("[PB] auto difficulty: %s %d -> %d (lead %.2f)", B:GetFactionName(), Cur, New, Lead))
			end
		end
	end
end)

-- Welcome ------------------------------------------------------------------------------------------------------------------

hook.Add("PlayerInitialSpawn", "PB_Welcome", function(Ply)
	timer.Simple(12, function()
		if not IsValid(Ply) or #PB.ActiveBases() < 2 then return end
		local Stance = PB.CV.PlayersHostile:GetBool() and "Their units treat everyone without a side as an enemy."
			or "Their units ignore you until you attack them."
		PB.NotifyPlayer(Ply, "A war is running on this map. " .. Stance .. " Say !pb to pick a side or just watch.", Color(255, 220, 90))
	end)
end)
