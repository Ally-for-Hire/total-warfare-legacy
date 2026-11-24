-- The war's problem list (review P1-5; the war flow is sv_war.lua): the facts it reads, the problems an admin sees with
-- their fix buttons (War.RunFix), and the once-per-problem announcements to admins. Pure decisions live in sv_netcheck.lua.

PB.War = PB.War or {}
local War = PB.War
local NC = PB.NetCheck
local function Say(ply, text, bad) return War.Say(ply, text, bad) end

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
		HasController = scripted_ents.GetStored("acf_controller") ~= nil,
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
