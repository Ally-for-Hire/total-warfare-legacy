-- File command channel (dev/tools/live.py): `gmod.exe -hijack` does not reach every client (a Steam-launched 64-bit game
-- ignored it), so live.py also writes commands to data/tw_live/cmd.txt. It runs only while tw_live is 1 on a
-- singleplayer or listen server. Each line is one command: a whole TW command name (or con_logfile) and plain
-- argument tokens, run through RunConsoleCommand, never as raw console text, so nothing can be chained onto it.
-- "cl <tw command> [args]" runs a TW client command on every human client (client profiling, HUD checks).
TW.LiveCmd = TW.LiveCmd or {}
local LiveCmd = TW.LiveCmd

local EXTRA = { con_logfile = true }
local NAME, TOKEN = "^tw_[%w_]+$", "^[%w_%.%-/:]+$"

--- Parses one command line. Returns kind ("server" or "client"), command name and argument list, or nil and why.
function LiveCmd.Parse(line)
	if type(line) ~= "string" or line:find("[;\"'%c]") then return nil, "forbidden character" end
	local words = {}
	for word in line:gmatch("%S+") do words[#words + 1] = word end
	local kind = "server"
	if words[1] == "cl" then kind = "client" table.remove(words, 1) end
	local name = words[1]
	if not name then return nil, "empty" end
	if not (name:find(NAME) or (kind == "server" and EXTRA[name])) then return nil, "not a TW command" end
	local args = {}
	for i = 2, #words do
		if not words[i]:find(TOKEN) then return nil, "argument is not a plain token" end
		args[#args + 1] = words[i]
	end
	return kind, name, args
end

local liveCvar = GetConVar("tw_live")

timer.Create("TW_LiveCmd", 2, 0, function()
	if not (liveCvar and liveCvar:GetBool()) or game.IsDedicated() then return end
	local content = file.Read("tw_live/cmd.txt", "DATA")
	if not content or content == "" then return end
	file.Write("tw_live/cmd.txt", "")
	for line in content:gmatch("[^\r\n]+") do
		local kind, name, args = LiveCmd.Parse(line)
		if kind == "client" then
			local text = name .. (#args > 0 and (" " .. table.concat(args, " ")) or "")
			for _, ply in ipairs(player.GetHumans()) do ply:ConCommand(text) end
			MsgN("[TW-live] sent to clients: " .. text)
		elseif kind == "server" then
			RunConsoleCommand(name, unpack(args))
			MsgN("[TW-live] ran: " .. line)
		else
			MsgN("[TW-live] refused (" .. tostring(name) .. "): " .. line)
		end
	end
end)
