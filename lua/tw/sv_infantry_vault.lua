-- Low walls, fences and barricades (after sv_infantry_horde_move.lua): a body that stands still with somewhere to go
-- vaults what is in front of it, walks round what is too tall, and past that is freed as a stalled creature is (H.Escape:
-- water, its own side in the way, wedged). Soldiers are watched here (tw_soldier.lua Think); creatures use the vault too.
local IsValid, Vector, util, math = IsValid, Vector, util, math

TW.Horde = TW.Horde or {}
local H = TW.Horde

H.VAULT_MAX = 112 -- u: the tallest fence a man gets himself over
local KNEES, REACH, STEP = { 10, 30 }, 48, 8
local PAST, DROP_MAX = { 40, 68, 100 }, 220
local EVERY, STILL, TRY_AT, ROUND_AT, FREE_EVERY = 0.4, 14, 2, 3, 8 -- checks: still (u), vault, walk round, free
local SIDES, AROUND = { 90, 180, 280 }, 100
local VAULT_GAP = 6 -- s between one body's vaults
local HOP = 150 -- u/s off a comrade's head
local THIN_MINS, THIN_MAXS = Vector(-8, -8, 0), Vector(8, 8, 20)

local Line = { mask = MASK_NPCSOLID, output = {} }
local Box = { mask = MASK_NPCSOLID, mins = THIN_MINS, maxs = THIN_MAXS, output = {} }

local function Solid(out)
	local e = out.Entity
	return out.Hit and not (e and IsValid(e) and (e.TW_Squad or e:IsPlayer())) -- a body is not an obstacle to climb
end
-- A vehicle is not a wall: nobody vaults at one or lands on one (boarding is sv_infantry_board.lua's).
local function Vehicle(e)
	for _ = 1, 8 do
		if not (e and IsValid(e)) then return false end
		if e.GetClass and e:GetClass() == "acf_baseplate" or e.IsVehicle and e:IsVehicle() then return true end
		e = e.GetParent and e:GetParent()
	end
	return false
end
local function Trace(data, from, to, me)
	data.start, data.endpos, data.filter = from, to, me
	if data == Box then util.TraceHull(data) else util.TraceLine(data) end
	return data.output
end

--- What a vault from From toward Aim needs: the landing spot past the obstacle and the height to clear, or nil when
--- there is nothing low enough there, or nowhere to land.
function H.VaultPlan(me, from, aim, maxH)
	local dx, dy = aim.x - from.x, aim.y - from.y
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then return end
	dx, dy = dx / len, dy / len
	local at
	for _, knee in ipairs(KNEES) do
		local out = Trace(Line, Vector(from.x, from.y, from.z + knee), Vector(from.x + dx * REACH, from.y + dy * REACH, from.z + knee), me)
		if Solid(out) then
			if Vehicle(out.Entity) then return end
			at = out.Fraction * REACH
			break
		end
	end
	if not at then return end
	for h = 24, maxH, STEP do
		local over = from.z + h
		if Solid(Trace(Line, Vector(from.x, from.y, from.z + 40), Vector(from.x, from.y, over + 48), me)) then return end -- roofed
		for _, past in ipairs(PAST) do
			local x, y = from.x + dx * (at + past), from.y + dy * (at + past)
			if not Solid(Trace(Box, Vector(from.x, from.y, over), Vector(x, y, over), me)) then
				local down = Trace(Line, Vector(x, y, over), Vector(x, y, from.z - DROP_MAX), me)
				if down.Hit and not down.StartSolid and down.HitNormal.z > 0.7 and not Vehicle(down.Entity) then
					local land = Vector(x, y, down.HitPos.z)
					local body = Trace(Box, Vector(x, y, land.z + 6), Vector(x, y, land.z + 48), me)
					if not body.StartSolid and not Solid(body) then return land, over + 6 end
				end
			end
		end
	end
end

--- Vaults what stands between From and Aim. True when it started.
function H.Vault(npc, from, aim, now, maxH)
	if now < (npc.TW_VaultAt or 0) then return false end -- never to and fro over one wall
	local land, over = H.VaultPlan(npc, from, aim, maxH or H.VAULT_MAX)
	if not land then return false end
	H.Climb(npc, from, land, now, over)
	npc.TW_Vaults, npc.TW_VaultAt = (npc.TW_Vaults or 0) + 1, now + VAULT_GAP
	return true
end

--- Too tall to get over: along it, to the nearer side from which the way on is open. True when it set off.
function H.Round(npc, from, aim, now)
	local dx, dy = aim.x - from.x, aim.y - from.y
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then return false end
	dx, dy = dx / len, dy / len
	local first = (npc.TW_Rounded or npc:EntIndex()) % 2 == 0 and 1 or -1
	local z = from.z + 30
	for _, side in ipairs(SIDES) do
		for _, sign in ipairs({ first, -first }) do
			local x, y = from.x - dy * side * sign, from.y + dx * side * sign
			if not Solid(Trace(Box, Vector(from.x, from.y, z), Vector(x, y, z), npc)) and not Solid(Trace(Box, Vector(x, y, z), Vector(x + dx * AROUND, y + dy * AROUND, z), npc)) then
				npc.Detour, npc.DetourUntil = { Vector(x, y, from.z), Vector(x + dx * AROUND, y + dy * AROUND, from.z) }, now + 2 + side / 80
				npc.TW_Rounded, npc.StillSince = (npc.TW_Rounded or npc:EntIndex()) + 1, nil
				return true
			end
		end
	end
	return false
end

--- Where a body is steering now: its route's next step, else the goal.
local function Aim(npc)
	local way = npc.TW_Way
	return way and (way.Aim or way.Steps and way.Steps[way.I]) or npc.Goal
end

-- A man who came down on another's head (a drop, a leap, a climb) hops off, away from him. True when he did.
local function Off(npc)
	local under = npc.GetGroundEntity and npc:GetGroundEntity()
	if not (under and IsValid(under) and under.TW_Squad) then return false end
	local from, at = under:GetPos(), npc:GetPos()
	local dx, dy = at.x - from.x, at.y - from.y
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then dx, dy, len = 1, 0, 1 end
	npc.loco:Jump()
	npc.loco:SetVelocity(Vector(dx / len * HOP, dy / len * HOP, 60))
	return true
end

--- A soldier's think: standing still with somewhere to go, he vaults, goes round, and is freed.
function H.Soldier(npc, now)
	if H.Calm then H.Calm(npc, now) end
	if npc.TW_SqueezeUntil and now >= npc.TW_SqueezeUntil then npc.TW_SqueezeUntil = nil npc:SetSolidMask(MASK_NPCSOLID) end
	if now < (npc.TW_MoveAt or 0) or npc.TW_Ride or npc.TW_Seat or npc.TW_Scale then return end
	npc.TW_MoveAt = now + EVERY
	if Off(npc) then return end
	local goal = npc.Goal
	if not goal then npc.TW_Still = nil return end
	if IsValid(npc.Enemy) then npc.TW_Still = 0 return end -- in a fight he keeps his cover and does not climb it
	local from = npc:GetPos()
	local last = npc.TW_Last
	npc.TW_Last = from
	if not last or from:DistToSqr(last) > STILL * STILL or from:DistToSqr(goal) < 100 * 100 then npc.TW_Still = 0 return end
	local held = (npc.TW_Still or 0) + 1
	npc.TW_Still = held
	if held < TRY_AT then return end
	local way = npc.TW_Way
	if way and (way.Climb or way.JumpAt) then return end
	local aim = Aim(npc)
	if held == TRY_AT or held == ROUND_AT + 2 then
		if H.Vault(npc, from, aim, now) or H.Vault(npc, from, goal, now) then npc.TW_Still = 0 end
	elseif held == ROUND_AT then
		H.Round(npc, from, aim, now)
	elseif held % FREE_EVERY == 0 then
		npc.TW_Head = { Tries = held / FREE_EVERY + 1 }
		H.Escape(npc, from, goal, now)
	end
end
