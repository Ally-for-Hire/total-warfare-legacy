-- The player-facing war flow: one-click "start a war" (server picks the ground, names and colours), the problem list with
-- fix buttons, the auto-difficulty director, and the welcome notice. Pure decisions live in sv_netcheck.lua (tested);
-- this file does the GMod calls. Every function is safe to call with a bad argument and never throws into the game.

PB.War = PB.War or {}
local War = PB.War
local NC = PB.NetCheck

local Pending = {}   -- [player] = { Args, Until }: a war requested before navigation finished
local PENDING_TIMEOUT = 90

local function Say(ply, text, bad)
	if IsValid(ply) and PB.NotifyPlayer then PB.NotifyPlayer(ply, text, bad and Color(255, 110, 90) or Color(130, 230, 140)) end
end
War.Say = Say

-- Facts and problems ----------------------------------------------------------------------------------------------

local FactsCache, FactsAt = nil, -1

--- Everything NC.Diagnose needs, gathered once per second at most.
function War.Facts()
	local now = CurTime()
	if FactsCache and now - FactsAt < 1 then return FactsCache end
	local nav = PB.Nav or {}
	local bases = PB.ActiveBases()
	local errors = {}
	for _, b in ipairs(bases) do
		local e = b.PBState and b.PBState.LastError
		if e then errors[#errors + 1] = { Base = b:GetFactionName(), Text = e } end
	end
	local total, enabled = 0, 0
	for _, e in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		total = total + 1
		if e.Enabled and not e.Unsupported then enabled = enabled + 1 end
	end
	local inf = PB.Infantry
	FactsCache = {
		Enabled = PB.CV.Enabled:GetBool(), HasACF = ACF ~= nil, HasPaste = PB.Paste ~= nil or AdvDupe2 ~= nil,
		HasSweps = inf and inf.HasSweps and inf.HasSweps() or false, InfantryOn = PB.CV.Infantry:GetBool(),
		NavReady = nav.Ready == true, NavSource = nav.Source, NavBuilding = PB.Sched.JobRunning("nav_build"),
		Bases = #bases, Zones = #PB.Zones.All(), ZoneCount = PB.CV.ZoneCount:GetInt(),
		LibraryTotal = total, LibraryEnabled = enabled, Errors = errors,
	}
	FactsAt = now
	return FactsCache
end

function War.Problems(canEdit)
	local items = NC.Diagnose(War.Facts())
	if PB.Grief then for _, r in ipairs(PB.Grief.Problems()) do items[#items + 1] = r end end
	for _, t in ipairs(PB.Sched.Tripped and PB.Sched.Tripped(CurTime()) or {}) do
		items[#items + 1] = { Id = "tripped_" .. t.Name, Sev = 2, Text = string.format(
			"PB's \"%s\" keeps failing, so it is switched off for %d s and then retried by itself. The server console has the error.", t.Name, math.ceil(t.Left)) }
	end
	if canEdit then return items end
	-- Players who cannot press the fixes still see what is wrong, with a pointer to an admin instead of a button.
	local out = {}
	for _, p in ipairs(items) do
		if p.Admin then
			out[#out + 1] = { Id = p.Id, Sev = p.Sev, Text = p.Text .. " Ask an admin to fix it.", AskAdmin = true } -- the client may translate both parts
		else
			out[#out + 1] = p
		end
	end
	return out
end

-- Placement ----------------------------------------------------------------------------------------------------------

local DownTrace = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local HullTrace = { mask = MASK_SOLID, mins = Vector(-70, -70, 4), maxs = Vector(70, 70, 120), output = {} }

--- Flat, dry, clear ground at (or just under/over) Pos. Returns the ground position or nil.
local function Ground(pos)
	DownTrace.start, DownTrace.endpos = pos + Vector(0, 0, 160), pos - Vector(0, 0, 400)
	local r = util.TraceLine(DownTrace)
	if not r.Hit or r.HitSky or r.StartSolid or r.HitNormal.z < 0.9 then return end
	local g = r.HitPos
	if bit.band(util.PointContents(g + Vector(0, 0, 24)), CONTENTS_WATER) ~= 0 then return end
	HullTrace.start, HullTrace.endpos = g, g
	local h = util.TraceHull(HullTrace)
	if h.StartSolid or h.Hit then return end
	return g
end

-- Open sky above a point: the war belongs on the surface. A generated navmesh can cover large areas under or inside the
-- map (gm_desertdriving_2017: the whole war was placed underground on the "largest" piece).
local SkyTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local UpA, UpB = Vector(0, 0, 40), Vector(0, 0, 32768)
local WetP = Vector()
local function Outdoors(p)
	-- Dry ground under open sky: a lake surface is open sky too, and most vehicles drown there.
	WetP:SetUnpacked(p.x, p.y, p.z + 24)
	local cont = util.PointContents and util.PointContents(WetP) or 0
	if bit.band(cont, CONTENTS_WATER) ~= 0 or bit.band(cont, CONTENTS_SOLID) ~= 0 then return false end
	SkyTr.start, SkyTr.endpos = p + UpA, p + UpB
	util.TraceLine(SkyTr)
	local o = SkyTr.output
	-- Only a real skybox hit counts. A trace that hits nothing has left the world: from under the map the void above a
	-- point "hits nothing" too.
	return o.HitSky == true and not o.StartSolid
end
PB.WarOutdoors = Outdoors

local function NavCandidates(anchor)
	local nav = PB.Nav
	if not (nav and nav.Ready and nav.Count > 0) then return end
	local root = nav.Nearest(anchor)
	local compOf = nav.DryComp or nav.Comp -- dry pieces: no war split across water
	local comp = root and compOf[root]
	-- The piece under the crosshair is the war's piece: the player aimed at it, so it is on the surface they can see.
	-- Its open-sky nodes when it has enough of them, else all of its nodes (some maps report no sky to traces). Other
	-- pieces (a generated navmesh can have large ones under or inside the map) are never used for an aimed start.
	if comp and nav.Pos[root]:DistToSqr(anchor) < 1500 * 1500 then
		local all, sky = {}, {}
		local stride = math.max(1, math.floor(nav.Count / 3000))
		for n = 1, nav.Count, stride do
			if compOf[n] == comp then
				all[#all + 1] = n
				if Outdoors(nav.Pos[n]) then sky[#sky + 1] = n end
			end
		end
		local use = #sky >= math.max(20, #all * 0.2) and sky or all
		local cands, comps = {}, {}
		local keep = math.max(1, math.floor(#use / 700))
		for i = 1, #use, keep do
			local n = use[i]
			cands[#cands + 1] = nav.Pos[n]
			comps[#cands] = nav.Comp[n]
		end
		if #cands > 0 then return cands, comps end
	end
	local stride = math.max(1, math.floor(nav.Count / 1500))
	-- Sample the graph, counting nodes under open sky per connected piece.
	local sky, skyBest, skyBestN, outdoor = {}, nil, 0, {}
	for n = 1, nav.Count, stride do
		local c = compOf[n]
		if c and Outdoors(nav.Pos[n]) then
			outdoor[#outdoor + 1] = n
			sky[c] = (sky[c] or 0) + 1
			if sky[c] > skyBestN then skyBest, skyBestN = c, sky[c] end
		end
	end
	if skyBestN > 0 then
		-- The player's own piece when it has room under the sky; else the piece with the most open ground.
		if not (comp and (sky[comp] or 0) >= math.min(40, skyBestN * 0.4)) then comp = skyBest end
		local cands, comps = {}, {}
		local keep = math.max(1, math.floor(#outdoor / 700))
		for i = 1, #outdoor, keep do
			local n = outdoor[i]
			if compOf[n] == comp then cands[#cands + 1] = nav.Pos[n] comps[#cands] = nav.Comp[n] end
		end
		return cands, comps
	end
	-- No sky anywhere (an indoor map): the largest connected piece, as before.
	local counts, best, bestN = {}, nil, 0
	for n = 1, nav.Count do
		local c = nav.Comp[n]
		if c then
			counts[c] = (counts[c] or 0) + 1
			if counts[c] > bestN then best, bestN = c, counts[c] end
		end
	end
	if not comp or (counts[comp] or 0) < bestN * 0.4 then comp = best end
	if not comp then return end
	local cands, comps = {}, {}
	local stride2 = math.max(1, math.floor(nav.Count / 700))
	for n = 1, nav.Count, stride2 do
		if nav.Comp[n] == comp then cands[#cands + 1] = nav.Pos[n] comps[#cands] = comp end
	end
	return cands, comps
end

PB.WarNavCandidates = NavCandidates

-- Without navigation yet: rings of ground points around the anchor.
local function RingCandidates(anchor, radius)
	local cands = {}
	for ring = 1, 4 do
		for a = 0, 359, 15 do
			local r = radius * ring / 3
			cands[#cands + 1] = Vector(anchor.x + math.cos(math.rad(a)) * r, anchor.y + math.sin(math.rad(a)) * r, anchor.z)
		end
	end
	return cands
end

-- Hand-placed spawn pairs for known maps (data only; from dev/docs/R7_FINDINGS.md section c, TPG upstream). Never trusted:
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

local function PresetWants(cands, count)
	local p = PB.MapPresets[game.GetMap()]
	if not (p and count == 2 and cands and #cands > 0) then return end
	local want = {}
	local x1, y1, x2, y2 = p[1] and p[1][1], p[1] and p[1][2], p[2] and p[2][1], p[2] and p[2][2]
	if not (NC.Finite(x1) and NC.Finite(y1) and NC.Finite(x2) and NC.Finite(y2)) then return end
	-- Presets are whole-map team spawns; PB armies fight best ~9000 u apart. Keep the axis, pull both ends in.
	local d = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
	if d > PRESET_MAX_SEP then
		local mx, my, k = (x1 + x2) / 2, (y1 + y2) / 2, PRESET_SEP / d
		x1, y1, x2, y2 = mx + (x1 - mx) * k, my + (y1 - my) * k, mx + (x2 - mx) * k, my + (y2 - my) * k
	end
	local pts = { { x1, y1 }, { x2, y2 } }
	for i = 1, 2 do
		local x, y = pts[i][1], pts[i][2]
		local near = math.huge
		for _, c in ipairs(cands) do near = math.min(near, (c.x - x) ^ 2 + (c.y - y) ^ 2) end
		if near > PRESET_REACH ^ 2 then return end -- map version differs or the point is off the drivable area
		want[i] = { x = x, y = y }
	end
	return want
end

--- Marks Base as made by a war: "End the war" removes it, and it is never written to the map's save.
function War.Tag(base)
	if base.SetWarMade then base:SetWarMade(true) end
	base:SetPersistent(false)
end

local function BaseAt(ground, face, ply, cfg)
	local base = ents.Create("pb_base")
	if not IsValid(base) then return end
	base:SetPos(ground + Vector(0, 0, 2))
	base:SetAngles(Angle(0, (face - ground):Angle().y, 0))
	base:Spawn()
	base:Activate()
	if not IsValid(base) then return end
	if IsValid(ply) then base.PBState.OwnerSID = ply:SteamID64() end
	if cfg then base:ApplyConfig(cfg) end
	War.Tag(base)
	return base
end

local function ScheduleZones()
	local function Try()
		if PB.Nav and PB.Nav.Ready and not PB.Sched.JobRunning("zones_gen") then PB.Zones.AutoGenerate() end
	end
	timer.Simple(2.5, Try)
end

--- Places Count new armies. Add = the war already exists (pick the spot relative to the existing bases).
local function Place(ply, count, add, useNav)
	local existing = PB.ActiveBases()
	-- "Here" is where the player is aiming (the crosshair's point on the map); the sky or nothing falls back to their feet.
	local tr = ply:GetEyeTrace()
	local aimed = tr and tr.Hit and not tr.HitSky
	local here = aimed and tr.HitPos or ply:GetPos()
	local yaw = ply:EyeAngles().y
	local excl = PB.CV.Exclusion:GetFloat()

	local anchor = here
	if add and existing[1] then anchor = existing[1]:GetPos() end
	local cands, comps
	if useNav then cands, comps = NavCandidates(anchor) end
	local sep
	if cands and #cands > 0 then
		sep = NC.WarSeparation(NC.Extent(cands))
	else
		sep = 6000
		cands, comps = RingCandidates(add and anchor or here, sep), nil
	end

	local want, center = nil, here
	local anchors = {}
	for _, b in ipairs(existing) do anchors[#anchors + 1] = { x = b:GetPos().x, y = b:GetPos().y } end
	if not add then
		-- A map preset only when the player did not aim anywhere (looking at the sky): an aimed start goes where it points.
		want = not aimed and PresetWants(cands, count) or nil
		if want then
			sep = math.sqrt((want[1].x - want[2].x) ^ 2 + (want[1].y - want[2].y) ^ 2)
			center = Vector((want[1].x + want[2].x) / 2, (want[1].y + want[2].y) / 2, here.z)
		elseif count == 2 then
			-- Two armies, the war where the player is aiming: one base either side of the crosshair point, across the line
			-- of sight (the front runs through the point the player picked), as far apart as the area allows.
			sep = math.min(sep, PRESET_SEP)
			want = NC.WantPoints(here.x, here.y, yaw + 90, 2, sep / 2)
		else
			want = NC.WantPoints(here.x, here.y, yaw, count, sep / 2)
		end
	elseif #existing == 1 then
		local e = existing[1]:GetPos()
		local dx, dy = here.x - e.x, here.y - e.y
		local l = math.sqrt(dx * dx + dy * dy)
		if l < 500 then dx, dy, l = math.cos(math.rad(yaw)), math.sin(math.rad(yaw)), 1 end
		want = { { x = e.x + dx / l * sep, y = e.y + dy / l * sep } }
		center = e
	else
		local cx, cy = 0, 0
		for _, a in ipairs(anchors) do cx, cy = cx + a.x, cy + a.y end
		cx, cy = cx / #anchors, cy / #anchors
		local ax, ay = anchors[2].x - anchors[1].x, anchors[2].y - anchors[1].y
		local l = math.max(1, math.sqrt(ax * ax + ay * ay))
		local side = (#existing % 2 == 0) and 1 or -1
		want = { { x = cx - ay / l * sep * 0.5 * side, y = cy + ax / l * sep * 0.5 * side } }
		center = Vector(cx, cy, existing[1]:GetPos().z)
	end

	local groundOf = {}
	local picked, relaxed = NC.PickSpots(cands, want, {
		Comp = comps, Existing = anchors, MinSep = math.max(sep * 0.55, 1200),
		Valid = function(i) local g = Ground(cands[i]) if g then groundOf[i] = g return true end end,
	})
	if #picked < #want then return nil, "There is no clear, flat ground big enough for another army near here. Try again from a more open part of the map." end

	local made = {}
	for _, i in ipairs(picked) do
		-- A war someone just started should be fighting within a minute: a starting purse and faster income.
		local b = BaseAt(groundOf[i], center, ply, { Income = WAR_INCOME })
		if b then b:SetPoints(math.max(b:GetPoints(), WAR_POINTS)) end
		if not b then
			for _, m in ipairs(made) do if IsValid(m) then m:Remove() end end
			return nil, "The server could not create a base (entity limit?). Nothing was changed."
		end
		made[#made + 1] = b
	end

	-- On a small map the bases are closer than the default safe radius allows: shrink it so zones fit between them.
	local all = PB.ActiveBases()
	for _, b in ipairs(made) do
		local nearest = math.huge
		for _, o in ipairs(all) do
			if o ~= b then nearest = math.min(nearest, o:GetPos():Distance(b:GetPos())) end
		end
		if nearest < math.huge then b:SetExclusion(NC.ExclusionFor(nearest, excl)) end
	end
	ScheduleZones()
	return made, nil, relaxed
end

local function Names(items)
	local t = {}
	for _, b in ipairs(items) do t[#t + 1] = b:GetFactionName() end
	return table.concat(t, " vs ")
end

--- Start (or extend) a war around Ply. Safe to call repeatedly; the caller has already checked permission and rate.
function War.Start(ply, args, fromPending)
	if not IsValid(ply) then return end
	local add = args.add == true
	local have = #PB.ActiveBases()
	local sides = NC.Int(args.sides, 2, 4, 2)
	local need = add and 1 or math.max(sides - have, 0)

	if have + math.max(need, 0) > NC.MaxBases then
		return Say(ply, "That is the most armies this map can hold (" .. NC.MaxBases .. "). Use End war to start over.", true)
	end
	if need == 0 then
		return Say(ply, "A war is already running. Press Join to pick a side, or Add another side.", false)
	end

	local navOk = PB.Nav and PB.Nav.Ready
	if not navOk and not fromPending then
		Pending[ply] = { Args = args, Until = CurTime() + PENDING_TIMEOUT }
		if PB.Nav and not PB.Sched.JobRunning("nav_build") then PB.Nav.Build() end
		return Say(ply, "Getting the map ready for driving. Your war starts by itself the moment that is done.", false)
	end

	local made, err = Place(ply, need, add, navOk)
	if not made then return Say(ply, err, true) end

	local all = PB.ActiveBases()
	if PB.Notify then PB.Notify("War started: " .. Names(all), Color(255, 220, 90)) end
	Say(ply, "War started: " .. Names(all) .. ". Nobody shoots you unless you attack them. Open the menu to join a side.", false)
	return made
end

hook.Add("PB_NavReady", "PB_WarPending", function()
	for ply, p in pairs(Pending) do
		Pending[ply] = nil
		if IsValid(ply) and PB.CanEdit(ply) then War.Start(ply, p.Args, true) end
	end
end)

PB.Sched.Every("war_pending", 3, function(now)
	for ply, p in pairs(Pending) do
		if not IsValid(ply) then Pending[ply] = nil
		elseif now > p.Until then
			Pending[ply] = nil
			Say(ply, "Navigation took too long, so the war starts with simpler placement.", true)
			War.Start(ply, p.Args, true)
		end
	end
end)

--- Ends the war: removes the bases it placed (War.Tag) with their units, and the auto zones. Hand-placed bases stay;
--- All removes every base.
function War.End(ply, all)
	local n, kept = 0, 0
	for _, b in ipairs(PB.ActiveBases()) do
		if all or (b.GetWarMade and b:GetWarMade()) then b:Remove() n = n + 1 else kept = kept + 1 end
	end
	PB.Zones.ClearAuto()
	if hook and hook.Run then hook.Run("PB_ZonesChanged") end
	local text = n > 0 and ("War ended: " .. n .. " bases and all their units were removed.") or "There was no war to end."
	if kept > 0 then text = text .. " " .. kept .. " hand-placed base(s) kept (pb_war_end all removes every base)." end
	Say(ply, text, n == 0)
end

concommand.Add("pb_war_start", function(ply)
	local host = IsValid(ply) and ply or player.GetHumans()[1]
	if not IsValid(host) or (IsValid(ply) and not (ply:IsListenServerHost() or PB.CanEdit(ply))) then return end
	War.Start(host, { sides = 2 })
end, nil, "Start a war where the (host) player is aiming, same as the menu's Start a war here.")

concommand.Add("pb_war_end", function(ply, _, args)
	if IsValid(ply) and not (ply:IsListenServerHost() or PB.CanEdit(ply)) then return end
	local all = args[1] == "all"
	if all and IsValid(ply) and not (ply:IsListenServerHost() or ply:IsSuperAdmin()) then return end
	War.End(ply, all)
end, nil, "End the current war: the bases it placed, their units and the auto zones are removed; hand-placed bases stay. 'pb_war_end all' (host/superadmin) removes every base.")

--- The side that needs a hand most: fewest vehicles, then least supply.
function War.WeakestBase()
	local best, bestScore
	for _, b in ipairs(PB.ActiveBases()) do
		local score = b:GetUnitCount() * 100 + b:GetPoints() / 10 + b:GetZonesHeld() * 50
		if not best or score < bestScore then best, bestScore = b, score end
	end
	return best
end

-- Fixes (what the buttons in the problem list run). Server-side ids; the client only names one. ------------------------

local Fixes = {}
War.Fixes = Fixes

Fixes.resume = function() RunConsoleCommand("pb_enabled", "1") return true, "PB resumed." end
Fixes.veh_reseed = function() PB.Vehicles.SeedBundled() return true, "Reloaded ACF's bundled vehicles." end
Fixes.nav_rebuild = function() PB.Nav.Build(true) return true, "Building navigation now." end
Fixes.zone_regen = function()
	local ok, err = PB.Zones.AutoGenerate()
	if ok then return true, "Creating capture zones..." end
	return false, "Zones cannot be made yet: " .. NC.Humanize(err)
end
Fixes.add_enemy = function(ply) War.Start(ply, { add = true }) return true end
Fixes.grief_clear = function() local n = PB.Grief and PB.Grief.Clear() or 0 return true, "Removed " .. n .. " prop" .. (n == 1 and "" or "s") .. " from the bases' spawn areas." end
Fixes.retry = function()
	for _, e in pairs(PB.Vehicles.Library) do e.Error = nil end
	for _, b in ipairs(PB.ActiveBases()) do
		if b.PBState then b.PBState.LastError, b.PBState.BackoffUntil = nil, nil end
		if PB.Commander then PB.Commander.Replan(b) end
	end
	FactsAt = -1
	return true, "Trying again."
end
-- nav_generate is the engine's own command: it freezes the server for minutes, so it only runs when the admin is alone.
Fixes.nav_generate = function(ply)
	if #player.GetHumans() > 1 then
		return false, "Other players are connected and generating a navmesh freezes the server for minutes. Do it when you are alone."
	end
	RunConsoleCommand("nav_generate")
	return true, "Navmesh generation started; the server may freeze for a few minutes. When the console says it is done, press Build navigation. If nothing happens the server console needs sv_cheats 1 for this command (PB never changes that for you)."
end

--- Runs the fix of a problem that exists right now. The client only sends a problem id; it can never pick an arbitrary function.
function War.RunFix(ply, id)
	if type(id) ~= "string" then return end
	FactsAt = -1
	for _, p in ipairs(War.Problems(true)) do -- the full list, as an editor sees it (the command is admin-only)
		if p.Id == id and p.Fix and Fixes[p.Fix] then
			local ok, done, message = pcall(Fixes[p.Fix], ply)
			if not ok then
				ErrorNoHalt("[PB] fix " .. p.Fix .. ": " .. tostring(done) .. "\n")
				return Say(ply, "That fix did not work. The server console has the details.", true)
			end
			if message then Say(ply, message, not done) end
			FactsAt = -1
			return
		end
	end
	Say(ply, "That problem is already gone.", false)
end

-- Problem announcements to admins (once per problem) --------------------------------------------------------------------

local Announced = {}

PB.Sched.Every("war_problems", 5, function()
	if #player.GetHumans() == 0 then return end
	local now = {}
	for _, p in ipairs(NC.Diagnose(War.Facts())) do
		if p.Sev >= 2 then
			now[p.Id] = true
			if not Announced[p.Id] then
				Announced[p.Id] = true
				if PB.Notify then PB.Notify(p.Text .. " (open the PB menu: !pb)", Color(255, 170, 70), true) end
			end
		end
	end
	for id in pairs(Announced) do if not now[id] then Announced[id] = nil end end
end)

-- Auto difficulty --------------------------------------------------------------------------------------------------------

PB.Sched.Every("war_director", 30, function(now)
	local bases = PB.ActiveBases()
	if #bases < 2 then return end
	local total = #PB.Zones.All()
	for _, b in ipairs(bases) do
		local s = b.PBState
		if s and s.AutoDiff ~= false and b:GetBaseActive() and s.Stats then
			s.Dir = s.Dir or { K0 = s.Stats.Kills, L0 = s.Stats.Lost }
			local d = s.Dir
			local lead = NC.Lead(s.Stats.Kills - d.K0, s.Stats.Lost - d.L0, b:GetZonesHeld(), total, #bases)
			local cur = b:GetDifficulty()
			local new = NC.AdaptDifficulty(d, cur, lead, now)
			if new ~= cur then
				b:SetDifficulty(new)
				d.K0, d.L0 = s.Stats.Kills, s.Stats.Lost
				s.DiffNote = (new > cur) and "sharpened to keep the war close" or "eased to keep the war close"
				print(string.format("[PB] auto difficulty: %s %d -> %d (lead %.2f)", b:GetFactionName(), cur, new, lead))
			end
		end
	end
end)

-- Welcome ------------------------------------------------------------------------------------------------------------------

hook.Add("PlayerInitialSpawn", "PB_Welcome", function(ply)
	timer.Simple(12, function()
		if not IsValid(ply) or #PB.ActiveBases() < 2 then return end
		local stance = PB.CV.PlayersHostile:GetBool() and "Their units treat everyone without a side as an enemy."
			or "Their units ignore you until you attack them."
		PB.NotifyPlayer(ply, "A war is running on this map. " .. stance .. " Say !pb to pick a side or just watch.", Color(255, 220, 90))
	end)
end)
