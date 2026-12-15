-- TW Command area, Systems: health and cost read-outs. Area plumbing and helpers: cl_menu_kit.lua; the frame: cl_menu.lua.
local K = TW.MenuKit
local LT, UI, C, Px, Card, Note = K.LT, K.UI, K.C, K.Px, K.Card, K.Note

local function BuildSystems(page, panels)
	page:Add("TWUI_Head"):Set(LT("Systems"), LT("Telemetry"), LT("What TW costs and what it depends on, live."))

	-- A row of equal tiles.
	local function makeTiles(labels)
		local row = page:Add("DPanel")
		row:Dock(TOP)
		row:SetTall(Px(92))
		row:DockMargin(0, 0, 0, Px(12))
		row:SetPaintBackground(false)
		local tiles = {}
		for i, label in ipairs(labels) do
			local tile = row:Add("TWUI_Stat")
			tile:SetLabel(LT(label))
			tile:Dock(LEFT)
			tile:DockMargin(i > 1 and Px(12) or 0, 0, 0, 0)
			tiles[i] = tile
		end
		row.PerformLayout = function(_, width)
			local each = math.floor((width - Px(12) * (#tiles - 1)) / #tiles)
			for _, tile in ipairs(tiles) do tile:SetWide(each) end
		end
		return tiles
	end
	local cost = makeTiles({ "Server tick", "Peak tick", "Vehicles", "Infantry", "Spawn queue" })
	local world = makeTiles({ "Navigation", "Bases", "Regions", "Library" })

	local scroll = UI.Scroll(page)
	local deps = Card(scroll, "Dependencies")
	local depRows = {}
	for i, label in ipairs({ "ACF-3", "Advanced Duplicator 2", "ACF weapon pack" }) do
		local row = deps:Add("DPanel")
		row:Dock(TOP)
		row:SetTall(Px(34))
		local dep = { Label = LT(label), Ok = false, Text = "" }
		depRows[i] = dep
		row.Paint = function(_, width, height)
			local statusColor = dep.Ok and C.Good or C.Warn -- every dependency is optional
			draw.RoundedBox(Px(5), Px(8), height / 2 - Px(5), Px(10), Px(10), statusColor)
			UI.Text(dep.Label, "TWUI.Body", Px(30), height / 2, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			UI.Text(dep.Text, "TWUI.Small", width - Px(8), height / 2, statusColor, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			return true
		end
	end
	-- Maintenance: each button is one admin console command (the server checks the right again).
	local upkeep = Card(scroll, "Maintenance", "admins")
	Note(upkeep, LT("Rebuild what TW learned about this map after it changes, or start the campaign over."), C.Dim)
	local adminRows = {}
	adminRows[1] = K.ButtonRow(upkeep, { { "Rebuild walking paths", function() RunConsoleCommand("tw_nav_rebuild") end },
		{ "Rebuild driving paths", function() RunConsoleCommand("tw_vnav_rebuild") end }, { "Rebuild roads", function() RunConsoleCommand("tw_ways_rebuild") end } })
	adminRows[2] = K.ButtonRow(upkeep, { { "Start the campaign over", function()
		Derma_Query(LT("Forget the campaign? Sides, records and the day count start over."), "TW", LT("Start over"), function() RunConsoleCommand("tw_campaign_reset") end, LT("Keep it"))
	end, "danger" } })
	local events = Card(scroll, "Director events", "admins")
	Note(events, LT("Make the director run one of its events now."), C.Dim)
	local entries = { "radio", "windfall", "reckoning", "deserters", "convoy" }
	for first = 1, #entries, 3 do
		local defs = {}
		for i = first, math.min(first + 2, #entries) do
			local entry = entries[i]
			defs[#defs + 1] = { LT(entry:sub(1, 1):upper() .. entry:sub(2)), function() RunConsoleCommand("tw_director_force", entry) end }
		end
		adminRows[#adminRows + 1] = K.ButtonRow(events, defs)
	end
	local notices = Card(scroll, "Notices")
	local noticeText = Note(notices, "", C.Dim)

	panels.Systems = function(state)
		local avg, peak = state.Perf.Avg or 0, state.Perf.Peak or 0
		local interval = engine.TickInterval() * 1000 -- a tick on time takes this long
		local function gradeOf(value) return value < interval * 1.1 and C.Good or (value < interval * 1.5 and C.Warn or C.Bad) end
		cost[1]:Set(string.format("%.1f", avg), "ms / tick", avg / (interval * 2), gradeOf(avg))
		cost[2]:Set(string.format("%.1f", peak), "ms", peak / (interval * 4), gradeOf(peak))
		cost[3]:Set(state.UnitCount or 0, LT("live"))
		cost[4]:Set(state.NPCs or 0, LT("in %d squads", state.Squads or 0))
		cost[5]:Set(state.Perf.Queue or 0, LT("waiting"))
		world[1]:Set(state.Nav.Count or 0, (state.Nav.Source or "?") .. (state.Nav.Ready and "" or (" · " .. LT("building"))), state.Nav.Ready and 1 or 0.4, state.Nav.Ready and C.Good or C.Warn)
		world[2]:Set(#(state.Bases or {}), LT("bases"))
		world[3]:Set(#(state.Regions or {}), LT("regions"))
		world[4]:Set(#(state.Vehicles or {}), LT("vehicles"))
		depRows[1].Ok, depRows[1].Text = state.HasVehicleMod == true, state.HasVehicleMod and LT("ready") or LT("optional: armour and guns use GMod's own")
		depRows[2].Ok, depRows[2].Text = state.HasAD2 == true, state.HasAD2 and LT("ready") or LT("optional: only for enlisting your own designs")
		if state.SwepsUnused then depRows[3].Ok, depRows[3].Text = true, LT("not used by NextBot soldiers")
		else depRows[3].Ok, depRows[3].Text = state.HasSweps == true, state.HasSweps and LT("ready") or LT("HL2 RPG fallback") end
		for _, row in ipairs(adminRows) do row:SetEnabled(state.CanEdit == true) end
		local lines = {}
		if not state.CanEdit then lines[#lines + 1] = LT("You are viewing read-only: an admin can change settings.") end
		noticeText:SetText(#lines > 0 and table.concat(lines, "\n") or LT("Nothing to report."))
	end
end

K.Area(11, "systems", "Systems", BuildSystems, "Admin")
