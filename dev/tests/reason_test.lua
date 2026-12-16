-- Everyone has a reason (sv_reason_words.lua, sv_reason.lua): what a leader says is true of his order and of the atlas
-- history, and the server names one man per squad, tags him, greets a player once and clears what it wrote.
return function(check, root)
	local saved = { Reason = TW.Reason, Atlas = TW.Atlas, Nemesis = TW.Nemesis, Folk = TW.Folk, Infantry = TW.Infantry, Rules = TW.Rules,
		L = TW.L, Hostile = TW.PlayerHostileTo, FactionData = TW.FactionData, CV = TW.CV }
	local globals = {}
	for _, name in ipairs({ "SERVER", "CreateConVar", "IsValid", "CurTime", "timer", "hook", "util", "player", "MsgN",
		"MASK_BLOCKLOS_AND_NPCS", "OBS_MODE_NONE", "FCVAR_ARCHIVE" }) do globals[name] = _G[name] end
	local print_ = TW.MsgN
	TW.MsgN = function() end
	TW.L = TW.L or function(_, default, ...) return select("#", ...) > 0 and string.format(default, ...) or default end
	TW.Reason, TW.Atlas = nil, nil
	TW.Nemesis = TW.Nemesis or {}
	if not TW.Nemesis.NewOfficer then dofile(root .. "lua/tw/sh_nemesis.lua") end
	dofile(root .. "lua/tw/sh_atlas.lua")
	dofile(root .. "lua/tw/sv_atlas_history.lua")
	dofile(root .. "lua/tw/sv_reason_words.lua")
	local w, a = TW.Reason, TW.Atlas

	-- Doing: the order, in words
	check(w.Doing({ Type = "capture", Goal = "the Iron Gate" }) == "Marching on the Iron Gate", "reason: a capture on the way marches")
	check(w.Doing({ Type = "capture", Goal = "the Iron Gate", Near = true }) == "Taking the Iron Gate", "reason: a capture there takes")
	check(w.Doing({ Type = "sweep", Rule = "search", Goal = "the Ford" }) == "Looking for the enemy near the Ford", "reason: the rule's search says so")
	check(w.Doing({ Type = "retreat", Goal = "home" }) == "Falling back to home", "reason: a retreat falls back")
	check(w.Doing({ Here = "the Ford" }) == "Standing watch at the Ford", "reason: no order is a watch on the spot")
	check(w.Doing({ Type = "garrison" }) == "Going to man a building", "reason: a garrison outside the survey goes to a building")

	-- Past: every sentence comes from a recorded event
	local houses = { { Name = "Combine", Fallen = {} }, { Name = "Rebels", Fallen = { "Captain Vex. Fell at Low Yard." } } }
	local function History(events, holder) return { Houses = houses, Events = events, Years = 16, Present = { holder }, PlaceNames = { "the Red Yard" } } end
	local lost = History({ { Y = 3, K = "battle", P = 1, H = 1, F = 2 } }, 1)
	check(w.Past(lost, {}, 1, "Rebels") == "The Combine took it from us 13 years ago.", "reason: ground lost is remembered by who took it")
	check(w.Past(lost, {}, 1, "Combine") == "We took it from the Rebels 13 years ago.", "reason: the taker remembers the taking")
	local died = History({ { Y = 3, K = "battle", P = 1, H = 1, F = 2 }, { Y = 15, K = "death", P = 1, H = 2, F = 1 } }, 1)
	check(w.Past(died, {}, 1, "Rebels", "Low Yard") == "Captain Vex died there a year ago.", "reason: the dead are named, under the ground's first name")
	check(w.Past(died, {}, 1, "Combine") == "We took it from the Rebels 13 years ago.", "reason: another side's dead are not mine")
	houses[2].Fallen[2] = "Captain Ash, the Limper. Fell at Low Yard."
	check(w.Past(died, {}, 1, "Rebels", "Low Yard") == "Captain Ash, the Limper, died there a year ago.", "reason: a by-name keeps its commas")
	check(w.Past(lost, { { K = "battle", P = 1, H = 2 } }, 1, "Combine") == "The Rebels took it not long ago.", "reason: this server's war outranks the old")
	check(w.Past(History({}, 1), {}, 1, "Rebels") == "The Combine held it before this war.", "reason: a stranger knows only who held it")
	check(w.Past(History({}, nil), {}, 1, "Rebels") == nil, "reason: ground that remembers nothing says nothing")
	check(w.Past(History({}, 1), {}, 1, "Nobody Heard Of") == "The Combine held it before this war.", "reason: a side outside the history still sees the holder")

	-- A real history: every sentence it can give is whole.
	local g = a.Grid(60, 60, 100, -3000, -3000)
	for i = 1, 3600 do
		local x, y = (i - 1) % 60, math.floor((i - 1) / 60)
		local d = math.sqrt((x - 14) ^ 2 + (y - 14) ^ 2)
		g.Z[i], g.Wet[i] = d < 9 and (9 - d) * 55 or 0, x > 40 and y > 42
	end
	local atlas = a.Read(g, "gm_reason")
	local real = a.Write(atlas, { { Name = "Combine", School = "combine", R = 1, G = 2, B = 3 }, { Name = "Rebels", School = "resistance", R = 4, G = 5, B = 6 },
		{ Name = "Civil Protection", School = "combine", R = 7, G = 8, B = 9 } }, a.Hash("gm_reason"))
	local said, whole, named = 0, true, 0
	for place in ipairs(atlas.Places) do
		for _, house in ipairs(real.Houses) do
			local line = w.Past(real, {}, place, house.Name, atlas.Places[place].Name)
			if line then
				said = said + 1
				if line:find("died there") and not line:find("One of our") then named = named + 1 end
				whole = whole and line:sub(-1) == "." and not line:find("%%") and line:sub(1, 1) == line:sub(1, 1):upper()
			end
		end
	end
	check(said >= #atlas.Places and whole, "reason: a written history gives whole sentences about its ground (" .. said .. ")")
	check(named > 0, "reason: a written history's dead are found by name")

	check(w.Greet({ Nick = "Ally", Hostile = true, Kills = 3, Doing = "Taking it" }) == "Ally. 3 of mine are dead because of you.", "reason: blood is remembered")
	check(w.Greet({ Nick = "Ally", Doing = "Marching on the Ford" }) == "Ally. Good timing. We are marching on the Ford.", "reason: a friend is told the errand")
	check(w.Greet({ Nick = "Ally", Hostile = true, Doing = "x" }) == "Ally, is it? Turn around. This is our ground.", "reason: a stranger in the way is warned")

	-- The server: one tagged man per squad, one greeting, and nothing left behind
	local now, hooks, think, hostile = 100, {}, nil, false
	SERVER, FCVAR_ARCHIVE, OBS_MODE_NONE, MASK_BLOCKLOS_AND_NPCS = true, 128, 0, 1
	local value = 1
	CreateConVar = function() return { GetInt = function() return value end } end
	IsValid = function(v) return v ~= nil and v.Gone ~= true end
	CurTime = function() return now end
	timer = { Create = function(_, _, _, fn) think = fn end }
	hook = { Add = function(name, _, fn) hooks[name] = fn end }
	util = { TraceLine = function() return { Hit = false } end }
	local function Man(x, model)
		local m = { NW = {}, Sounds = {}, hp = 40, at = Vector(x, 0, 0) }
		function m:Health() return self.hp end
		function m:GetPos() return self.at end
		function m:GetNoDraw() return false end
		function m:GetModel() return model or "models/police.mdl" end
		function m:SetNW2String(k, v) self.NW[k] = v end
		function m:EmitSound(s) self.Sounds[#self.Sounds + 1] = s end
		return m
	end
	local ply = Man(100)
	function ply:Alive() return true end
	function ply:Nick() return "Ally\n%s" end
	function ply:SteamID64() return "1" end
	function ply:EyePos() return self.at end
	function ply:GetObserverMode() return 0 end
	function ply:IsPlayer() return true end
	player = { GetHumans = function() return { ply } end, GetAll = function() return { ply } end }
	local base = { GetFactionName = function() return "Rebels" end, GetColorObj = function() return { r = 4, g = 5, b = 6 } end }
	local officer, other = Man(0, "models/humans/group03/female_01.mdl"), Man(50)
	local squad = { Base = base, Officer = officer, Members = { officer, other }, Order = { Type = "capture", Pos = Vector(5000, 0, 0) } }
	local swarm = { Base = base, Swarm = true, Members = { Man(0) } }
	officer.TW_Squad, other.TW_Squad = squad, squad
	TW.Infantry = { Squads = { squad, swarm } }
	TW.Folk = { Of = function(man) return { Name = man.Name or "Varr" } end }
	TW.Nemesis = { Field = {}, School = function() return "resistance" end }
	TW.Rules = { Now = { Purposes = { Rebels = "raid" } } }
	TW.Atlas, TW.FactionData = nil, nil
	TW.CV = { Enabled = { GetBool = function() return true end }, Reason = { GetInt = function() return value end } }
	TW.PlayerHostileTo = function() return hostile end
	dofile(root .. "lua/tw/sv_reason.lua")

	think()
	check(officer.NW.TW_Tag == "Sergeant Varr\n4 5 6\nMarching on that ground\nThey have what we need.", "reason: the officer wears name, side, errand and reason")
	check(not other.NW.TW_Tag and not swarm.Members[1].NW.TW_Tag, "reason: one man per squad speaks, and creatures not at all")
	check(officer.NW.TW_Said == "1\nAlly %s. Good timing. We are marching on that ground.", "reason: a player in sight is greeted by name, his name kept as text")
	check(officer.Sounds[1] == "vo/npc/female01/hi01.wav", "reason: a woman greets in a woman's voice")
	now = now + 30
	think()
	check(#officer.Sounds == 1, "reason: the same man does not greet again within minutes")

	hooks.TW_NPCKilled(other, ply)
	other.hp, officer.hp, squad.Members = 0, 0, { other }
	local third = Man(60)
	third.TW_Squad, third.hp, third.Name = squad, 40, "Oss"
	squad.Members = { third }
	hostile, now = true, now + 30
	think()
	check(officer.NW.TW_Tag == "" and third.NW.TW_Tag and third.NW.TW_Tag:find("Sergeant Oss"), "reason: a dead leader's tag is cleared and the next man leads")
	check(third.NW.TW_Said and third.NW.TW_Said:find("One of mine is dead because of you", 1, true) ~= nil, "reason: the next man knows what you did")

	value = 0
	think()
	check(third.NW.TW_Tag == "" and third.NW.TW_Said == "", "reason: tw_reason 0 takes every tag down")

	-- The client: it draws what the man carries, only where he can be seen
	local old = {}
	for _, name in ipairs({ "CreateClientConVar", "EyePos", "EyeVector", "EyeAngles", "Angle", "ents", "LocalPlayer", "FrameTime",
		"MASK_VISIBLE", "cam", "util", "timer", "hook", "CurTime", "IsValid" }) do old[name] = _G[name] end
	local approach, empty, holo, ui, camera = math.Approach, table.Empty, TW.Holo, TW.UI, TW.Cam
	math.Approach = function(_, target) return target end
	table.Empty = function(t) for k in pairs(t) do t[k] = nil end end
	local scan, draw, drawn, blocked, clock = nil, nil, {}, false, 10
	CreateClientConVar = function() return { GetBool = function() return true end } end
	EyePos = function() return Vector(0, 0, 64) end
	EyeVector = function() return Vector(1, 0, 0) end
	EyeAngles = function() return { y = 0 } end
	Angle = function() return {} end
	FrameTime = function() return 1 end
	CurTime = function() return clock end
	MASK_VISIBLE = 1
	LocalPlayer = function() return {} end
	IsValid = function(v) return v ~= nil end
	cam = { Start3D2D = function() end, End3D2D = function() end }
	util = { TraceLine = function() return { Hit = blocked } end }
	timer = { Create = function(_, _, _, fn) scan = fn end }
	hook = { Add = function(_, _, fn) draw = fn end }
	TW.Cam = nil
	TW.UI = { C = { Bright = { r = 255, g = 255, b = 255 } } }
	TW.Holo = { LIGHT = { 1, 2, 3 }, Calm = function() return true end, Handover = function() return 1 end, Flicker = function() return 1 end,
		PanelScale = function() return 0.1 end, Text = function(text, _, _, y) drawn[#drawn + 1] = { text, y } end }
	local men = {}
	ents = { FindByClass = function() return men end }
	local function Soldier(x, tag)
		local m = { NW = { TW_Tag = tag }, at = Vector(x, 0, 0) }
		function m:GetNW2String(k, d) return self.NW[k] or d end
		function m:GetPos() return self.at end
		function m:OBBMaxs() return Vector(16, 16, 72) end
		function m:IsDormant() return false end
		function m:GetNoDraw() return false end
		function m:Health() return 40 end
		function m:EntIndex() return x end
		return m
	end
	local function Frame()
		drawn = {}
		scan()
		draw(false, false, false)
		local out = {}
		for _, d in ipairs(drawn) do out[#out + 1] = d[1] end
		return table.concat(out, "|")
	end
	TW.ClientCV = { ReasonTags = { GetBool = function() return true end } }
	dofile(root .. "lua/tw/cl_reason.lua")
	local tag = "Sergeant Varr\n4 5 6\nMarching on the Ford\nCaptain Vex, who never learned to wait, died there a year ago."
	men = { Soldier(300, tag) }
	check(Frame() == "SERGEANT VARR|Marching on the Ford|Captain Vex, who never learned to wait, died|there a year ago.", "reason: the tag draws name, errand and wrapped reason")
	men[1].NW.TW_Said = "1\nAlly. Turn around."
	check(Frame() == "SERGEANT VARR|Marching on the Ford|Ally. Turn around.", "reason: what he says takes the reason's place")
	clock = 30
	check(Frame():find("died|there", 1, true) ~= nil, "reason: and the reason returns after he has said it")
	men[1].NW.TW_Nem = "officer-1"
	check(Frame():sub(1, 8) == "Marching", "reason: a near commander keeps his own nameplate, no second name")
	blocked = true
	check(Frame() == "", "reason: nothing is drawn through walls")
	blocked = false
	men = { Soldier(-300, tag), Soldier(9000, tag), Soldier(300, "") }
	check(Frame() == "", "reason: nothing behind you, far off or untagged")
	men = {}
	for i = 1, 9 do men[i] = Soldier(100 * i, "Man " .. i .. "\n1 1 1\nWaiting\n") end
	local shown = Frame()
	check(select(2, shown:gsub("MAN", "")) == 5 and shown:find("MAN 1") ~= nil and shown:find("MAN 9") == nil, "reason: the nearest five, no more")
	math.Approach, table.Empty, TW.Holo, TW.UI, TW.Cam = approach, empty, holo, ui, camera
	for _, name in ipairs({ "CreateClientConVar", "EyePos", "EyeVector", "EyeAngles", "Angle", "ents", "LocalPlayer", "FrameTime",
		"MASK_VISIBLE", "cam", "util", "timer", "hook", "CurTime", "IsValid" }) do _G[name] = old[name] end

	for _, name in ipairs({ "SERVER", "CreateConVar", "IsValid", "CurTime", "timer", "hook", "util", "player", "MsgN",
		"MASK_BLOCKLOS_AND_NPCS", "OBS_MODE_NONE", "FCVAR_ARCHIVE" }) do _G[name] = globals[name] end
	TW.Reason, TW.Atlas, TW.Nemesis, TW.Folk, TW.Infantry, TW.Rules = saved.Reason, saved.Atlas, saved.Nemesis, saved.Folk, saved.Infantry, saved.Rules
	TW.L, TW.PlayerHostileTo, TW.FactionData, TW.CV = saved.L, saved.Hostile, saved.FactionData, saved.CV
	TW.MsgN = print_
end
