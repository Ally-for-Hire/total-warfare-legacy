-- Choice log (dev only): every bullet shot at a living body, what TW.Predict said, and whether it hit. It watches the
-- same engine hooks for players and AI and changes nothing. Off until tw_choice_log 1; rows go to
-- data/tw_live/choices.txt, read by dev/tools/choice_report.py.
TW.ChoiceLog = TW.ChoiceLog or {}
local L = TW.ChoiceLog
local C = TW.Cascade
local CV = CreateConVar("tw_choice_log", "0", 0, "Log each shot's predicted and actual hit to data/tw_live/choices.txt.")
local FILE, REACH, MAXROWS, WRITE = "tw_live/choices.txt", 8192, 200000, 2
local Width = Vector(8, 8, 8)
local Down = -Width
L.Pending, L.Lines, L.Rows = L.Pending or {}, L.Lines or {}, L.Rows or 0

local function Living(e) return e:IsPlayer() or e:IsNPC() or e:IsNextBot() end

-- The body aimed at: the nearest one the aim line passes through, else the one it misses by the smallest angle.
local function AimedAt(shooter, src, dir)
	local best, bestMiss, bestDist
	for _, e in ipairs(ents.FindAlongRay(src, src + dir * REACH, Down, Width)) do
		if e ~= shooter and IsValid(e) and Living(e) and e:Health() > 0 then
			local rel = e:WorldSpaceCenter() - src
			local dist, ahead = rel:Length(), rel:Dot(dir)
			if ahead > 1 then
				local mins, maxs = e:WorldSpaceAABB()
				local miss = math.max(0, (rel - dir * ahead):Length() - (maxs.x - mins.x) * 0.5) / dist
				if not best or miss < bestMiss or (miss == bestMiss and dist < bestDist) then best, bestMiss, bestDist = e, miss, dist end
			end
		end
	end
	return best
end

local function Write()
	if #L.Lines == 0 then return end
	file.CreateDir("tw_live")
	file.Append(FILE, table.concat(L.Lines))
	L.Lines = {}
end

-- One tick later every hit of the shot has landed: close the rows.
local function Close()
	local waiting = L.Pending
	L.Pending = {}
	for _, r in ipairs(waiting) do
		if #L.Lines == 0 then timer.Simple(WRITE, function() C.Try("choice log write", Write) end) end
		L.Lines[#L.Lines + 1] = string.format("%.2f\t%s\t%s\t%s\t%d\t%.4f\t%.0f\t%.2f\t%.4f\t%d\t%s\n",
			r.at, game.GetMap(), r.who, r.item, r.num, r.spread, r.range, r.seen, r.p, r.hit and 1 or 0, r.what)
	end
end

local function Shot(ent, data)
	if L.Rows >= MAXROWS or not data.Src or not data.Dir or not IsValid(ent) then return end
	local shooter = IsValid(data.Attacker) and data.Attacker or ent
	if not Living(shooter) then shooter = shooter:GetOwner() end
	if not IsValid(shooter) or not Living(shooter) then return end
	local dir = (shooter.TW_AimDir or data.Dir):GetNormalized() -- what was aimed (tw_soldier.lua, SourceTV)
	local target = AimedAt(shooter, data.Src, dir)
	if not target then return end
	local own = shooter.TW_AimSpread
	local sx, sy, num = own or data.Spread and data.Spread.x or 0, own or data.Spread and data.Spread.y or 0, data.Num or 1
	local p, seen = TW.Predict.Hit(data.Src, dir, sx, sy, num, target, shooter)
	local held = shooter.GetActiveWeapon and shooter:GetActiveWeapon()
	L.Rows = L.Rows + 1
	if #L.Pending == 0 then timer.Simple(0, function() C.Try("choice log close", Close) end) end
	L.Pending[#L.Pending + 1] = { at = CurTime(), who = shooter:GetClass(), shooter = shooter, target = target,
		item = IsValid(held) and held:GetClass() or string.format("dmg%g", data.Damage or 0), num = num, spread = sx,
		range = data.Src:Distance(target:WorldSpaceCenter()), seen = seen, p = p, what = target:GetClass() }
end

local function Damaged(target, dmg)
	if #L.Pending == 0 or not dmg:IsBulletDamage() then return end
	local attacker = dmg:GetAttacker()
	for _, r in ipairs(L.Pending) do
		if r.target == target and r.shooter == attacker then r.hit = true end
	end
end

-- Observers only: nothing is returned, so the bullet and the damage pass untouched.
local function Arm()
	if CV:GetBool() then
		hook.Add("EntityFireBullets", "TW_ChoiceLog", function(ent, data) C.Try("choice log shot", Shot, ent, data) end)
		hook.Add("EntityTakeDamage", "TW_ChoiceLog", function(target, dmg) C.Try("choice log hit", Damaged, target, dmg) end)
	else
		hook.Remove("EntityFireBullets", "TW_ChoiceLog")
		hook.Remove("EntityTakeDamage", "TW_ChoiceLog")
		Write()
	end
end
cvars.AddChangeCallback("tw_choice_log", function() C.Try("choice log arm", Arm) end, "TW_ChoiceLog")
Arm()
