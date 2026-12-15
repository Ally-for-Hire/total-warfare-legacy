-- Someone comes to find you (dev/VISION.md: "a player can step in, and it notices"). A player who arrives on a map with no
-- war finds one begun. The side with the best reason sends a patrol to where he stands; its leader says why (sv_reason.lua),
-- and his side holds its fire until he has said it, then the usual rules return. Once per map load: ending the war never
-- brings it back. tw_arrive 0: nothing starts by itself.
if not SERVER then return end

TW.Arrive = TW.Arrive or {}
local A = TW.Arrive
local IsValid, CurTime, ipairs, math = IsValid, CurTime, ipairs, math

local CV = CreateConVar("tw_arrive", "1", FCVAR_ARCHIVE, "1 = a war starts by itself when you arrive on a map (singleplayer or the listen host), and a patrol comes to see who you are. 2 = for bots and dedicated servers too, with a log (testing).", 0, 2)

A.SETTLE, A.NAV_WAIT, A.GIVE_UP = 5, 90, 240 -- s: stand in the world, then wait for navigation, then stop trying
A.PARLEY, A.GRACE, A.STAY = 150, 10, 30     -- s: fire held for the walk over; after the words; the patrol lingers
A.PATROL, A.REPATH, A.STOP_SHORT = 4, 400, 160 -- men; u he may move before they turn; u short of him they halt
A.NEAR_MIN, A.NEAR_MAX = 1100, 3200          -- u from him a patrol already in the field may set out from
A.HOLDS, A.BLOOD, A.TRACE = 1.5, 3, 5       -- see PickBase; s between progress lines in the test log
local RINGS = { 1200, 1600, 2400, 3000 } -- nearest first: a far spot means a long walk round
local TURNS = { 0, 0.6, -0.6, 1.3, -1.3, 2.2, -2.2, math.pi } -- radians off the line to home, nearest home first
-- A.Guest = { Ply, Since, Started }; A.Visit = { Ply, Base, Squad, Until, Spoke }; A.Done once this map.

local function Log(fmt, ...) if CV:GetInt() >= 2 then TW.MsgN("[TW] arrive: " .. string.format(fmt, ...)) end end

local function Welcome(ply)
	if not (GAMEMODE and GAMEMODE.IsSandboxDerived) then return false end -- another gamemode's rules are its own
	if CV:GetInt() >= 2 then return true end
	return not ply:IsBot() and (game.SinglePlayer() or ply:IsListenServerHost())
end

local function HolderAt(pos)
	local atlas = TW.Atlas
	local history, world = atlas and atlas.History, atlas and atlas.World
	if not (history and world) then return nil end
	local cell = atlas.CellOf(world.Grid, pos.x, pos.y)
	local house = cell and world.Land[cell] and history.Present[world.Land[cell]]
	return house and history.Houses[house] and history.Houses[house].Name
end

--- The side that sends: the nearest, but one whose ground he stands on counts as HOLDS times nearer and one with blood
--- to settle with him as BLOOD times nearer. Creatures send nobody: they have no words.
function A.PickBase(ply)
	local at, holder = ply:GetPos(), HolderAt(ply:GetPos())
	local best, bestScore
	for _, base in ipairs(TW.ActiveBases()) do
		local kind = TW.Infantry.Kinds[TW.Infantry.KindFor(base)]
		if not (kind and kind.Swarm) then
			local name = base:GetFactionName()
			local record = TW.Acquaint and TW.Acquaint.Of(ply, name)
			local score = base:GetPos():Distance(at) / (record and record.Killed > 0 and A.BLOOD or 1) / (name == holder and A.HOLDS or 1)
			if not bestScore or score < bestScore then best, bestScore = base, score end
		end
	end
	return best
end

-- Where nobody watches a man appear. Out of sight: unseen by the Players rule and behind something from his eyes. Behind:
-- at his back (more than 100 degrees from where he looks), for open ground where nothing hides anyone.
local function Unseen(ply, pos, behind)
	if behind then
		local to, look = pos - ply:EyePos(), ply:EyeAngles():Forward()
		to.z, look.z = 0, 0
		return to:GetNormalized():Dot(look:GetNormalized()) < -0.17
	end
	if TW.SoldierWatched and TW.SoldierWatched(pos) then return false end
	return util.TraceLine({ start = ply:EyePos(), endpos = pos + Vector(0, 0, 56), mask = MASK_VISIBLE, filter = ply }).Hit
end

--- A walkable, connected point he is not watching, on the way from Base, or nil (the patrol then marches from home).
function A.PickSpot(ply, base)
	local nav = TW.Nav
	if not (nav and nav.Ready and nav.Nearest) then return nil end
	local at = ply:GetPos()
	local here = nav.Nearest(at)
	if not here then return nil end
	local to = base:GetPos() - at
	local home = math.atan2(to.y, to.x)
	for _, ring in ipairs(RINGS) do
		for _, behind in ipairs({ false, true }) do
			for _, turn in ipairs(TURNS) do
				local point = at + Vector(math.cos(home + turn) * ring, math.sin(home + turn) * ring, 0)
				local node = nav.Nearest(point, nav.Comp[here])
				local pos = node and nav.Pos[node]
				if pos then
					local d = pos:Distance(at)
					if d >= A.NEAR_MIN and d <= A.NEAR_MAX and Unseen(ply, pos, behind) then return pos end
				end
			end
		end
	end
end

local function March(visit, now)
	local squad, at = visit.Squad, visit.Ply:GetPos()
	local from = IsValid(squad.Members[1]) and squad.Members[1]:GetPos() or at
	local back = from - at
	back.z = 0
	local goal = back:Length() > A.STOP_SHORT and at + back:GetNormalized() * A.STOP_SHORT or at
	squad.StageUntil = nil -- the planners leave a staged squad alone (sv_infantry.lua SetOrder), and so must we to re-aim it
	TW.Infantry.SetOrder(squad, { Type = "sweep", Pos = goal, Stage = true, Visit = visit.Ply, Known = visit.Known }, now)
	squad.StageUntil = visit.Until
	visit.Aim = at
end

local function Send(ply, now)
	local inf = TW.Infantry
	if not (inf and TW.CV.Infantry:GetBool()) then A.Done = true return end
	if TW.JobRunning("inf_warmup") or TW.JobRunning("atlas") then return end
	local base = A.PickBase(ply)
	if not base then return end
	local spot = A.PickSpot(ply, base)
	local visit = { Ply = ply, Base = base, Until = now + A.PARLEY }
	visit.Known = TW.Acquaint ~= nil and TW.Acquaint.Of(ply, base:GetFactionName()) ~= nil
	A.Visit = visit -- the parley opens before the men exist, so they are not born hostile to him
	local squad = inf.SpawnSquad(base, spot, "rifle", A.PATROL)
	if not squad then A.Visit = nil return end
	visit.Squad, squad.Visit = squad, ply
	March(visit, now)
	Log("%s sends %d to %s from %s, %d u away, at t=%.0f", base:GetFactionName(), #squad.Members, ply:Nick(),
		spot and "the field" or "home", squad.Members[1]:GetPos():Distance(ply:GetPos()), now)
end

function A.Close(why)
	local visit = A.Visit
	if not visit then return end
	A.Visit, A.Done = nil, true
	local squad = visit.Squad
	if squad then squad.Visit, squad.StageUntil = nil, visit.Spoke and CurTime() + A.STAY or nil end
	Log("visit over: %s", why)
end

local function Follow(visit, now)
	local squad, ply = visit.Squad, visit.Ply
	if not (squad and IsValid(ply) and IsValid(visit.Base) and #squad.Members > 0) then return A.Close("lost") end
	if now > visit.Until then return A.Close(visit.Spoke and "said" or "never reached him") end
	if visit.Spoke then return end
	if TW.Attacked(ply, visit.Base) then return A.Close("he fired first") end
	if ply:GetPos():Distance(visit.Aim) > A.REPATH then March(visit, now) end
	if now >= (visit.NextTrace or 0) and IsValid(squad.Members[1]) then
		local man = squad.Members[1]
		visit.NextTrace = now + A.TRACE
		Log("t=%.0f patrol %d u off, order=%s, fighting=%s, speed=%.0f", now, man:GetPos():Distance(ply:GetPos()),
			squad.Order and squad.Order.Visit and "visit" or tostring(squad.Order and squad.Order.Type),
			tostring(man.GetEnemy and IsValid(man:GetEnemy()) or false), man.GetVelocity and man:GetVelocity():Length() or 0)
	end
end

function A.Think()
	if CV:GetInt() == 0 or not TW.CV.Enabled:GetBool() then A.Close("off") return end
	local now = CurTime()
	if A.Visit then return Follow(A.Visit, now) end
	local guest = A.Guest
	if A.Done or not guest then return end
	local ply = guest.Ply
	if not IsValid(ply) then A.Guest = nil return end
	local waited = now - guest.Since
	if waited > A.GIVE_UP then A.Done = true Log("gave up after %d s", waited) return end
	if waited < A.SETTLE or not ply:Alive() or ply:GetObserverMode() ~= OBS_MODE_NONE then return end
	if #TW.ActiveBases() > 0 then return Send(ply, now) end
	if guest.Started then return end
	local nav = TW.Nav
	if not (nav and nav.Ready and not (nav.Stale and nav.Stale())) and waited < A.NAV_WAIT then return end
	guest.Started = true
	Log("no war on this map: starting one at t=%.0f", now)
	TW.War.Start(ply, { sides = 2 }, true)
end

--- Whether Base is holding its fire for Ply. Until the words are said no side shoots the newcomer; for the moment after
--- them, the side that said them. A side he has attacked holds nothing.
function A.Parley(ply, base)
	local visit = A.Visit
	return visit ~= nil and base ~= nil and not visit.Judging and visit.Ply == ply and (not visit.Spoke or visit.Base == base)
		and CurTime() < visit.Until and not TW.Attacked(ply, base)
end

--- Whether his patrol is still on its way: until then nobody else greets him.
function A.Awaited(ply)
	local visit = A.Visit
	return visit ~= nil and visit.Ply == ply and not visit.Spoke and CurTime() < visit.Until
end

--- What the rules say of him once the parley is over.
function A.WouldHunt(ply, base)
	local visit = A.Visit
	if visit then visit.Judging = true end
	local hunted = TW.PlayerHostileTo(ply, base)
	if visit then visit.Judging = nil end
	return hunted
end

--- The patrol's leader has said his words (sv_reason.lua).
function A.Spoke(squad)
	local visit = A.Visit
	if not (visit and visit.Squad == squad) then return end
	local now = CurTime()
	squad.Visit, squad.StageUntil = nil, now + A.STAY
	visit.Spoke, visit.Until = now, now + A.GRACE
	Log("words said at t=%.0f", now)
end

hook.Add("PlayerInitialSpawn", "TW_Arrive", function(ply)
	if A.Done or A.Guest and IsValid(A.Guest.Ply) or CV:GetInt() == 0 or not Welcome(ply) then return end
	A.Guest = { Ply = ply, Since = CurTime() }
end)
hook.Add("PostCleanupMap", "TW_Arrive", function() A.Visit, A.Done = nil, true end)
timer.Create("TW_Arrive", 1, 0, A.Think)
