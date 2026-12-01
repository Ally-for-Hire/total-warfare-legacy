-- An infantry anti-tank kill (sv_infantry_targets.lua): the squad whose missile or ACF SWEP hit a vehicle is credited
-- with the kill when it is still the vehicle's last hitter (LastBy) at death, however long ago it hit; a vehicle that
-- another shooter hit after it is not the squad's kill. No credit window.
return function(check, root)
	dofile(root .. "lua/tw/sv_infantry_targets.lua")
	local hooks = hook.GetTable()
	local hit, died = hooks.ACF_OnDamageEntity and hooks.ACF_OnDamageEntity.TW_InfantryAT, hooks.TW_UnitDied and hooks.TW_UnitDied.TW_InfantryAT
	check(hit ~= nil and died ~= nil, "at kill: the AT hit and death hooks exist")
	if not (hit and died) then return end
	local function Kill(lastBy)
		local sq = { Id = 4 }
		local m = { Dmg = 0, Squad = sq }
		local missile = { TW_ATMissile = true, TW_ATM = m, IsValid = function() return true end }
		local u = { Alive = true }
		hit({ TW_Unit = u }, nil, { GetInflictor = function() return missile end, GetAttacker = function() return nil end })
		u.LastBy = lastBy
		died(u)
		return m.Killed == true and sq.ATKills == 1
	end
	check(Kill("s4") == true, "at kill: the squad that hit last is credited")
	check(Kill(77) == false, "at kill: a vehicle that hit after the squad takes the kill, not the squad")
	local src = io.open(root .. "lua/tw/sv_infantry_targets.lua"):read("*a")
	check(not src:find("InfHitT or 0) < 20", 1, true), "at kill: no credit window")
	local inf = TW.Infantry
	if inf and inf.SquadOf then
		local sq = { Id = 5 }
		check(inf.SquadOf({ IsValid = function() return true end, TW_ATM = { Squad = sq } }) == sq, "at kill: a squad's missile names its squad (so the hit sets LastBy)")
	end
end
