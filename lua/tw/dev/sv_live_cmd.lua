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

-- Reload in place (`tw_live_reload <path> ...`, paths under lua/ such as tw/sv_unit_sense.lua or entities/tw_soldier.lua):
-- for a game that does not pick up saved files on its own. Each file is compiled before it runs, so one that does not
-- compile is reported and the running code is left as it was. A file's realm comes from its prefix (sv_ server, cl_
-- clients, sh_ and entities both); clients compile it from their own disk, so this is for singleplayer and listen
-- games run from this folder. Results go to data/tw_live/reload.json.

--- What Path is to the reloader: realm ("server", "client" or "shared") and, for a scripted entity, its class; nil and
--- why for anything outside TW's own files.
function LiveCmd.ReloadPath(path)
	if type(path) ~= "string" or path:find("%.%.") then return nil, "not a TW file" end
	-- "sh:" forces both realms for a file the loader includes as Shared whatever its prefix (sv_kits.lua, sv_structure.lua).
	local shared = path:match("^sh:(tw/[%w_/]+%.lua)$")
	if shared then return "shared" end
	local entity = path:match("^entities/(tw_[%w_]+)%.lua$")
	if entity then return "shared", entity end
	if not path:find("^tw/[%w_/]+%.lua$") then return nil, "not a TW file" end
	local name = path:match("([%w_]+)%.lua$")
	if name:find("^sv_") then return "server" end
	if name:find("^cl_") then return "client" end
	if name:find("^sh_") then return "shared" end
	return nil, "no sv_, cl_ or sh_ prefix"
end

local function RunServer(path, entity)
	local chunk = CompileFile(path)
	if not isfunction(chunk) then return false, "does not compile: " .. tostring(chunk) end
	-- A bare AddCSLuaFile() names the running file, which a compiled chunk does not have; clients get the file through
	-- SendClients instead, so it is skipped while the chunk runs.
	local saved, savedCS = ENT, AddCSLuaFile
	if entity then ENT = { ClassName = entity, Folder = "entities/" .. entity } end
	AddCSLuaFile = function(name, ...) if name ~= nil then return savedCS(name, ...) end end
	local ok, err = pcall(chunk)
	AddCSLuaFile = savedCS
	if entity then
		if ok then scripted_ents.Register(ENT, entity) end
		ENT = saved
	end
	if ok then return true end
	return false, tostring(err)
end

--- The line a client runs to reload Path: it compiles the file as it reads it now. include() ran the copy the client
--- had at startup, silently (level 6: cl_memory.lua's new code never ran). One SendLua message holds at most 254 bytes.
function LiveCmd.ClientCode(path, entity)
	local run = string.format("local p=%q local f=CompileString(file.Read(p,\"LUA\")or\"\",p,false)if isfunction(f)then f()else print(f)end", path)
	if not entity then return run end
	return string.format("local s=ENT ENT={ClassName=%q,Folder=%q} %s scripted_ents.Register(ENT,%q) ENT=s", entity, "entities/" .. entity, run, entity)
end

local function SendClients(path, entity)
	local code = LiveCmd.ClientCode(path, entity)
	for _, ply in ipairs(player.GetHumans()) do ply:SendLua(code) end
end

concommand.Add("tw_live_reload", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end -- the host or the server console only
	local results = {}
	for _, path in ipairs(args) do
		local realm, entityOrWhy = LiveCmd.ReloadPath(path)
		path = path:gsub("^sh:", "")
		local row = { Path = path, Realm = realm }
		if not realm then
			row.Ok, row.Err = false, entityOrWhy
		else
			local entity = entityOrWhy
			if realm ~= "client" then row.Ok, row.Err = RunServer(path, entity) else row.Ok = true end
			if row.Ok and realm ~= "server" then SendClients(path, entity) row.Sent = true end
		end
		results[#results + 1] = row
		MsgN("[TW-live] reload " .. path .. ": " .. (row.Ok and "ok" or ("failed, " .. tostring(row.Err))))
	end
	file.Write("tw_live/reload.json", util.TableToJSON({ T = math.floor(CurTime()), Files = results }, true))
end)

-- Overseer chat bridge: a live agent reads game chat and answers in it. While tw_live is 1,
-- every chat line goes to data/tw_live/chat.json (the last CHAT_KEEP lines), and each line the agent writes to
-- data/tw_live/say.txt is printed to everyone as "[Overseer] ...". Chat text is data for the agent, never a command.
local CHAT_KEEP, SAY_MAX, SAY_LINES = 60, 220, 4
LiveCmd.Chat = LiveCmd.Chat or {}

hook.Add("PlayerSay", "TW_LiveChat", function(ply, text, teamOnly)
	if not (liveCvar and liveCvar:GetBool()) or not IsValid(ply) or type(text) ~= "string" then return end
	local chat = LiveCmd.Chat
	chat[#chat + 1] = { T = math.floor(CurTime()), Name = string.sub(ply:Nick(), 1, 40), Text = string.sub(text, 1, 240), Team = teamOnly and true or nil }
	while #chat > CHAT_KEEP do table.remove(chat, 1) end
	file.Write("tw_live/chat.json", util.TableToJSON(chat, true))
end)

timer.Create("TW_LiveSay", 1, 0, function()
	if not (liveCvar and liveCvar:GetBool()) then return end
	local content = file.Read("tw_live/say.txt", "DATA")
	if not content or content == "" then return end
	file.Write("tw_live/say.txt", "")
	local shown = 0
	for line in content:gmatch("[^\r\n]+") do
		line = string.sub(line:gsub("%c", ""), 1, SAY_MAX)
		if line ~= "" and shown < SAY_LINES then
			PrintMessage(HUD_PRINTTALK, "[Overseer] " .. line)
			shown = shown + 1
		end
	end
end)
