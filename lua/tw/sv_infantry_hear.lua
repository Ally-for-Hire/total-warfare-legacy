-- What a squad hears of fire: which squads a round passes (never much past the first thing it hits), what it weighs by
-- the weapon, and where they think it came from (exact only if one of them sees the spot, else a guess kept until one
-- does). Guns report through EntityFireBullets; ACF guns never fire bullets, so ACF_PreFireWeapon stands for them.
if not SERVER then return end

local Inf = TW.Infantry
local H, C, S = Inf.Heat, TW.Cascade, TW.Signal
local IsValid, Vector, ipairs, math = IsValid, Vector, ipairs, math

H.NEAR = 220 -- u off the squad's middle that counts
H.RIFLE_DMG = 8 -- weapon_ar2 (tw_soldier.lua): one round of it weighs 1
H.RIFLE_MM, H.LIGHT, H.HEAVY = 7.62, 0.5, 4 -- proposed (plan, section 4)
H.LOST = 0.15 -- of the range: how far off an unseen shooter is placed (proposed)
local RANGE, EYE = 6000, Vector(0, 0, 64)
local Trace = { mask = MASK_SHOT, output = {} }

function H.Weight(rounds) return math.min(math.max(rounds, H.LIGHT), H.HEAVY) end

--- How far along the line a round is still felt: the first thing it hits, and NEAR beyond.
local function Reach(src, dir, filter)
	Trace.start, Trace.filter = src, filter
	Trace.endpos = Vector(src.x + dir.x * RANGE, src.y + dir.y * RANGE, src.z + dir.z * RANGE)
	util.TraceLine(Trace)
	return Trace.output.Fraction * RANGE + H.NEAR
end

--- A round left Src along the unit vector Dir: every hostile squad it passes within NEAR feels it. filter: what the
--- round starts inside of (the shooter when nil).
function H.Shot(shooter, src, dir, now, weight, filter)
	if S.Kinds.guns then S.Send("guns", src, 1, shooter, nil, now) end -- the shot itself, for anyone in earshot (sv_senses.lua)
	local sent, reach = {}, nil -- one round lands on a patch once; one trace a shot, and only when someone is near the line
	for _, squad in ipairs(Inf.Squads or {}) do
		local at = squad.Pos
		if at and not squad.Swarm then
			local x, y, z = at.x - src.x, at.y - src.y, at.z + 40 - src.z
			local along = x * dir.x + y * dir.y + z * dir.z
			if along > 0 and along < RANGE and x * x + y * y + z * z - along * along < H.NEAR * H.NEAR and not TW.Friendly(shooter, squad.Base) then
				reach = reach or Reach(src, dir, filter or shooter)
				if along <= reach then
					local heard = false
					for _, place in ipairs(sent) do heard = heard or S.Covers("fire", place, at) end
					if not heard then
						sent[#sent + 1] = at
						H.Add(squad, weight or 1, src, now, shooter)
					end
				end
			end
		end
	end
end

local function Sees(squad, spot)
	for _, man in ipairs(squad.Members) do
		if IsValid(man) and man:Health() > 0 and Inf.ATVisible(man:GetPos() + EYE, spot) then return true end
	end
	return false
end

--- Where the squad takes the fire of `who` to come from, fired at `from`. Seen: there. Never seen: a point off by a
--- share of the range, the same one until somebody sees them; seen once, then lost: where they were seen.
function H.Believe(squad, who, from)
	squad.CascadeBelief = squad.CascadeBelief or setmetatable({}, { __mode = "k" })
	local held, key = squad.CascadeBelief, who or S.ANYONE
	if Sees(squad, from) then
		held[key] = from
	elseif not held[key] then
		local turn, off = math.random() * 2 * math.pi, H.LOST * from:Distance(squad.Pos)
		held[key] = Vector(from.x + math.cos(turn) * off, from.y + math.sin(turn) * off, from.z)
	end
	return held[key]
end

local function Bullets(ent, data)
	local src, dir = data and data.Src, data and data.Dir
	if not (src and dir and IsValid(ent)) then return end
	local len = math.sqrt(dir.x * dir.x + dir.y * dir.y + dir.z * dir.z)
	if len <= 0 then return end
	local by = ent.IsWeapon and ent:IsWeapon() and IsValid(ent:GetOwner()) and ent:GetOwner() or ent
	local damage = data.Damage or 0
	if damage <= 0 and data.AmmoType and game and game.GetAmmoID then damage = game.GetAmmoPlayerDamage(game.GetAmmoID(data.AmmoType)) or 0 end
	if damage <= 0 then damage = H.RIFLE_DMG end -- an engine weapon that names no damage: a rifle round
	H.Shot(by, src, { x = dir.x / len, y = dir.y / len, z = dir.z / len }, CurTime(), H.Weight(damage * (data.Num or 1) / H.RIFLE_DMG),
		{ ent, by, data.IgnoreEntity })
end

local function Cannon(gun)
	if not (IsValid(gun) and gun:GetClass() == "acf_gun") then return end -- racks and piledrivers ask this hook too
	local owner = not gun.TW_Unit and gun.CPPIGetOwner and gun:CPPIGetOwner()
	local hull = gun.CFW_GetContraption and gun:CFW_GetContraption()
	local src = gun.Muzzle and gun:LocalToWorld(gun.Muzzle) or gun:GetPos()
	H.Shot(owner and IsValid(owner) and owner or gun, src, gun:GetForward(), CurTime(), H.Weight((gun.Caliber or H.RIFLE_MM) / H.RIFLE_MM),
		hull and hull.BarrelFilter or { gun })
end

local function Hit(ent, dmg)
	local squad = ent.TW_Squad
	if not (squad and dmg:IsBulletDamage()) then return end
	local by = dmg:GetAttacker()
	if IsValid(by) and not TW.Friendly(by, squad.Base) then H.Hurt(squad, by:GetPos(), CurTime(), by) end
end

-- None of these returns anything: the bullets, the damage and ACF's leave to fire stay as they are.
hook.Add("EntityFireBullets", "TW_Heat", function(ent, data) C.Try("EntityFireBullets", Bullets, ent, data) end)
hook.Add("ACF_PreFireWeapon", "TW_Heat", function(gun) C.Try("ACF_PreFireWeapon", Cannon, gun) end)
hook.Add("EntityTakeDamage", "TW_Heat", function(ent, dmg) C.Try("EntityTakeDamage", Hit, ent, dmg) end)
