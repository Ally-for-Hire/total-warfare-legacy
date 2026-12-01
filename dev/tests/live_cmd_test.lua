-- Live command file (lua/tw/dev/sv_live_cmd.lua): only whole TW command names with plain argument tokens run; nothing can
-- be chained onto a command, and quotes or control characters are refused.
return function(check, root)
	local savedGet, savedTimer = GetConVar, timer
	GetConVar = function() return nil end
	timer = { Create = function() end }
	dofile(root .. "lua/tw/dev/sv_live_cmd.lua")
	GetConVar, timer = savedGet, savedTimer
	local p = TW.LiveCmd.Parse
	local k, n, a = p("tw_live_report banter")
	check(k == "server" and n == "tw_live_report" and a[1] == "banter" and #a == 1, "live cmd: a TW command with an argument parses")
	check(p("tw_status; sv_cheats 1") == nil, "live cmd: a second command chained with ; is refused")
	check(p('tw_status "x"') == nil and p("tw_status	sv_cheats") == nil, "live cmd: quotes and control characters are refused")
	check(p("sv_cheats 1") == nil and p("pb") == nil and p("pbx_thing") == nil, "live cmd: only whole tw_* command names run")
	check(p("con_logfile tw_live/console.log") == "server", "live cmd: console logging is allowed")
	local ck, cn = p("cl tw_live_cl_prof 5")
	check(ck == "client" and cn == "tw_live_cl_prof", "live cmd: 'cl <tw command>' targets clients")
	check(p("cl con_logfile x") == nil, "live cmd: clients get only TW commands")
	check(p("tw_live_report a,b") == nil, "live cmd: arguments must be plain tokens")
end
