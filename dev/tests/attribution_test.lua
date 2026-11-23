-- One handler names who hit a PB unit: a PB vehicle, a squad, or a player as PB.DamageCredit counts them (a player's
-- unmanned contraption fights on its own account). LastBy is the last hitter for the toll, the kill credit and the
-- provoke on death alike, so the three never disagree and none has a time window. A hitter no one can be credited for
-- leaves no one credited.
return function(check, root)
	local okF = pcall(dofile, root .. "lua/pb/sv_factions.lua")
	dofile(root .. "lua/pb/sv_unit_health.lua")
	local hooks = hook.GetTable()
	local acf = hooks.ACF_OnDamageEntity or {}
	check(acf.PB_Intel == nil and acf.PB_Aggro == nil and acf.PB_Attribution ~= nil, "attribution: one ACF handler names the hitter")
	if not (okF and acf.PB_Attribution) then return end
	local savedCredit, savedProvoke, savedInf = PB.DamageCredit, PB.Provoke, PB.Infantry
	local provoked
	PB.Provoke = function(p, b, kill) provoked = { p, b, kill } end
	PB.Infantry = setmetatable({ SquadOf = function() return nil end }, { __index = savedInf })
	local ply = { UserID = function() return 3 end, IsValid = function() return true end, IsPlayer = function() return true end }
	local gun = { IsValid = function() return true end, GetClass = function() return "acf_gun" end }
	local dmg = { GetInflictor = function() return gun end, GetAttacker = function() return ply end, GetDamage = function() return 10 end }
	local base = { IsValid = function() return true end }
	local u = { Alive = true, Base = base, LastBy = 7 }
	PB.DamageCredit = function() return ply end
	acf.PB_Attribution({ PB_Unit = u }, nil, dmg)
	check(u.LastBy == "p3" and u.LastPly == ply and provoked and provoked[1] == ply and provoked[3] == false,
		"attribution: a player's hit names the player and provokes the base")
	u.LastBy, u.LastPly, provoked = 7, nil, nil
	PB.DamageCredit = function() return nil end
	acf.PB_Attribution({ PB_Unit = u }, nil, dmg)
	check(u.LastBy == nil and u.LastPly == nil and provoked == nil,
		"attribution: an unmanned contraption's hit credits no player, nor the hitter before it")
	local died = hooks.PB_UnitDied and hooks.PB_UnitDied.PB_Aggro
	check(died ~= nil, "attribution: a death provokes the last hitter")
	if died then
		provoked = nil
		died({ LastBy = "p3", LastPly = ply, Base = base })
		check(provoked and provoked[1] == ply and provoked[3] == true, "attribution: the player who hit last is provoked, however long ago")
		provoked = nil
		died({ LastBy = 7, LastPly = ply, Base = base })
		check(provoked == nil, "attribution: a vehicle that hit after the player takes the death, not the player")
	end
	PB.DamageCredit, PB.Provoke, PB.Infantry = savedCredit, savedProvoke, savedInf
end
