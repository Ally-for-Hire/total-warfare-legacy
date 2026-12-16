-- War vehicles look stock (owner: no material or colour of their own, the track included): every part a player could
-- see is left opaque and unpainted. Only the sphere wheels stay undrawn: they are physics, the track draws the wheels.
return function(check, root)
	local saved = TW
	TW = { Print = function() end }
	local files, read = file, file and file.Read
	file = file or {}
	file.Read = read or function() return nil end
	-- the dupe's prop2mesh keys and the build's log line
	local made, crc, pack, json, count = util, util and util.CRC, util and util.Compress, util and util.TableToJSON, table.Count
	util = util or {}
	util.CRC = crc or function(text) return tostring(#text) end
	util.Compress = pack or function(text) return text end
	util.TableToJSON = json or function() return "{}" end
	table.Count = count or function(t)
		local n = 0
		for _ in pairs(t) do n = n + 1 end
		return n
	end
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sh_marks", "sv_plates", "sv_slabs", "sv_look", "sv_kit",
		"sv_rounds_table", "sv_rounds", "sv_fit_table", "sv_fit", "sv_chassis", "sv_toolkit", "sv_form", "sv_designer",
		"sv_pack", "sv_foundry" }) do
		dofile(root .. "lua/tw/" .. name .. ".lua")
	end
	local parts, hidden, first = 0, 0, nil
	for _, class in ipairs({ "tank", "ifv" }) do
		local dupe = TW.Foundry.DupeV2({ Class = class, Seed = 5037, Tier = 2, Livery = "woodland" })
		for _, ent in pairs(dupe and dupe.Entities or {}) do
			local mods = ent.EntityMods or {}
			local colour = mods.colour and mods.colour.Color
			local wheel = ent.Class == "prop_physics" and mods.MakeSphericalCollisions
			if tostring(ent.Class):find("^acf_") then
				parts = parts + 1
				if colour and colour.a == 0 and not wheel then hidden, first = hidden + 1, first or ent.Class end
			end
		end
	end
	local data = { wheelColor = "131 102 76 255", suspensionColor = "125 97 82 255", whnColor = { "144 109 84 255", "134 103 84 255" }, trackMaterial = "generic" }
	local stock = TW.Chassis.StockTrack and TW.Chassis.StockTrack(data)
	TW = saved
	if files then files.Read = read else file = nil end
	if made then made.CRC, made.Compress, made.TableToJSON = crc, pack, json else util = nil end
	table.Count = count
	check(parts > 8 and hidden == 0, "stock look: every ACF part of a generated vehicle is drawn (" .. hidden .. " of " .. parts .. " hidden, first " .. tostring(first) .. ")")
	check(stock and stock.wheelColor == "255 255 255 255" and stock.suspensionColor == "255 255 255 255" and stock.whnColor[2] == "255 255 255 255"
		and stock.trackMaterial == "generic", "stock look: the track loses the template's paint and keeps its style")
end
