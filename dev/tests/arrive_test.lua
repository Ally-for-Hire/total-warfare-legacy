-- Someone comes to find you (sv_arrive.lua, sv_acquaint.lua, sv_reason_words.lua): a war begins by itself once, a patrol
-- is sent to the guest with its side's fire held until it has spoken, and what a side remembers of him is bounded.
return function(check, root)
	local saved = {}
	for _, name in ipairs({ "Arrive", "Acquaint", "Reason", "Atlas", "Infantry", "War", "Nav", "ActiveBases", "PlayerHostileTo",
		"Attacked", "SoldierWatched", "JobRunning", "CV", "L", "MsgN" }) do saved[name] = TW[name] end
	local globals = {}
	for _, name in ipairs({ "SERVER", "FCVAR_ARCHIVE", "OBS_MODE_NONE", "MASK_VISIBLE", "GAMEMODE", "CreateConVar", "IsValid",
		"CurTime", "timer", "hook", "util", "file", "game", "Vector" }) do globals[name] = _G[name] end

	local vValue = {}
	vValue.__index = vValue
	local function Vec(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vValue) end
	vValue.__add = function(a, b) return Vec(a.x + b.x, a.y + b.y, a.z + b.z) end
	vValue.__sub = function(a, b) return Vec(a.x - b.x, a.y - b.y, a.z - b.z) end
	vValue.__mul = function(a, n) return Vec(a.x * n, a.y * n, a.z * n) end
	function vValue:Length() return math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2) end
	function vValue:DistToSqr(o) return (self - o):Length() ^ 2 end
	function vValue:Distance(o) return (self - o):Length() end
	function vValue:GetNormalized() return self * (1 / self:Length()) end
	function vValue:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
	Vector = Vec

	local now, hooks, think, cv, watched = 0, {}, nil, 1, false
	SERVER, FCVAR_ARCHIVE, OBS_MODE_NONE, MASK_VISIBLE = true, 128, 0, 1
	GAMEMODE = { IsSandboxDerived = true }
	CreateConVar = function() return { GetInt = function() return cv end } end
	IsValid = function(v) return v ~= nil and v.Gone ~= true end
	CurTime = function() return now end
	timer = { Create = function(name, _, _, fn) if name == "TW_Arrive" then think = fn end end,
		Exists = function() return false end, Remove = function() end }
	hook = { Add = function(event, id, fn) hooks[event .. ":" .. id] = fn end }
	util = { TraceLine = function() return { Hit = true } end, JSONToTable = function() return nil end, TableToJSON = function() return "{}" end }
	file = { Size = function() return -1 end, Read = function() return nil end, Write = function() end, CreateDir = function() end }
	game = { SinglePlayer = function() return true end }
	TW.L = function(_, default, ...) return select("#", ...) > 0 and string.format(default, ...) or default end
	TW.MsgN = function() end

	local attacked, bases, started, order, spawnedParley = false, {}, 0, nil, nil
	TW.Atlas = nil
	TW.CV = { Enabled = { GetBool = function() return true end }, Infantry = { GetBool = function() return true end } }
	TW.JobRunning = function() return false end
	TW.ActiveBases = function() return bases end
	TW.Attacked = function() return attacked end
	TW.SoldierWatched = function() return watched end
	TW.PlayerHostileTo = function(ply, base) return not TW.Arrive.Parley(ply, base) end

	local ply = { At = Vec(0, 0, 0), Bot = false }
	function ply:IsBot() return self.Bot end
	function ply:IsListenServerHost() return true end
	function ply:Alive() return true end
	function ply:GetObserverMode() return 0 end
	function ply:GetPos() return self.At end
	function ply:EyePos() return self.At + Vec(0, 0, 64) end
	function ply:EyeAngles() return { Forward = function() return Vec(1, 0, 0) end } end
	function ply:Nick() return "Ally" end
	function ply:SteamID64() return "76561198000000001" end

	local function Base(name, x, swarm)
		return { Name = name, Swarm = swarm, GetPos = function() return Vec(x, 0, 0) end, GetFactionName = function() return name end }
	end
	TW.War = { Start = function() started = started + 1 end }
	TW.Infantry = {
		Kinds = { men = {}, brood = { Swarm = true } },
		KindFor = function(base) return base.Swarm and "brood" or "men" end,
		SpawnSquad = function(base, pos)
			spawnedParley = TW.Arrive.Parley(ply, base)
			local man = { GetPos = function() return pos or base:GetPos() end }
			return { Base = base, Members = { man, man }, From = pos }
		end,
		SetOrder = function(squad, o) if (squad.StageUntil or 0) <= now or o.Stage then squad.Order, order = o, o end end,
	}
	-- a ring of walkable nodes around any asked point, all one component
	TW.Nav = { Ready = true, Pos = {}, Comp = {}, Nearest = function(p)
		local n = #TW.Nav.Pos + 1
		TW.Nav.Pos[n], TW.Nav.Comp[n] = Vec(p.x, p.y, p.z), 1
		return n
	end }

	TW.Arrive, TW.Acquaint, TW.Reason = nil, nil, nil
	dofile(root .. "lua/tw/sv_acquaint.lua")
	TW.CV = TW.CV or {}
	TW.CV.Arrive = { GetInt = function() return cv end }
	dofile(root .. "lua/tw/sv_arrive.lua")
	dofile(root .. "lua/tw/sv_reason_words.lua")
	local a, q, w = TW.Arrive, TW.Acquaint, TW.Reason
	local join = hooks["PlayerInitialSpawn:TW_Arrive"]

	-- Who is welcomed
	ply.Bot = true
	join(ply)
	check(a.Guest == nil, "arrive: a bot starts nothing")
	ply.Bot = false
	GAMEMODE = {}
	join(ply)
	check(a.Guest == nil, "arrive: another gamemode is left alone")
	GAMEMODE = { IsSandboxDerived = true }
	join(ply)
	check(a.Guest ~= nil, "arrive: the player who arrives is noted")
	a.Guest = { Ply = { Gone = true }, Since = 0 }
	join(ply)
	check(a.Guest.Ply == ply, "arrive: a guest who left does not block the next one")

	-- The war begins by itself, once
	think()
	check(started == 0, "arrive: nothing happens in the first seconds")
	now = a.SETTLE + 1
	think()
	think()
	check(started == 1, "arrive: an empty map gets one war (" .. started .. ")")

	-- The patrol
	bases = { Base("Combine", 4000), Base("Rebels", -6000), Base("Zed", 100, true) }
	now = now + 1
	think()
	local visit = a.Visit
	check(visit ~= nil and visit.Base == bases[1], "arrive: the nearest side with words sends, never creatures")
	check(spawnedParley == true, "arrive: its fire is held before its men exist")
	check(order and order.Stage and order.Visit == ply and visit.Squad.Visit == ply, "arrive: the patrol is ordered to him and held to it")
	local d = visit.Squad.From and visit.Squad.From:Length() or 0
	check(d >= a.NEAR_MIN and d <= a.NEAR_MAX, "arrive: it sets out from the field, not on top of him (" .. math.floor(d) .. ")")
	check(order.Pos:Distance(ply.At) < a.STOP_SHORT + 1, "arrive: it halts short of him")
	check(a.Parley(ply, bases[2]) == true and a.Parley(ply, nil) == false and a.Awaited(ply), "arrive: no side shoots him before the words, and nobody else greets him")
	check(a.WouldHunt(ply, bases[1]) == true and a.Parley(ply, bases[1]) == true, "arrive: what he faces after is judged without ending the parley")
	ply.At = Vec(0, a.REPATH + 50, 0)
	now = now + 1
	think()
	check(order.Pos:Distance(ply.At) < a.STOP_SHORT + 1, "arrive: they follow him when he moves")

	-- The words, then the rules
	a.Spoke(visit.Squad)
	check(visit.Squad.Visit == nil and a.Parley(ply, bases[1]), "arrive: the words are said once and the fire stays held a moment")
	check(a.Parley(ply, bases[2]) == false and not a.Awaited(ply), "arrive: once spoken to, only the speaker's side still holds")
	now = now + a.GRACE + 1
	check(a.Parley(ply, bases[1]) == false, "arrive: then the usual rules return")
	think()
	bases = {}
	now = now + 1
	think()
	check(a.Visit == nil and a.Done and started == 1, "arrive: ending the war never brings it back")

	-- Firing on them ends it at once
	a.Done, a.Visit, bases = false, nil, { Base("Combine", 4000) }
	a.Guest = { Ply = ply, Since = now - a.SETTLE - 1 }
	think()
	attacked = true
	check(a.Parley(ply, bases[1]) == false, "arrive: firing on them ends the parley")
	think()
	check(a.Visit == nil, "arrive: and the visit")
	attacked = false

	-- Nowhere unseen: they march from home
	watched = true
	local back = a.PickSpot(ply, Base("Combine", 4000))
	check(back ~= nil and back.x - ply.At.x < 0, "arrive: in the open they set out only from behind his back")
	watched = false
	local plain = TW.SoldierWatched
	TW.SoldierWatched = function(pos) local to = pos - ply.At return math.abs(to.y) < 500 and to.x > 0 and to.x < 2700 end
	local near = a.PickSpot(ply, Base("Combine", 4000))
	check(near ~= nil and (near - ply.At):Length() < 2000, "arrive: a near spot to one side beats a far one straight ahead (" .. math.floor((near - ply.At):Length()) .. ")")
	TW.SoldierWatched = plain

	-- What a side remembers
	check(q.Of(ply, "Combine") == nil, "acquaint: a stranger is unknown")
	q.Met(ply, "Combine", "the Ford")
	check(q.Of(ply, "Combine").Met == 1 and q.Of(ply, "Combine").Place == "the Ford", "acquaint: a meeting is kept")
	q.Killed(ply, "Combine", "the Red Yard")
	q.Met(ply, "Combine", "the Ford")
	check(q.Of(ply, "Combine").Killed == 1 and q.Of(ply, "Combine").Place == "the Red Yard", "acquaint: blood keeps its place")
	bases = { Base("Rebels", 500), Base("Combine", 1200) }
	check(a.PickBase(ply) == bases[2], "arrive: the side with blood to settle sends first")
	bases = { Base("Rebels", 500), Base("Combine", 9000) }
	check(a.PickBase(ply) == bases[1], "arrive: but not from across the map")
	local clean = q.Clean({ ["p:1"] = { Combine = { Met = 1e308, Killed = -4, Place = "a\nb" }, Bad = 3 }, [5] = {}, ["p:2"] = "x" })
	check(clean["p:1"].Combine.Met == 9999 and clean["p:1"].Combine.Killed == 0 and clean["p:1"].Combine.Place == "a b"
		and clean["p:1"].Bad == nil and clean["p:2"] == nil, "acquaint: a hostile file is cut to bounds")

	-- The words
	check(w.Doing({ Type = "sweep", Visit = true, Goal = "the Ford" }) == "Coming to see who walks the Ford", "reason: a patrol says it comes for the stranger")
	check(w.Doing({ Type = "sweep", Visit = true, Known = true, Who = "Ally" }) == "Coming to find Ally", "reason: a known player is sought by name")
	check(w.Greet({ Nick = "Ally", Visit = "the Ford", Hostile = true }) == "Ally. Word was a stranger walked the Ford. This is our ground. You will not be told twice.", "reason: a stranger is warned once")
	check(w.Greet({ Nick = "Ally", Visit = "the Ford" }) == "Ally. Word was a stranger walked the Ford. Stay out of our way and we will stay out of yours.", "reason: a stranger let be is told so")
	check(w.Greet({ Nick = "Ally", Visit = "x", Known = { Met = 1, Killed = 3, Place = "the Red Yard" } }) == "Ally. 3 of ours did not get up at the Red Yard. You may not remember it. We do.", "reason: the dead are remembered to him")
	check(w.Greet({ Nick = "Ally", Visit = "x", Known = { Met = 2, Killed = 0, Place = "the Ford" } }) == "Ally. We have met, at the Ford. You do not remember, do you?", "reason: a meeting is remembered to him")

	for name, value in pairs(globals) do _G[name] = value end
	for _, name in ipairs({ "Arrive", "Acquaint", "Reason", "Atlas", "Infantry", "War", "Nav", "ActiveBases", "PlayerHostileTo",
		"Attacked", "SoldierWatched", "JobRunning", "CV", "L", "MsgN" }) do TW[name] = saved[name] end
end
