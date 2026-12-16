-- The UI palette (lua/tw/cl_style.lua) is the projected HUD's (cl_holo.lua) and stays readable: every text colour meets
-- WCAG AA (4.5:1) on the panel and raised fills, the accent is the projector's cold light, and nothing of the old
-- rusted field kit (brass, worn-steel grime) remains.
return function(check, root)
	local f = io.open(root .. "lua/tw/cl_style.lua", "rb")
	local src = f:read("*a") f:close()
	local pal = {}
	for name, r, g, b in src:gmatch("(%u%a+) = Color%((%d+), (%d+), (%d+)") do pal[name] = { tonumber(r), tonumber(g), tonumber(b) } end
	local function Lum(c)
		local sum, w = 0, { 0.2126, 0.7152, 0.0722 }
		for i = 1, 3 do
			local v = c[i] / 255
			v = v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4
			sum = sum + w[i] * v
		end
		return sum
	end
	local function Ratio(a, b)
		local x, y = Lum(a), Lum(b)
		if x < y then x, y = y, x end
		return (x + 0.05) / (y + 0.05)
	end
	check(pal.Accent and pal.Accent[3] > pal.Accent[1] + 80 and pal.Accent[3] >= pal.Accent[2], "palette: the accent is the projector's cold light")
	local worst, worstName = math.huge, "?"
	for _, text in ipairs({ "Text", "Dim", "Faint", "Accent", "Red", "Good", "Warn", "Bad" }) do
		for _, fill in ipairs({ "Panel", "Raised" }) do
			local ratio = pal[text] and pal[fill] and Ratio(pal[text], pal[fill]) or 0
			if ratio < worst then worst, worstName = ratio, text .. " on " .. fill end
		end
	end
	check(worst >= 4.5, string.format("palette: every text colour meets WCAG AA on panel fills (worst %s %.2f)", worstName, worst))
	check(pal.Ink and pal.Accent and Ratio(pal.Ink, pal.Accent) >= 4.5, "palette: text on an accent button is readable")
	local stray = 0
	for _, name in ipairs({ "cl_style.lua", "cl_hud.lua", "cl_menu.lua", "cl_menu_kit.lua", "cl_menu_command.lua", "cl_menu_forces.lua", "cl_menu_factions.lua",
		"cl_menu_garage.lua", "cl_menu_battlefield.lua", "cl_menu_settings.lua", "cl_menu_world.lua", "cl_menu_systems.lua", "cl_warmap.lua", "sv_resupply.lua" }) do
		local h = io.open(root .. "lua/tw/" .. name, "rb")
		if h then
			local s = h:read("*a") h:close()
			if s:find("201, 172, 104", 1, true) or s:find("MakeGrime", 1, true) then stray = stray + 1 end
		end
	end
	check(stray == 0, "palette: no brass or worn-steel grime left in the UI files")
end
