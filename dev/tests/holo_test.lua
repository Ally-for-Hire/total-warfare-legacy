-- The projected HUD's rules (cl_holo.lua, cl_holo_notice.lua): flicker stays bright enough to read and never strobes,
-- calm holds everything still, panels grow with distance only, and a notice lives until its thing ends plus the hold.
return function(check, root)
	local savedClient, savedHolo = CLIENT, TW.Holo
	CLIENT, TW.Holo = false, nil
	dofile(root .. "lua/tw/cl_holo.lua")
	local h = TW.Holo
	local low, dips, last = 1, 0, nil
	for step = 0, 6000 do -- 60 s at 100 frames a second
		local light = h.Flicker(3.7, step / 100, false)
		low = math.min(low, light)
		local dipped = light < 0.7
		if dipped and last == false then dips = dips + 1 end
		last = dipped
	end
	check(low >= 0.3 and dips > 0, "holo: flicker dips now and then but never below readable (" .. low .. ")")
	check(dips <= 3 * 60, "holo: never more than 3 dips a second, no strobe (" .. dips .. " in 60 s)")
	check(h.Flicker(3.7, 12.34, true) == h.Flicker(9, 99, true), "holo: calm holds the light steady")
	local torn = 0
	for step = 0, 600 do if h.Tear(5, step / 10, false) ~= 0 then torn = torn + 1 end end
	check(torn > 0 and select(1, h.Tear(5, 1, true)) == 0, "holo: panels tear sometimes, never when calm")
	local p1, p2, p3 = h.Handover(1000, 3500), h.Handover(3200, 3500), h.Handover(9000, 3500)
	check(p1 == 1 and p2 > 0 and p2 < 1 and p3 == 0, "holo: a panel shows whole up close, fades out before Near, and is gone beyond")
	local dim, bright = 1, 0
	for step = 0, 600 do local v = h.Pulse(2, step / 100, false) dim, bright = math.min(dim, v), math.max(bright, v) end
	check(dim > 0.15 and bright <= 1 and bright - dim > 0.3 and h.Pulse(2, 5, true) == h.Pulse(8, 1, true), "holo: a far light breathes, never goes out, and holds still when calm")
	check(h.Approach(0, 1, 0.1, 4) == 0.4 and h.Approach(0.9, 1, 1, 4) == 1 and h.Approach(1, 0, 0.125, 4) == 0.5 and h.Approach(0.5, 0, -1, 4) == 0.5,
		"holo: a hidden panel fades out and a seen one in, never jumping and never past its end")
	check(h.PanelScale(500, 0.2, 1400) == 0.2 and h.PanelScale(2800, 0.2, 1400) == 0.4, "holo: a panel keeps its size up close and grows far away")

	local savedCV = TW.ClientCV
	TW.ClientCV = TW.ClientCV or {}
	h.LIGHT = { 1, 2, 3 }
	dofile(root .. "lua/tw/cl_holo_notice.lua")
	for i = #h.NoticeList, 1, -1 do h.NoticeList[i] = nil end
	h.Notify("a", "T", "first", 0.5, 10)
	h.Notify("a", "T", "second", 0.75, 11)
	check(#h.NoticeList == 1 and h.NoticeList[1].Text == "second", "notice: the same thing updates its notice, never stacks it")
	for k = 1, 6 do h.Notify("n" .. k, "T", "x", nil, 12) end
	check(#h.NoticeList == 4, "notice: at most four notices show at once")
	h.Done("n6", 20, 6)
	h.NoticePrune(25)
	check(#h.NoticeList == 4 and h.NoticeAlpha(h.NoticeList[4], 25) == 1, "notice: an ended notice stays for its hold")
	h.NoticePrune(27)
	check(#h.NoticeList == 3, "notice: then it is gone")
	check(h.NoticeAlpha({ Born = 0 }, 0) == 0 and h.NoticeAlpha({ Born = 0 }, 1) == 1, "notice: fades in over its slide")
	h.Notify("p", "Preparing the war", "Ready", 1, 30)
	local latest, seen = h.NoticeLatest(30.1)
	check(latest and latest.Id == "p" and seen > 0 and seen < 1, "notice: the newest one is handed to the nearest base's plate, fading in")
	for i = #h.NoticeList, 1, -1 do h.NoticeList[i] = nil end
	check(h.NoticeLatest(31) == nil, "notice: no notice, nothing on the plate")
	-- The preparation notice follows the server's step, and leaves while TW is off: the server pauses its jobs then, so
	-- the step it last named would otherwise stay on screen for as long as TW stays off.
	local real = { gs = GetGlobalString, gi = GetGlobalInt, cv = TW.CV, task = TW.Task, L = TW.L, CCV = CCV }
	local on, step = true, "Soldier navigation"
	GetGlobalString = function(_, default) return step ~= "" and step or default end
	GetGlobalInt = function(_, default) return default end
	TW.CV = { Enabled = { GetBool = function() return on end } }
	TW.Task, TW.L = { Text = function() return "", nil end }, TW.L or function(_, fmt, ...) return string.format(fmt, ...) end
	CCV = CCV or {}
	h.NoticeTick(40)
	check(#h.NoticeList == 1 and h.NoticeList[1].Id == "preload", "notice: a preparing server shows its step")
	on = false
	h.NoticeTick(41)
	h.NoticeTick(42)
	check(#h.NoticeList == 0, "notice: with TW off the preparation notice leaves, though the server still names its step")
	on = true
	h.NoticeTick(43)
	check(#h.NoticeList == 1, "notice: turned back on, the preparation shows again")
	step = ""
	h.NoticeTick(44)
	check(h.NoticeList[1].Text == "Ready" and h.NoticeList[1].Ends, "notice: a finished preparation says so, then leaves")
	for i = #h.NoticeList, 1, -1 do h.NoticeList[i] = nil end
	GetGlobalString, GetGlobalInt, TW.CV, TW.Task, TW.L, CCV = real.gs, real.gi, real.cv, real.task, real.L, real.CCV
	TW.ClientCV, CLIENT, TW.Holo = savedCV, savedClient, savedHolo

	-- Nothing is forced flat onto the screen: every HUDPaint hook in the shipped client files draws only when the player
	-- opted in (tw_hud_screen_text, or holding the scoreboard key), or is one the player started, or draws no words.
	local started = { TW_DebugOverlay = "tw_debug", TW_PlaceBase = "placing a base", TW_AimStrike = "aiming an ordered strike" }
	local dir = io.popen('find "' .. root .. 'lua/tw" -maxdepth 1 -name "cl_*.lua"')
	local forced = {}
	for path in dir:lines() do
		local name = path:match("[^/\\]+$")
		if name then
			local file = io.open(path)
			local src = file:read("*a"):gsub("\r\n", "\n")
			file:close()
			for at, id in src:gmatch('()hook%.Add%("HUDPaint[%a]*", "([%w_]+)"') do
				local body = src:sub(at, (src:find("\nend%)", at) or #src))
				if not (started[id] or body:find("HudScreen", 1, true) or body:find("IN_SCORE", 1, true)) then forced[#forced + 1] = name .. ":" .. id end
			end
		end
	end
	dir:close()
	check(#forced == 0, "screen: no flat text unless opted in (" .. table.concat(forced, ", ") .. ")")

	-- Zones are not drawn on the player's screen or ground (resource zones are built in the world), and walking into one
	-- makes no sound: the zone rings, markers and board strip are gone, and so is the sound when entering a named place.
	local function Source(path) local file = io.open(root .. path) local text = file:read("*a") file:close() return text end
	for _, path in ipairs({ "lua/tw/cl_hud.lua", "lua/tw/sh_config.lua" }) do
		local text = Source(path)
		check(not (text:find("Add(\"PostDrawTranslucentRenderables\", \"TW_RegionRings\"", 1, true) or text:find("hud_zones", 1, true) or text:find("hud_rings", 1, true) or text:find("DrawZones", 1, true)),
			"zones: " .. path .. " draws no region rings or markers")
	end
	-- The war map draws no zones either (no grid, discs or region names; clicking the ground selects the region under it),
	-- and no radio sting plays when a region changes hands.
	local warmap = Source("lua/tw/cl_warmap.lua")
	check(not (warmap:find("playercircle", 1, true) or warmap:find("Zname", 1, true) or warmap:find("Region grid", 1, true)), "zones: the war map draws no region grid, discs or names")
	check(not (Source("lua/tw/sv_ambience.lua"):find("Sting(", 1, true) or Source("lua/tw/cl_ambience.lua"):find("TW.Net.Zone", 1, true)
		or Source("lua/tw/sh_config.lua"):find("stingers", 1, true)), "zones: no radio sting when a region changes hands")
	local memory = Source("lua/tw/cl_memory.lua")
	local entering = memory:sub((memory:find("TW_MemoryPlace", 1, true)))
	check(not entering:find("PlaySound", 1, true), "zones: entering a named place makes no sound")

	-- A distance limit on words in the world is never seen: they fade out before it (H.Handover), no pop.
	for _, path in ipairs({ "lua/entities/tw_base/cl_init.lua", "lua/tw/cl_memory.lua" }) do
		local file = io.open(root .. path)
		check(file:read("*a"):find("Handover(", 1, true) ~= nil, "fade: " .. path .. " fades its label out before the distance limit")
		file:close()
	end
end
