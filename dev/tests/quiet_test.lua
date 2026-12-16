-- A quiet game: TW's notes reach the console only with tw_debug_print 1 (sh_config.lua TW.Print and kin); errors always
-- show. No shipped TW file calls the engine's printers itself, except a command's reply to the server console and the
-- debug commands, which print because someone asked.
return function(check, root)
	local saved, savedCV = { print, MsgN, Msg, MsgC }, rawget(TW.CV, "DebugPrint")
	local said = 0
	local function Count() said = said + 1 end
	print, MsgN, Msg, MsgC = Count, Count, Count, Count
	TW.CV.DebugPrint = { GetBool = function() return false end }
	TW.Print("note") TW.MsgN("note") TW.Msg("note") TW.MsgC("note")
	local quiet = said
	TW.CV.DebugPrint = { GetBool = function() return true end }
	local ok = pcall(function() TW.Print("note") TW.MsgN("note") TW.Msg("note") TW.MsgC("note") end)
	print, MsgN, Msg, MsgC = unpack(saved, 1, 4)
	TW.CV.DebugPrint = savedCV
	check(ok and quiet == 0 and said == 4, "quiet: each TW printer reaches the engine once, and only with tw_debug_print 1")

	local skip = { ["sv_debug.lua"] = true, ["sv_debug_cmd.lua"] = true, ["sv_debug_overlay.lua"] = true }
	local loud = {}
	local list = io.popen('find "' .. root .. 'lua/tw" "' .. root .. 'lua/entities" "' .. root .. 'lua/autorun" -name "*.lua" -not -path "*/dev/*"')
	for path in list:lines() do
		local name = path:match("[^/\\]+$")
		if not skip[name] then
			local n = 0
			for line in io.lines(path) do
				n = n + 1
				local code = line:gsub("%-%-.*$", "")
				local raw = code:find("[^%w_.:]print%(") or code:find("^print%(") or code:find("[^%w_.:]MsgN%(") or code:find("[^%w_.:]MsgC%(")
					or code:find("[^%w_.:]Msg%(")
				if raw and not code:find("else print(", 1, true) and not code:find("function TW.", 1, true) then loud[#loud + 1] = name .. ":" .. n end
			end
		end
	end
	list:close()
	check(#loud == 0, "quiet: no shipped TW file prints for itself (" .. table.concat(loud, " ", 1, math.min(#loud, 12)) .. ")")
end
