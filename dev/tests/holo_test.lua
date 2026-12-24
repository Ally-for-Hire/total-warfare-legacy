-- The world labels' rules (cl_holo.lua): flicker stays bright enough to read and never strobes, calm holds everything
-- still, panels grow with distance only; and nothing is drawn flat on the screen.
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

	CLIENT, TW.Holo = savedClient, savedHolo

	-- Nothing flat on the screen: no shipped client file hooks a screen paint, except the developer's debug overlay.
	local dir = io.popen('find "' .. root .. 'lua/tw" -maxdepth 1 -name "cl_*.lua"')
	local forced = {}
	for path in dir:lines() do
		local name = path:match("[^/\\]+$")
		if name then
			local file = io.open(path)
			local src = file:read("*a")
			file:close()
			for event, id in src:gmatch('hook%.Add%("([%w_]+)", "([%w_]+)"') do
				if (event:find("^HUDPaint") or event == "DrawOverlay" or event == "PostDrawHUD") and id ~= "TW_DebugOverlay" then forced[#forced + 1] = name .. ":" .. id end
			end
		end
	end
	dir:close()
	check(#forced == 0, "screen: nothing is drawn flat on it (" .. table.concat(forced, ", ") .. ")")

	-- Zones are not drawn on the player's screen or ground (resource zones are built in the world), and walking into one
	-- makes no sound: the zone rings, markers and board strip are gone, and so is the sound when entering a named place.
	local function Source(path) local file = io.open(root .. path) local text = file:read("*a") file:close() return text end
	for _, path in ipairs({ "lua/tw/cl_hud.lua", "lua/tw/sh_config.lua" }) do
		local text = Source(path)
		check(not (text:find("Add(\"PostDrawTranslucentRenderables\", \"TW_RegionRings\"", 1, true) or text:find("hud_zones", 1, true) or text:find("hud_rings", 1, true) or text:find("DrawZones", 1, true)),
			"zones: " .. path .. " draws no region rings or markers")
	end
	-- No radio sting plays when a region changes hands.
	check(not (Source("lua/tw/sv_ambience.lua"):find("Sting(", 1, true) or Source("lua/tw/cl_ambience.lua"):find("TW.Net.Zone", 1, true)
		or Source("lua/tw/sh_config.lua"):find("stingers", 1, true)), "zones: no radio sting when a region changes hands")

	-- A distance limit on words in the world is never seen: they fade out before it (H.Handover), no pop.
	for _, path in ipairs({ "lua/entities/tw_base/cl_init.lua", "lua/tw/cl_memory.lua" }) do
		local file = io.open(root .. path)
		check(file:read("*a"):find("Handover(", 1, true) ~= nil, "fade: " .. path .. " fades its label out before the distance limit")
		file:close()
	end
end
