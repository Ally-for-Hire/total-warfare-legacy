-- The battle cam's live fights (news desk: sv_battlecam.lua). Once a second while someone watches, every living man is
-- looked at: enemies within reach of each other are a fight, chained together into one story that keeps its id while
-- the men move. With no fight anywhere, the two nearest enemies about to meet are filmed on one of them, so the show is
-- never pointed at empty ground. The scan is timed (Cam.Scan) and its numbers go to the screen as globals.
local Cam = TW.Cam
local K = Cam.KIND

local REACH2, MAX_MEN, MAX_FIGHTS, NEAR2 = 1500 * 1500, 160, 4, 1200 * 1200
Cam.Men = Cam.Men or {}   -- the men seen by the last scan: { Ent, Base, X, Y, Z }
Cam.Clash = Cam.Clash or {} -- fight key -> { man entity -> true }: who was in it, so the next scan names it the same
Cam.ClashNext = Cam.ClashNext or 0
Cam.Scan = Cam.Scan or { Seconds = 0, Worst = 0, Men = 0, Fights = 0 }

local function Men()
	local men = {}
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		local base = squad.Base
		if IsValid(base) then
			for _, man in ipairs(squad.Members) do
				if #men >= MAX_MEN then return men end
				if IsValid(man) and man:Health() > 0 then
					local at = man:GetPos()
					men[#men + 1] = { Ent = man, Base = base, X = at.x, Y = at.y, Z = at.z }
				end
			end
		end
	end
	return men
end

local function Root(parent, i)
	while parent[i] ~= i do
		parent[i] = parent[parent[i]]
		i = parent[i]
	end
	return i
end

local KEEP2, FOE2 = 1200 * 1200, 2500 * 2500
local RECENT, WALKED2, BETTER = 6, 50 * 50, 40 -- seconds a shot or hit counts; moved since the last scan; to change men
Cam.Anchors = Cam.Anchors or {} -- story id -> the man it follows
Cam.Acted = Cam.Acted or setmetatable({}, { __mode = "k" }) -- entity -> { Shot = when, Hit = when }
Cam.Was = Cam.Was or setmetatable({}, { __mode = "k" })     -- man -> where the last scan saw him

local function Dist2(man, x, y, z) return (man.X - x) ^ 2 + (man.Y - y) ^ 2 + (man.Z - z) ^ 2 end

--- Notes that ent has just fired ("Shot") or been struck ("Hit"): the war reporter calls it (sv_battlecam_action.lua).
function Cam.Did(ent, what)
	if not IsValid(ent) then return end
	local acted = Cam.Acted[ent] or {}
	acted[what], Cam.Acted[ent] = CurTime(), acted
end

-- What there is to see in a man now: fighting, being hit, going somewhere, or (0) nothing.
local function Doing(man, now)
	local acted = Cam.Acted and Cam.Acted[man.Ent]
	if acted and now - (acted.Shot or -99) < RECENT then return 100 end
	if acted and now - (acted.Hit or -99) < RECENT then return 80 end
	local was = Cam.Was[man.Ent]
	if was and Dist2(man, was.x, was.y, was.z) > WALKED2 or man.Ent:GetVelocity():LengthSqr() > 40 * 40 then return 30 end
	return 0
end

-- Each man's nearest enemy in reach (index and squared distance), and his nearest enemy anywhere.
local function Links(men)
	local link, near = {}, {}
	for i, one in ipairs(men) do
		local best, bestD = nil, math.huge
		for j, two in ipairs(men) do
			if one.Base ~= two.Base and TW.BasesHostile(one.Base, two.Base) then
				local d = (one.X - two.X) ^ 2 + (one.Y - two.Y) ^ 2 + ((one.Z - two.Z) * 0.5) ^ 2
				if d < bestD then best, bestD = j, d end
			end
		end
		if best then
			near[i] = { A = i, B = best, D = bestD }
			if bestD < REACH2 then link[i] = { To = best, D = bestD } end
		end
	end
	return link, near
end

-- With no fight anywhere: for each two rival sides, the man on his way who is nearest an enemy of the other. A side that
-- stands still closes on nobody; when nobody anywhere is on his way, the nearest pair is filmed as the lull it is.
local function Quiet(list, men, near, now)
	local pairsOf, order, closest = {}, {}, nil
	for i, pair in pairs(near) do
		local one, two = men[i], men[pair.B]
		if not closest or pair.D < closest.D then closest = pair end
		if Doing(one, now) > 0 then
			local a, b = one.Base:EntIndex(), two.Base:EntIndex()
			local key = math.min(a, b) .. ":" .. math.max(a, b)
			if not pairsOf[key] then order[#order + 1] = key end
			if not pairsOf[key] or pair.D < pairsOf[key].D then pairsOf[key] = pair end
		end
	end
	table.sort(order, function(a, b)
		if pairsOf[a].D ~= pairsOf[b].D then return pairsOf[a].D < pairsOf[b].D end
		return a < b
	end)
	for n = 1, math.min(#order, MAX_FIGHTS) do
		local pair = pairsOf[order[n]]
		local one, two = men[pair.A], men[pair.B]
		local side, color = Cam.SideOf(one.Base)
		local was = Cam.Was[one.Ent]
		local away = was and math.sqrt(Dist2(two, was.x, was.y, was.z)) < math.sqrt(Dist2(two, one.X, one.Y, one.Z)) - 20
		Cam.Story(list, K.Move, "closing:" .. order[n], 20, Vector(one.X, one.Y, one.Z),
			away and (side .. " on the move") or (side .. " closing on " .. Cam.SideOf(two.Base)), "", color, one.Ent, two.Ent)
	end
	if #order == 0 and closest then
		local one, two = men[closest.A], men[closest.B]
		local side, color = Cam.SideOf(one.Base)
		Cam.Story(list, K.Move, "quiet", Cam.STILL, Vector(one.X, one.Y, one.Z), "All quiet", side .. " and " .. Cam.SideOf(two.Base), color, one.Ent, two.Ent)
	end
end

-- The key an old fight had, if this one is mostly the same men; else a new one.
local function KeyFor(members, taken)
	local best, bestShared = nil, 0
	for key, old in pairs(Cam.Clash) do
		if not taken[key] then
			local shared = 0
			for _, man in ipairs(members) do if old[man.Ent] then shared = shared + 1 end end
			if shared > bestShared then best, bestShared = key, shared end
		end
	end
	if best then return best end
	Cam.ClashNext = Cam.ClashNext + 1
	return "clash:" .. Cam.ClashNext
end

--- Adds the live fights to the stories: hostile men in reach of each other, else the nearest pair about to meet.
function Cam.Clashes(list, now)
	local t0 = SysTime()
	local men = Men()
	Cam.Men = men
	local link, near = Links(men)
	local parent, groups = {}, {}
	for i in ipairs(men) do parent[i] = i end
	for i, to in pairs(link) do parent[Root(parent, i)] = Root(parent, to.To) end
	for i in pairs(link) do
		local root = Root(parent, i)
		groups[root] = groups[root] or { Men = {}, Near = nil }
		local group = groups[root]
		group.Men[#group.Men + 1] = men[i]
		group.Men[#group.Men + 1] = men[link[i].To]
		if not group.Near or link[i].D < group.Near.D then group.Near = { A = i, B = link[i].To, D = link[i].D } end
	end
	local fights = {}
	for _, group in pairs(groups) do
		local seen, members, x, y, z = {}, {}, 0, 0, 0
		for _, man in ipairs(group.Men) do
			if not seen[man] then
				seen[man] = true
				members[#members + 1] = man
				x, y, z = x + man.X, y + man.Y, z + man.Z
			end
		end
		fights[#fights + 1] = { Members = members, Near = group.Near, X = x / #members, Y = y / #members, Z = z / #members }
	end
	table.sort(fights, function(a, b)
		if #a.Members ~= #b.Members then return #a.Members > #b.Members end
		return a.X < b.X
	end)
	local kept, taken = {}, {}
	for i = 1, math.min(#fights, MAX_FIGHTS) do
		local fight = fights[i]
		local key = KeyFor(fight.Members, taken)
		taken[key] = true
		local set = {}
		for _, man in ipairs(fight.Members) do set[man.Ent] = true end
		kept[key] = set
		local one, two = men[fight.Near.A], men[fight.Near.B]
		local side, color = Cam.SideOf(one.Base)
		local pos = Vector(fight.X, fight.Y, fight.Z)
		local live = Cam.Hot and Cam.Hot(pos)
		Cam.Story(list, K.Fight, key, 50 + math.min(#fight.Members, 10) * 3 + (live and 15 or 0), pos,
			side .. " against " .. Cam.SideOf(two.Base), #fight.Members .. " men engaged", color, one.Ent, two.Ent)
		list[#list].Fresh = live or nil
	end
	Cam.Clash = kept
	if #fights == 0 then Quiet(list, men, near, now) end
	local took = SysTime() - t0
	local scan = Cam.Scan
	scan.Seconds, scan.Worst, scan.Men, scan.Fights = took, math.max(scan.Worst, took), #men, math.min(#fights, MAX_FIGHTS)
	SetGlobalFloat("TW_CamScan", math.floor(took * 100000 + 0.5) / 100) -- milliseconds, two places
	SetGlobalInt("TW_CamFights", scan.Fights)
end

--- True when a living man stands within 1200 u of pos (as of the last scan): a moment there has something to film.
function Cam.Near(pos)
	for _, man in ipairs(Cam.Men) do
		local dx, dy = man.X - pos.x, man.Y - pos.y
		if dx * dx + dy * dy < NEAR2 then return true end
	end
	return false
end

--- The camera follows somebody, never an average (which can be empty ground or the inside of a wall). They are who the
--- drone is behind; their nearest enemy is what it looks toward. Who: whoever near the story has the most to show, kept
--- to until another has clearly more. A named leader (sv_reason.lua) only breaks a tie. A story whose man is doing
--- nothing is worth no more than a still picture, so the director goes elsewhere.
function Cam.Anchor(list)
	local men, anchors, byEnt, doing = Cam.Men or {}, {}, {}, {}
	local tagged, now = TW.Reason and TW.Reason.Tagged or {}, CurTime()
	for _, man in ipairs(men) do
		if IsValid(man.Ent) then byEnt[man.Ent], doing[man] = man, Doing(man, now) end
	end
	for _, story in ipairs(list) do
		local own = story.Ent
		if story.Kind ~= K.Wreck and not Cam.PEOPLE[story.Kind] and not (IsValid(own) and not byEnt[own]) then
			local at = story.Pos
			local function Show(man) -- nearer the story's place is a little better, a name a little more
				return doing[man] + (tagged[man.Ent] and 10 or 0) - math.sqrt(Dist2(man, at.x, at.y, at.z)) / 100
			end
			local man, best = byEnt[Cam.Anchors[story.Id]], nil
			if man and Dist2(man, at.x, at.y, at.z) >= KEEP2 then man = nil end
			for _, other in ipairs(men) do
				if doing[other] and Dist2(other, at.x, at.y, at.z) < KEEP2 and (not best or Show(other) > Show(best)) then best = other end
			end
			if not man or best and (doing[man] == 0 and doing[best] > 0 or Show(best) > Show(man) + BETTER) then man = best end
			if man then
				anchors[story.Id] = man.Ent
				story.Ent, story.Pos, story.Other = man.Ent, man.Ent:GetPos(), nil
				if doing[man] == 0 then story.Score, story.Fresh = math.min(story.Score, Cam.STILL), nil end
				local near = FOE2
				for _, other in ipairs(men) do
					local d = Dist2(other, man.X, man.Y, man.Z)
					if d < near and other.Base ~= man.Base and TW.BasesHostile(man.Base, other.Base) then story.Other, near = other.Ent, d end
				end
			end
		end
	end
	for _, man in ipairs(men) do
		if IsValid(man.Ent) then Cam.Was[man.Ent] = { x = man.X, y = man.Y, z = man.Z } end
	end
	Cam.Anchors = anchors
end
