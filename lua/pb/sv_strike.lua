-- Fire support a side buys with supply, fired by its own vehicles (nothing off-map): a barrage is a fire mission for
-- up to TASK_GUNS of its gun vehicles within TASK_REACH of the mark (u.Mission: their guns shell the point while they
-- can see it and have no live target, sv_unit_sense.lua), and a smoke screen is laid by up to TASK_SMOKERS vehicles
-- with smoke launchers within SMOKE_REACH firing them toward the mark (Unit:PopSmoke). Nobody able to: nothing bought.
-- When a general launches an assault (sv_general_think.lua t.Strike), the commander buys what pays for itself: a smoke
-- screen on the objective's side of the approach whenever enemies are there, and a barrage on the objective when a
-- share of the enemy's worth there (HE_SHARE) beats its price and no friend stands in the impact area. Every blast in PB goes through PB.Blast
-- (an ACF explosion, so armour, spall and crews are ACF's own; a plain blast without ACF). Screens block every PB sight
-- line (vehicles: Unit:CanSee; soldiers: Inf.ATVisible) while they stand.

PB.Strike = PB.Strike or {}
local S = PB.Strike
S.Screens = S.Screens or {} -- { X, Y, Z, R, Until, Ent }: smoke (Until) and placed cover (Ent, sv_fort.lua)
S.KINDS = {
	he = { Cost = 120, Radius = 600, Life = 25, Delay = 0 },
	smoke = { Cost = 40, Radius = 700, Life = 35, Delay = 0, Back = 0.4, BackMax = 1400 },
}
S.TASK_GUNS, S.TASK_REACH, S.TASK_SMOKERS, S.SMOKE_REACH, S.NADE_REACH = 4, 7000, 3, 2500, 600

--- Up to N live vehicles of Base itself in Units within Reach of Pos (2D) for which Want(u) holds, nearest first.
function S.Pick(base, pos, units, n, reach, want)
	local out, r2 = {}, reach * reach
	for _, u in ipairs(units) do
		if u.Alive and u.Pos and u.Base == base and not u.Fake and want(u) then
			local d = (u.Pos.x - pos.x) ^ 2 + (u.Pos.y - pos.y) ^ 2
			if d < r2 then out[#out + 1] = u u.PickD = d end
		end
	end
	table.sort(out, function(a, b) return a.PickD < b.PickD end)
	for i = #out, n + 1, -1 do out[i] = nil end
	return out
end
local function HasGun(u) return IsValid(u.Gun1) end
local function HasSmoke(u) return u.Ctrl and u.Ctrl.GunsSmoke and next(u.Ctrl.GunsSmoke) ~= nil end
local HE_SHARE, FRIEND_PAD = 0.25, 300

--- One explosion of Filler kg at Pos, credited to Attacker (an entity; the world when gone) through Inflictor.
function PB.Blast(pos, filler, attacker, inflictor)
	attacker = IsValid(attacker) and attacker or game.GetWorld()
	local ok = ACF and ACF.Damage and ACF.Damage.createExplosion and ACF.Damage.Objects and pcall(function()
		ACF.Damage.createExplosion(pos, filler, filler * 1.2, {}, ACF.Damage.Objects.DamageInfo(attacker, inflictor or attacker))
	end)
	if not ok then util.BlastDamage(IsValid(inflictor) and inflictor or attacker, attacker, pos, 400, 400) end
	if PB.Fort and PB.Fort.Wreck then PB.Fort.Wreck(pos, PB.Fort.BREAK_R) end -- concrete cover does not survive a direct hit
end

--- PB.Blast seen and heard: an explosion effect at Pos, then the blast (grenades, satchel charges, mines).
function PB.Boom(pos, filler, attacker)
	local fx = EffectData()
	fx:SetOrigin(pos)
	util.Effect("Explosion", fx, true, true)
	PB.Blast(pos, filler, attacker)
end

--- A screen of radius R at Pos for Life s from Now.
function S.Screen(pos, r, life, now)
	S.Screens[#S.Screens + 1] = { X = pos.x, Y = pos.y, Z = pos.z, R = r, Until = now + life }
end

--- A sight blocker of radius R at X, Y, Z that stands while Ent is valid.
function S.Block(x, y, z, r, ent)
	S.Screens[#S.Screens + 1] = { X = x, Y = y, Z = z, R = r, Until = math.huge, Ent = ent }
end

--- Whether the segment A-B passes through a standing screen (expired screens and lost cover are dropped here) or an
--- ACF smoke cloud (smoke rounds and launchers, anyone's: ACF.TraceSmoke).
function S.Blocks(a, b, now)
	if ACF and ACF.TraceSmoke and ACF.TraceSmoke(a, b) then return true end
	local list = S.Screens
	local n = #list
	if n == 0 then return false end
	now = now or CurTime()
	local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
	local l2 = dx * dx + dy * dy + dz * dz
	for i = n, 1, -1 do
		local s = list[i]
		if now >= s.Until then
			table.remove(list, i)
		else
			local px, py, pz = s.X - a.x, s.Y - a.y, s.Z - a.z
			local t = l2 > 0 and math.min(1, math.max(0, (px * dx + py * dy + pz * dz) / l2)) or 0
			local ex, ey, ez = px - dx * t, py - dy * t, pz - dz * t
			if ex * ex + ey * ey + ez * ez < s.R * s.R then
				if not s.Ent or IsValid(s.Ent) then return true end
				table.remove(list, i) -- lost cover is checked only where it would block
			end
		end
	end
	return false
end

local function FriendNear(base, x, y, r)
	local r2 = r * r
	for _, u in ipairs(PB.Units.List) do
		if u.Alive and u.Pos and u.Base == base and (u.Pos.x - x) ^ 2 + (u.Pos.y - y) ^ 2 < r2 then return true end
	end
	for _, sq in ipairs(PB.Infantry and PB.Infantry.All() or {}) do
		if sq.Base == base and sq.Pos and (sq.Pos.x - x) ^ 2 + (sq.Pos.y - y) ^ 2 < r2 then return true end
	end
	return false
end

local function Ground(x, y, z)
	local tr = util.TraceLine({ start = Vector(x, y, z + 600), endpos = Vector(x, y, z - 1200), mask = MASK_SOLID_BRUSHONLY })
	return tr.Hit and tr.HitPos or Vector(x, y, z)
end

function S.Smoke(pos, k)
	-- Three stacks across the screen: the cloud players see is the one the AI cannot see through.
	S.Screen(Vector(pos.x, pos.y, pos.z + 150), k.Radius, k.Life, CurTime())
	for i = -1, 1 do
		local e = ents.Create("env_smokestack")
		if IsValid(e) then
			e:SetPos(Ground(pos.x + i * k.Radius * 0.45, pos.y, pos.z))
			e:SetKeyValue("InitialState", "1")
			e:SetKeyValue("SmokeMaterial", "particle/SmokeStack.vmt")
			e:SetKeyValue("rendercolor", "190 190 185")
			e:SetKeyValue("renderamt", "255")
			e:SetKeyValue("BaseSpread", "220") e:SetKeyValue("SpreadSpeed", "40") e:SetKeyValue("Speed", "40")
			e:SetKeyValue("StartSize", "250") e:SetKeyValue("EndSize", "420") e:SetKeyValue("Rate", "28") e:SetKeyValue("JetLength", "500")
			e:Spawn()
			e:Activate()
			e:Fire("TurnOff", "", k.Life - 4)
			SafeRemoveEntityDelayed(e, k.Life + 6)
		end
	end
end

--- Buys (Free: without paying) fire support Kind for Base at Pos (a Vector) from its own vehicles. Returns how many
--- were tasked, or false when the base cannot pay or none can do it.
function S.Call(base, kind, pos, now, free)
	local k = S.KINDS[kind]
	if not (k and IsValid(base) and (free or base:GetPoints() >= k.Cost)) then return false end
	now = now or CurTime()
	local units = PB.Units.List or {}
	local crew = kind == "smoke" and S.Pick(base, pos, units, S.TASK_SMOKERS, S.SMOKE_REACH, HasSmoke)
		or S.Pick(base, pos, units, S.TASK_GUNS, S.TASK_REACH, HasGun)
	if #crew == 0 and kind == "smoke" then -- no launcher vehicle near: squads within a throw of the mark use grenades
		local thrown, r2 = 0, S.NADE_REACH * S.NADE_REACH
		for _, sq in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do
			if thrown >= 2 then break end
			if sq.Base == base and not sq.Bailed and sq.Pos and (sq.Pos.x - pos.x) ^ 2 + (sq.Pos.y - pos.y) ^ 2 < r2 then
				for _, n in ipairs(sq.Members or {}) do
					if IsValid(n) and not n.PB_AT then
						if PB.Infantry.ThrowSmoke(n, pos) then thrown = thrown + 1 end
						break
					end
				end
			end
		end
		if thrown == 0 then return false end
		if not free then base:SetPoints(base:GetPoints() - k.Cost) end
		return thrown
	end
	if #crew == 0 then return false end
	if not free then base:SetPoints(base:GetPoints() - k.Cost) end
	if net and net.Broadcast then -- every player's war map shows it (cl_warmap.lua) until it is over
		net.Start(PB.Net.Strike)
		net.WriteUInt(kind == "he" and 1 or 2, 2)
		net.WriteFloat(pos.x) net.WriteFloat(pos.y)
		net.WriteUInt(math.min(k.Radius, 4095), 12)
		net.WriteUInt(math.min(math.ceil(k.Delay + (k.Life or k.Spread)), 255), 8)
		net.Broadcast()
	end
	for _, u in ipairs(crew) do
		if kind == "smoke" then
			local dx, dy = pos.x - u.Pos.x, pos.y - u.Pos.y
			local l = math.max(math.sqrt(dx * dx + dy * dy), 1)
			u.ThreatDir, u.NextSmoke = Vector(dx / l, dy / l, 0), 0 -- its launchers face the mark
			u:PopSmoke(now)
		else
			u.Mission = { Point = Vector(pos.x, pos.y, pos.z + 30), Until = now + k.Life }
		end
	end
	return #crew
end

--- How many live vehicles hostile to Base stand within R of Pos (2D), and their centre.
function S.Raiders(base, pos, r, units)
	local r2, sx, sy, sz, n = r * r, 0, 0, 0, 0
	for _, u in ipairs(units) do
		if u.Alive and u.Pos and u.Base ~= base and PB.BasesHostile(base, u.Base) and (u.Pos.x - pos.x) ^ 2 + (u.Pos.y - pos.y) ^ 2 < r2 then
			sx, sy, sz, n = sx + u.Pos.x, sy + u.Pos.y, sz + u.Pos.z, n + 1
		end
	end
	if n == 0 then return 0 end
	return n, sx / n, sy / n, sz / n
end

--- Defensive fire for a side's zone at Pos (radius R): the centre of the enemy vehicles inside it, or nil when there
--- are none or any of the side's own vehicles (Units) or squads stand within the barrage's reach of them.
function S.DefendAt(base, pos, r, units, squads)
	local n, sx, sy, sz = S.Raiders(base, pos, r, units)
	if n == 0 then return nil end
	local pad = S.KINDS.he.Radius + FRIEND_PAD
	local p2 = pad * pad
	for _, u in ipairs(units) do
		if u.Alive and u.Pos and u.Base == base and (u.Pos.x - sx) ^ 2 + (u.Pos.y - sy) ^ 2 < p2 then return nil end
	end
	for _, sq in ipairs(squads) do
		if sq.Base == base and sq.Pos and (sq.Pos.x - sx) ^ 2 + (sq.Pos.y - sy) ^ 2 < p2 then return nil end
	end
	return sx, sy, sz
end

-- A held zone under attack draws a barrage at most once per DEFEND_EVERY s; enemy vehicles within ALARM_R of a base
-- warn its side's players (chat and a HUD banner, NW2 PB_Alarm = until) at most once per ALARM_EVERY s.
S.DEFEND_EVERY, S.ALARM_R, S.ALARM_EVERY = 60, 3000, 90
local defendAt = setmetatable({}, { __mode = "k" })
local alarmAt = setmetatable({}, { __mode = "k" })
function S.Defend(now)
	for _, base in ipairs(PB.NotifySide and PB.ActiveBases and PB.ActiveBases() or {}) do
		if IsValid(base) and now >= (alarmAt[base] or 0) then
			local raiders = S.Raiders(base, base:GetPos(), S.ALARM_R, PB.Units.List)
			if raiders > 0 then
				alarmAt[base] = now + S.ALARM_EVERY
				PB.NotifySide(base, "Our base is under attack: " .. raiders .. " enemy vehicle" .. (raiders > 1 and "s" or "") .. " inside the perimeter!", Color(255, 80, 60))
				for _, sidePlayer in ipairs(PB.SidePlayers(base)) do sidePlayer:SetNW2Float("PB_Alarm", now + 15) end
			end
		end
	end
	local squads = PB.Infantry and PB.Infantry.All() or {}
	for _, zone in ipairs(PB.Zones and PB.Zones.All() or {}) do
		local owner = zone:GetOwnerBase()
		if IsValid(owner) and now >= (defendAt[zone] or 0) and owner:GetPoints() >= S.KINDS.he.Cost then
			local atX, atY, atZ = S.DefendAt(owner, zone:GetPos(), zone:GetRadius(), PB.Units.List, squads)
			if atX and S.Call(owner, "he", Vector(atX, atY, atZ), now) then
				defendAt[zone] = now + S.DEFEND_EVERY
				if PB.Notify then PB.Notify(owner:GetFactionName() .. " shells the attackers at " .. zone:GetZoneName() .. ".", owner:GetColorObj()) end
			end
		end
	end
end
timer.Create("PB_StrikeDefend", 5, 0, function() if PB.CV.Enabled:GetBool() then S.Defend(CurTime()) end end)

-- Forward observers: a squad that sees a hostile vehicle worth a barrage (Price >= the HE cost) within OBS_R calls its
-- own side's guns on it (S.Call, the guns must be in reach), when no friend is inside the blast and the side keeps
-- OBS_RESERVE supply; at most once per OBS_EVERY s per side.
S.OBS_R, S.OBS_EVERY, S.OBS_RESERVE = 2500, 45, 150
local obsAt = setmetatable({}, { __mode = "k" })

--- The most valuable hostile vehicle of Units Squad sees (Sees(from, to)) within OBS_R, or nil.
function S.ObserveTarget(squad, units, hostile, sees)
	local best, radiusSq, from = nil, S.OBS_R * S.OBS_R, squad.Pos
	for _, unit in ipairs(units) do
		if unit.Alive and unit.Pos and (unit.Price or 0) >= S.KINDS.he.Cost and (not best or unit.Price > best.Price) and hostile(squad.Base, unit.Base)
			and (unit.Pos.x - from.x) ^ 2 + (unit.Pos.y - from.y) ^ 2 < radiusSq and sees(from, unit.Pos) then best = unit end
	end
	return best
end

local EYE = Vector(0, 0, 64)
local function Sees(fromPos, toPos)
	return not util.TraceLine({ start = fromPos + EYE, endpos = toPos + EYE, mask = MASK_SOLID_BRUSHONLY }).Hit and not S.Blocks(fromPos + EYE, toPos + EYE)
end

function S.Observe(now)
	local cost = S.KINDS.he.Cost
	for _, squad in ipairs(PB.Infantry and PB.Infantry.All() or {}) do
		local base = squad.Base
		if squad.Pos and not squad.Bailed and IsValid(base) and now >= (obsAt[base] or 0) and base:GetPoints() >= cost + S.OBS_RESERVE then
			local target = S.ObserveTarget(squad, PB.Units.List, PB.BasesHostile, Sees)
			if target and not FriendNear(base, target.Pos.x, target.Pos.y, S.KINDS.he.Radius + FRIEND_PAD) and S.Call(base, "he", Vector(target.Pos.x, target.Pos.y, target.Pos.z), now) then
				obsAt[base] = now + S.OBS_EVERY
				if PB.NotifySide then PB.NotifySide(base, "Spotters call our guns on an enemy " .. tostring(target.Role or "vehicle") .. ".", base:GetColorObj()) end
			end
		end
	end
end
timer.Create("PB_StrikeObserve", 10, 0, function() if PB.CV.Enabled:GetBool() then S.Observe(CurTime()) end end)

--- A player of a side calls strike Kind at Pos (the war map): paid from that side's supply, one call per
--- PLAYER_COOLDOWN s per player. False (and why) when refused.
S.PLAYER_COOLDOWN = 20
local lastCall = setmetatable({}, { __mode = "k" })
function S.PlayerCall(ply, kind, pos, now)
	if not S.KINDS[kind] then return false, "Unknown strike." end
	local ownBase = PB.PlayerBase and PB.PlayerBase(ply)
	if not IsValid(ownBase) then return false, "Join a side first (hold C, PB Command)." end
	now = now or CurTime()
	if now - (lastCall[ply] or -1e9) < S.PLAYER_COOLDOWN then return false, "The guns are still reloading." end
	local free = (ply.PB_FreeStrikes or 0) > 0 -- banked by a kill streak (sv_campaign.lua C.Streak)
	if not free and ownBase:GetPoints() < S.KINDS[kind].Cost then return false, "Not enough supply (" .. S.KINDS[kind].Cost .. ")." end
	if not S.Call(ownBase, kind, pos, now, free) then
		return false, kind == "smoke" and "No vehicle with smoke launchers, nor a squad within a throw, is near enough to screen it." or "None of your side's guns is in range of that spot."
	end
	if free then
		ply.PB_FreeStrikes = ply.PB_FreeStrikes - 1
		if ply.SetNW2Int then ply:SetNW2Int("PB_Free", ply.PB_FreeStrikes) end
	end
	lastCall[ply] = now
	return true
end

if concommand then
	concommand.Add("pb_strike", function(ply, _, args)
		local x, y, z = tonumber(args and args[2]), tonumber(args and args[3]), tonumber(args and args[4])
		if not (IsValid(ply) and x and y and z and math.abs(x) < 1e5 and math.abs(y) < 1e5 and math.abs(z) < 1e5) then return end
		local kind = args[1]
		local ok, reason = S.PlayerCall(ply, kind, Vector(x, y, z))
		if PB.NotifyPlayer then
			PB.NotifyPlayer(ply, ok and (kind == "he" and "Fire mission: your side's guns in range shell it wherever they can see it." or "Nearby vehicles fire their smoke launchers toward it.") or reason, ok and Color(130, 230, 140) or nil)
		end
	end, nil, "pb_strike <he|smoke> x y z: buy a strike there for your side.")
end

--- The commander's purchase for a launched assault: Strike = { X, Y, Z (objective), Value (enemy worth there), RX, RY
--- (where the wave comes from) }. Returns { he = bool, smoke = bool } for what was bought.
function S.Decide(base, strike, now)
	local got = {}
	if not (strike and (strike.Value or 0) > 0) then return got end
	local deltaX, deltaY = (strike.RX or strike.X) - strike.X, (strike.RY or strike.Y) - strike.Y
	local distance = math.sqrt(deltaX * deltaX + deltaY * deltaY)
	local smokeKind = S.KINDS.smoke
	if distance > 1 then
		local back = math.min(smokeKind.BackMax, distance * smokeKind.Back)
		got.smoke = S.Call(base, "smoke", Vector(strike.X + deltaX / distance * back, strike.Y + deltaY / distance * back, strike.Z), now)
	end
	local heKind = S.KINDS.he
	if strike.Value * HE_SHARE >= heKind.Cost and not FriendNear(base, strike.X, strike.Y, heKind.Radius + FRIEND_PAD) then
		got.he = S.Call(base, "he", Vector(strike.X, strike.Y, strike.Z), now)
	end
	if (got.he or got.smoke) and PB.Notify and base.GetFactionName then
		MsgN("[PB] " .. base:GetFactionName() .. ": " .. (got.he and "barrage" or "") .. (got.he and got.smoke and " and " or "") .. (got.smoke and "smoke screen" or "") .. " on the assault")
	end
	return got
end
