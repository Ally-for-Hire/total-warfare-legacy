-- The battle cam's war reporter (news desk: sv_battlecam.lua). While someone watches, every shot, hit and death is
-- noted where it happened. Nearby ones pool into one fight, filmed at their weighted middle and named for who is really
-- shooting and who is being hit. It fades in seconds, so the show does not film a fight that is over. It also files the
-- marks down any story with nothing moving by it. Live fights between men come from sv_battlecam_clash.lua.
local Cam = TW.Cam
local K = Cam.KIND

local JOIN2, HALF, MAX_SPOTS, SHOW_AT, SHOWN, LIVE_S = 900 * 900, 4, 40, 4, 5, 5 -- a spot is live for LIVE_S after its last shot
local WEIGHT = { Shot = 1, Hit = 3, Down = 8 }
Cam.Spots = Cam.Spots or {} -- id -> { X, Y, Z, Heat, At, Sides = { name -> { Shot, Hit, Down, Dealt, Color } } }
Cam.SpotId = Cam.SpotId or 0

local function BaseOf(ent)
	if not IsValid(ent) then return nil end
	local squad, unit = ent.TW_Squad, ent.TW_Unit
	local base = squad and squad.Base or unit and unit.Base or ent.TW_Base
	return IsValid(base) and base or nil
end

local function Fade(spot, now)
	if now <= spot.At then return end
	local keep = 0.5 ^ ((now - spot.At) / HALF)
	spot.Heat, spot.At = spot.Heat * keep, now
	for _, side in pairs(spot.Sides) do
		side.Shot, side.Hit, side.Down, side.Dealt = side.Shot * keep, side.Hit * keep, side.Down * keep, side.Dealt * keep
	end
end

local function Side(spot, base)
	local name = base:GetFactionName()
	local side = spot.Sides[name]
	if not side then
		side = { Shot = 0, Hit = 0, Down = 0, Dealt = 0, Color = base.GetColorObj and base:GetColorObj() or nil }
		spot.Sides[name] = side
	end
	return side
end

Cam.BaseOf = BaseOf

-- Notes a "Shot" by, or a "Hit" or "Down" on, one of base's at pos; `by` is the side that did it.
local function Note(kind, pos, base, by)
	local now = CurTime()
	local found, count, weakest = nil, 0, nil
	for id, spot in pairs(Cam.Spots) do
		count = count + 1
		local dx, dy = spot.X - pos.x, spot.Y - pos.y
		if dx * dx + dy * dy < JOIN2 then found = spot break end
		if not weakest or spot.Heat < Cam.Spots[weakest].Heat then weakest = id end
	end
	if not found then
		if count >= MAX_SPOTS then Cam.Spots[weakest] = nil end
		Cam.SpotId = Cam.SpotId + 1
		found = { X = pos.x, Y = pos.y, Z = pos.z, Heat = 0, At = now, Sides = {} }
		Cam.Spots[Cam.SpotId] = found
	end
	Fade(found, now)
	found.Last = now
	local weight = WEIGHT[kind]
	local share = weight / (found.Heat + weight)
	found.X, found.Y, found.Z = found.X + (pos.x - found.X) * share, found.Y + (pos.y - found.Y) * share, found.Z + (pos.z - found.Z) * share
	found.Heat = found.Heat + weight
	local side = Side(found, base)
	side[kind] = side[kind] + 1
	if by and by ~= base then
		local other = Side(found, by)
		other.Dealt = other.Dealt + 1
	end
end

-- The side names with something in `a` or `b`, most first.
local function Ranked(spot, a, b)
	local names = {}
	for name, side in pairs(spot.Sides) do
		if side[a] + side[b] > 0.05 then names[#names + 1] = name end
	end
	table.sort(names, function(first, second)
		local f, s = spot.Sides[first], spot.Sides[second]
		if f[a] + f[b] ~= s[a] + s[b] then return f[a] + f[b] > s[a] + s[b] end
		return first < second
	end)
	return names
end

local function Words(spot)
	local attackers, hurt = Ranked(spot, "Shot", "Dealt"), Ranked(spot, "Hit", "Down")
	local lead, title = attackers[1], nil
	if #attackers >= 2 then
		title = lead .. " and " .. attackers[2] .. " trading fire"
	elseif lead then
		local victim = hurt[1] ~= lead and hurt[1] or hurt[2]
		title = victim and (lead .. " attacking " .. victim) or (lead .. " opening fire")
	else
		title = (hurt[1] or "") .. " under attack"
	end
	local down, shots = 0, 0
	for _, side in pairs(spot.Sides) do down, shots = down + side.Down, shots + side.Shot end
	local sub = down > 0.3 and (math.ceil(down - 0.2) .. " down") or shots <= 0.05 and "Hand to hand"
		or spot.Heat >= 25 and "Heavy fire" or "Shots fired"
	local side = spot.Sides[lead or hurt[1]]
	return title, sub, side and side.Color
end

Cam.Note = Note

--- Adds the hottest fights to the stories.
function Cam.Hotspots(list, now)
	local hot = {}
	for id, spot in pairs(Cam.Spots) do
		Fade(spot, now)
		if spot.Heat < 1 then Cam.Spots[id] = nil
		elseif spot.Heat >= SHOW_AT and now - (spot.Last or -99) < LIVE_S then hot[#hot + 1] = id end
	end
	table.sort(hot, function(a, b) return Cam.Spots[a].Heat > Cam.Spots[b].Heat end)
	for i = 1, math.min(#hot, SHOWN) do
		local spot = Cam.Spots[hot[i]]
		local title, sub, color = Words(spot)
		Cam.Story(list, K.Fight, "action:" .. hot[i], math.min(99, 45 + spot.Heat * 1.5), Vector(spot.X, spot.Y, spot.Z), title, sub, color)
	end
end

--- True when there is fighting within reach of pos.
function Cam.Hot(pos)
	for _, spot in pairs(Cam.Spots) do
		local dx, dy = spot.X - pos.x, spot.Y - pos.y
		if spot.Heat >= SHOW_AT and dx * dx + dy * dy < JOIN2 then return true end
	end
	return false
end

local MOVING2 = 900 * 900

-- Where something is moving or firing now.
local function Movers(now)
	local movers = {}
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		for _, man in ipairs(squad.Members) do
			if IsValid(man) and man:Health() > 0 and man:GetVelocity():LengthSqr() > 40 * 40 then movers[#movers + 1] = man:GetPos() end
		end
	end
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		local plate = unit.Alive and unit.Baseplate
		if IsValid(plate) and plate:GetVelocity():LengthSqr() > 60 * 60 then movers[#movers + 1] = plate:GetPos() end
	end
	for _, spot in pairs(Cam.Spots) do
		if now - (spot.Last or -9) < 3 then movers[#movers + 1] = { x = spot.X, y = spot.Y } end
	end
	return movers
end

--- The camera does not dwell on what lies still: a story with nothing happening by it drops to the bottom.
function Cam.Settle(list, now)
	local movers = Movers(now)
	for _, story in ipairs(list) do
		if not (story.Fresh or story.Kind == K.Move) then
			local busy = false
			for _, at in ipairs(movers) do
				local dx, dy = at.x - story.Pos.x, at.y - story.Pos.y
				if dx * dx + dy * dy < MOVING2 then busy = true break end
			end
			if not busy then story.Score = math.min(story.Score, Cam.STILL) end
		end
	end
end

-- Reads only: every hook returns nothing, so shots and damage go on exactly as before.
hook.Add("EntityFireBullets", "TW_BattleCamAction", function(ent, data)
	if not next(Cam.Watchers) then return end
	local base = BaseOf(ent) or BaseOf(data.Attacker)
	if base and data.Src then Note("Shot", data.Src, base) end
	if base and Cam.Did then
		Cam.Did(ent, "Shot")
		Cam.Did(data.Attacker, "Shot")
	end
end)
hook.Add("PostEntityTakeDamage", "TW_BattleCamAction", function(ent, damage, took)
	if not (took and next(Cam.Watchers)) then return end
	local base = BaseOf(ent)
	if base then Note("Hit", ent:GetPos(), base, BaseOf(damage:GetAttacker())) end
	if base and Cam.Did then
		Cam.Did(ent, "Hit")
		Cam.Did(damage:GetAttacker(), "Shot") -- a blade or a claw fires no bullet
	end
end)
hook.Add("TW_NPCKilled", "TW_BattleCamAction", function(npc, attacker)
	if not next(Cam.Watchers) then return end
	local base = BaseOf(npc)
	if base then Note("Down", npc:GetPos(), base, BaseOf(attacker)) end
end)
