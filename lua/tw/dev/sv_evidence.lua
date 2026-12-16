-- Dev tool: the glance mailbox (dev/docs/LIVE.md "Seeing"). A one-line request file in data/tw_evidence/req/ is read
-- once a second while tw_live is 1 on a listen server, deleted, and answered in data/tw_evidence/out/:
--   c_<id>.txt  shot | cam x y z pitch yaw | burst n seconds   the host's machine films (cl_live_sees.lua)
--   c_<id>.txt  menu [area [button]]                            opens TW Command at that area, presses the first button
--                                                               with that one-word label, films it, closes it
--   s_<id>.txt  state                                           out/<id>.json: map, players, every NPC, TW's view
-- Request files are hostile text: the id, the words and every number are checked and bounded before anything runs.
AddCSLuaFile("tw/dev/cl_live_sees.lua")
TW = TW or {}
TW.Evidence = TW.Evidence or {}
local Ev = TW.Evidence
Ev.MAX_NPCS, Ev.MAX_LINE, Ev.MAX_PER_SECOND, Ev.WORLD = 512, 120, 8, 65536

--- The request in one file: kind ("c" or "s"), id, words; nil and why for anything malformed. Pure.
function Ev.Parse(fileName, line)
	local kind, id = tostring(fileName):match("^([cs])_([%w_%-]+)%.txt$")
	if not kind or #id > 32 then return nil, "bad file name" end
	line = tostring(line or ""):sub(1, Ev.MAX_LINE):match("^%s*(.-)%s*$")
	local words = {}
	for w in line:gmatch("%S+") do words[#words + 1] = w end
	local verb = words[1]
	if kind == "s" then return verb == "state" and { Kind = "s", Id = id } or nil, "s_ takes only state" end
	if verb == "menu" and #words <= 3 then
		local area, press = words[2], words[3]
		local function Word(w) return w == nil or (w:find("^%l+$") and #w <= 16) end
		if Word(area) and Word(press) and not (press and not area) then return { Kind = "c", Id = id, Args = { "menu", area, press } } end
		return nil, "menu takes an area name and a button to press"
	end
	if verb == "shot" and #words == 1 then return { Kind = "c", Id = id, Args = { "shot" } } end
	local nums = {}
	for k = 2, #words do nums[#nums + 1] = tonumber(words[k]) end
	for _, v in ipairs(nums) do if v ~= v or math.abs(v) > Ev.WORLD then return nil, "number out of range" end end
	if verb == "cam" and #nums == 5 and #words == 6 then return { Kind = "c", Id = id, Args = { "cam", unpack(nums) } } end
	if verb == "burst" and #nums == 2 and #words == 3 then
		local n, s = math.floor(nums[1]), nums[2]
		if n >= 1 and n <= 20 and s >= 0 and s <= 30 then return { Kind = "c", Id = id, Args = { "burst", n, s } } end
	end
	return nil, "unknown or malformed request"
end

local function Vec(v) return { math.floor(v.x), math.floor(v.y), math.floor(v.z) } end

--- What the server holds: map, players, every NPC and NextBot (bounded), and for TW's soldiers what TW decided.
function Ev.State()
	local out, rules = { Map = game.GetMap(), T = math.floor(CurTime()), Players = {}, NPCs = {} }, TW.Rules
	for _, ply in ipairs(player.GetHumans()) do
		out.Players[#out.Players + 1] = { Name = ply:Nick(), Pos = Vec(ply:GetPos()), Eye = Vec(ply:GetShootPos()),
			Aim = { ply:GetAimVector():Unpack() }, Health = ply:Health(), Alive = ply:Alive() }
	end
	for _, ent in ipairs(ents.GetAll()) do
		if #out.NPCs >= Ev.MAX_NPCS then out.Truncated = true break end
		if IsValid(ent) and (ent:IsNPC() or ent:IsNextBot()) then
			local row = { Class = ent:GetClass(), Idx = ent:EntIndex(), Pos = Vec(ent:GetPos()), Yaw = math.floor(ent:GetAngles().y),
				Health = ent:Health(), Model = ent:GetModel() }
			local base, squad = ent.TW_Base, ent.TW_Squad
			if IsValid(base) and base.GetFactionName then row.Side = base:GetFactionName() end
			if ent.TW_Far ~= nil then row.Frozen = ent.TW_Far end
			if squad and squad.Order then
				row.Order, row.Rule = squad.Order.Type, squad.Order.Rule
				if isvector(squad.Order.Pos) then row.Goal = Vec(squad.Order.Pos) end
			end
			out.NPCs[#out.NPCs + 1] = row
		end
	end
	local d, mem = rules and rules.Now, TW.Memory
	out.TW = { Purposes = d and d.Purposes, Cap = d and d.Cap, Marks = d and d.Marks and #d.Marks, Scars = mem and mem.Scars and #mem.Scars }
	local host = player.GetHumans()[1] -- the kept scars nearest him, so a camera can be put over one
	if IsValid(host) and mem and mem.Scars then
		local at, near = host:GetPos(), {}
		for _, s in ipairs(mem.Scars) do near[#near + 1] = { s.x, s.y, s.z, math.floor(at:Distance(Vector(s.x, s.y, s.z))) } end
		table.sort(near, function(a, b) return a[4] < b[4] end)
		for k = #near, 9, -1 do near[k] = nil end
		out.TW.NearScars = near
	end
	return out
end

local liveCvar = GetConVar("tw_live")
local sent = {} -- hosts whose machine already has the capture commands
-- A camera sees only what the engine networks to the host: its spot joins their PVS while the picture is taken.
Ev.Eyes = Ev.Eyes or {}
hook.Add("SetupPlayerVisibility", "TW_Evidence", function()
	for k = #Ev.Eyes, 1, -1 do
		if Ev.Eyes[k].Until < CurTime() then table.remove(Ev.Eyes, k) else AddOriginToPVS(Ev.Eyes[k].Pos) end
	end
end)
timer.Create("TW_Evidence", 1, 0, function()
	-- A dedicated server films only on a LAN test server: a public one would be driving a stranger's screen.
	if not (liveCvar and liveCvar:GetBool()) or (game.IsDedicated() and not GetConVar("sv_lan"):GetBool()) then return end
	local names = file.Find("tw_evidence/req/*.txt", "DATA")
	if not names or #names == 0 then return end
	file.CreateDir("tw_evidence/out")
	local host = player.GetHumans()[1]
	for k = 1, math.min(#names, Ev.MAX_PER_SECOND) do
		local name = names[k]
		local line = file.Read("tw_evidence/req/" .. name, "DATA")
		file.Delete("tw_evidence/req/" .. name)
		local req, why = Ev.Parse(name, line)
		if not req then
			MsgN("[TW-live] evidence refused (" .. tostring(why) .. "): " .. name)
		elseif req.Kind == "s" then
			file.Write("tw_evidence/out/" .. req.Id .. ".json", util.TableToJSON(Ev.State(), true))
		elseif IsValid(host) then
			if not sent[host] then host:SendLua('include("tw/dev/cl_live_sees.lua")') sent[host] = true end
			local parts = { "tw_live_cl_evidence", req.Id }
			for _, a in ipairs(req.Args) do parts[#parts + 1] = tostring(a) end
			local a = req.Args
			if a[1] == "cam" then Ev.Eyes[#Ev.Eyes + 1] = { Pos = Vector(a[2], a[3], a[4]), Until = CurTime() + 8 } end
			timer.Simple(2.5, function() if IsValid(host) then host:ConCommand(table.concat(parts, " ")) end end)
		end
	end
end)
