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
	local controller = scripted_ents.GetStored("acf_controller")
	local nav = PB.Nav or {}
	local bases = PB.ActiveBases()
	local errors = {}
	for _, base in ipairs(bases) do
		local lastError = base.PBState and base.PBState.LastError
		if lastError then errors[#errors + 1] = { Base = base:GetFactionName(), Text = lastError } end
	end
	local total, enabled = 0, 0
	for _, entry in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		total = total + 1
		if entry.Enabled and not entry.Unsupported then enabled = enabled + 1 end
	end
	local infantry = PB.Infantry
	FactsCache = {
		Enabled = PB.CV.Enabled:GetBool(), HasACF = ACF ~= nil,
		HasController = controller ~= nil, ControllerLacks = controller and NC.ControllerLacks(controller.t) or nil,
		Missing = PB.Paste and PB.Paste.MissingClasses and PB.Paste.MissingClasses() or nil,
		HasSweps = infantry and infantry.HasSweps and infantry.HasSweps() or false,
		SwepsUnused = infantry and infantry.UseBots and infantry.UseBots() or false, InfantryOn = PB.CV.Infantry:GetBool(),
		NavReady = nav.Ready == true, NavSource = nav.Source, NavBuilding = PB.Sched.JobRunning("nav_build"),
		Bases = #bases, Zones = #PB.Zones.All(), ZoneCount = PB.CV.ZoneCount:GetInt(),
		LibraryTotal = total, LibraryEnabled = enabled, Errors = errors,
	}
	FactsAt = now
	return FactsCache
end

function War.Problems(canEdit)
	local items = NC.Diagnose(War.Facts())
	if PB.Grief then for _, row in ipairs(PB.Grief.Problems()) do items[#items + 1] = row end end
	for _, trip in ipairs(PB.Sched.Tripped and PB.Sched.Tripped(CurTime()) or {}) do
		items[#items + 1] = { Id = "tripped_" .. trip.Name, Sev = 2, Text = string.format(
			"PB's \"%s\" keeps failing, so it is switched off for %d s and then retried by itself. The server console has the error.", trip.Name, math.ceil(trip.Left)) }
	end
	if canEdit then return items end
	-- Players who cannot press the fixes still see what is wrong, with a pointer to an admin instead of a button.
	local out = {}
	for _, problem in ipairs(items) do
		if problem.Admin then
			out[#out + 1] = { Id = problem.Id, Sev = problem.Sev, Text = problem.Text .. " Ask an admin to fix it.", AskAdmin = true } -- the client may translate both parts
		else
			out[#out + 1] = problem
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
Fixes.grief_clear = function() local count = PB.Grief and PB.Grief.Clear() or 0 return true, "Removed " .. count .. " prop" .. (count == 1 and "" or "s") .. " from the bases' spawn areas." end
Fixes.retry = function()
	for _, entry in pairs(PB.Vehicles.Library) do entry.Error = nil end
	for _, base in ipairs(PB.ActiveBases()) do
		if base.PBState then base.PBState.LastError, base.PBState.BackoffUntil = nil, nil end
		if PB.Commander then PB.Commander.Replan(base) end
	end
	FactsAt = -1
	return true, "Trying again."
end
--- Runs the fix of a problem that exists right now. The client only sends a problem id; it can never pick an arbitrary function.
function War.RunFix(ply, id)
	if type(id) ~= "string" then return end
	FactsAt = -1
	for _, problem in ipairs(War.Problems(true)) do -- the full list, as an editor sees it (the command is admin-only)
		if problem.Id == id and problem.Fix and Fixes[problem.Fix] then
			local ok, fixed, message = pcall(Fixes[problem.Fix], ply)
			if not ok then
				ErrorNoHalt("[PB] fix " .. problem.Fix .. ": " .. tostring(fixed) .. "\n")
				return Say(ply, "That fix did not work. The server console has the details.", true)
			end
			if message then Say(ply, message, not fixed) end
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
	local activeIds = {}
	for _, problem in ipairs(NC.Diagnose(War.Facts())) do
		if problem.Sev >= 2 then
			activeIds[problem.Id] = true
			if not Announced[problem.Id] then
				Announced[problem.Id] = true
				if PB.Notify then PB.Notify(problem.Text .. " (hold C and open PB Command)", Color(255, 170, 70), true) end
			end
		end
	end
	for id in pairs(Announced) do if not activeIds[id] then Announced[id] = nil end end
end)
