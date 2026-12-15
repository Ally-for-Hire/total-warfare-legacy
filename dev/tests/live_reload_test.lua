-- The live reload command's path rules (lua/tw/dev/sv_live_cmd.lua LiveCmd.ReloadPath): only TW's own files, each
-- reloaded in the realm its prefix names.
return function(check, root)
	local saved = { GetConVar = GetConVar, timer = timer, concommand = concommand }
	GetConVar = GetConVar or function() return nil end
	timer = timer or {}
	local savedCreate = timer.Create
	timer.Create = function() end
	concommand = concommand or { Add = function() end }
	local ok, err = pcall(dofile, root .. "lua/tw/dev/sv_live_cmd.lua")
	timer.Create = savedCreate
	GetConVar, timer, concommand = saved.GetConVar, saved.timer or timer, saved.concommand or concommand
	check(ok, "live reload: sv_live_cmd.lua loads headlessly (" .. tostring(err) .. ")")
	local reload = TW.LiveCmd and TW.LiveCmd.ReloadPath
	if not reload then check(false, "live reload: TW.LiveCmd.ReloadPath exists") return end
	check(reload("tw/sv_unit_sense.lua") == "server" and reload("tw/dev/sv_live.lua") == "server", "live reload: a server file reloads on the server")
	check(reload("tw/cl_hud.lua") == "client" and reload("tw/sh_factions.lua") == "shared", "live reload: client and shared files by their prefix")
	local realm, class = reload("entities/tw_soldier.lua")
	check(realm == "shared" and class == "tw_soldier", "live reload: a TW entity reloads on both sides under its class")
	local cr, cc = reload("entities/tw_base/cl_init.lua")
	local sr, sc = reload("entities/tw_base/init.lua")
	check(cr == "client" and cc == "tw_base" and sr == "server" and sc == "tw_base" and reload("entities/tw_base/shared.lua") == nil
		and reload("entities/npc_x/cl_init.lua") == nil, "live reload: a folder entity's cl_init on clients, init on the server, under its class")
	local folder = TW.LiveCmd.ClientCode and TW.LiveCmd.ClientCode("entities/tw_base/cl_init.lua", "tw_base")
	check(type(folder) == "string" and #folder < 255, "live reload: a folder entity's client file fits one message")
	check(reload("tw/../../cfg/x.lua") == nil and reload("autorun/other.lua") == nil and reload("entities/npc_x.lua") == nil
		and reload("tw/noprefix.lua") == nil and reload(nil) == nil, "live reload: nothing outside TW's own prefixed files")
	-- Level 6: a client's include() ran its startup copy of a file, silently; the client compiles the file it reads now.
	local code = TW.LiveCmd.ClientCode and TW.LiveCmd.ClientCode("tw/cl_memory.lua")
	check(type(code) == "string" and code:find("CompileString", 1, true) and code:find("\"tw/cl_memory.lua\"", 1, true) and code:find("file.Read(p", 1, true)
		and not code:find("include", 1, true) and #code < 255, "live reload: a client compiles the file as it is now, in one message")
	local ent = TW.LiveCmd.ClientCode and TW.LiveCmd.ClientCode("entities/tw_soldier.lua", "tw_soldier")
	check(type(ent) == "string" and ent:find("CompileString", 1, true) and ent:find("scripted_ents.Register", 1, true) and #ent < 255,
		"live reload: an entity too, registered under its class")
end
