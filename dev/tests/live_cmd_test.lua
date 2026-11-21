-- Live command file (lua/pb/dev/sv_live_cmd.lua): only whole PB command names with plain argument tokens run; nothing can
-- be chained onto a command, and quotes or control characters are refused.
return function(check, root)
	local savedGet, savedTimer = GetConVar, timer
	GetConVar = function() return nil end
	timer = { Create = function() end }
	dofile(root .. "lua/pb/dev/sv_live_cmd.lua")
	GetConVar, timer = savedGet, savedTimer
	local p = PB.LiveCmd.Parse
	local k, n, a = p("pb_live_report banter")
	check(k == "server" and n == "pb_live_report" and a[1] == "banter" and #a == 1, "live cmd: a PB command with an argument parses")
	check(p("pb_status; sv_cheats 1") == nil, "live cmd: a second command chained with ; is refused")
	check(p('pb_status "x"') == nil and p("pb_status	sv_cheats") == nil, "live cmd: quotes and control characters are refused")
	check(p("sv_cheats 1") == nil and p("pb") == nil and p("pbx_thing") == nil, "live cmd: only whole pb_* command names run")
	check(p("con_logfile pb_live/console.log") == "server", "live cmd: console logging is allowed")
	local ck, cn = p("cl pb_live_cl_prof 5")
	check(ck == "client" and cn == "pb_live_cl_prof", "live cmd: 'cl <pb command>' targets clients")
	check(p("cl con_logfile x") == nil, "live cmd: clients get only PB commands")
	check(p("pb_live_report a,b") == nil, "live cmd: arguments must be plain tokens")
end
