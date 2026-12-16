-- sv_infantry_support.lua: with players as friends, up to two squads of one side take places around them.
return function(check, root)
	local saved = { Infantry = TW.Infantry, Escort = TW.Escort, CV = TW.CV, Base = TW.PlayerBase, Hostile = TW.BasesHostile, Hook = hook.Add, Timer = timer.Create }
	local on = true
	TW.CV = { PlayerFriend = { GetBool = function() return on end } }
	TW.Infantry = { Squads = {}, SetOrder = function(squad, order) squad.Order = order end }
	TW.Escort = { Release = function(squad) squad.EscortPly, squad.Volunteer, squad.Order = nil, nil, nil end }
	TW.PlayerBase = function() end
	TW.BasesHostile = function(a, b) return a ~= b end
	local hooks = {}
	hook.Add, timer.Create = function(_, name, fn) hooks[name] = fn end, function() end
	dofile(root .. "lua/tw/sv_infantry_support.lua")
	local inf = TW.Infantry
	local face = { Forward = function() return Vector(1, 0, 0) end, Right = function() return Vector(0, -1, 0) end }
	local angle = Angle
	Angle = function() return face end

	local speed = 0
	local ply = { IsValid = function() return true end, Alive = function() return true end, GetObserverMode = function() return OBS_MODE_NONE or 0 end,
		InVehicle = function() return false end, GetMoveType = function() return 2 end, GetPos = function() return Vector(0, 0, 0) end,
		EyeAngles = function() return { y = 0 } end, GetVelocity = function() return { Length2D = function() return speed end } end }
	local mine, theirs = { IsValid = function() return true end }, { IsValid = function() return true end }
	local function Squad(base, x)
		local s = { Base = base, Pos = Vector(x, 0, 0), Members = { {} } }
		inf.Squads[#inf.Squads + 1] = s
		return s
	end
	local near, foe, second, third = Squad(mine, 500), Squad(theirs, 600), Squad(mine, 900), Squad(mine, 1200)

	check("support: two squads of the nearest side step up, the other side and the spare do not", function()
		inf.Support(ply, 10)
		assert(near.Volunteer == 1 and second.Volunteer == 2, "close and cover")
		assert(not foe.EscortPly and not third.EscortPly)
	end)

	check("support: places are beside the player, ahead only when they move", function()
		speed = 0
		local still, cover = inf.SupportGoal(ply, 1), inf.SupportGoal(ply, 2)
		assert(still.x < 0 and still.y * cover.y < 0, "behind, one each side")
		speed = 300
		assert(inf.SupportGoal(ply, 1).x > 0, "ahead when pushing")
	end)

	check("support: switched off, the squads go back to their jobs", function()
		on = false
		inf.Support(ply, 20)
		assert(not near.EscortPly and not second.EscortPly)
	end)

	check("support: a hit on the player never sets TW_Mark, the field that makes memory marks immune", function()
		local hurt = { IsPlayer = function() return true end }
		hooks.TW_SupportMark(hurt, { GetAttacker = function() return { TW_Squad = {} , IsValid = function() return true end } end })
		assert(hurt.TW_Mark == nil)
	end)

	Angle = angle
	TW.Infantry, TW.Escort, TW.CV, TW.PlayerBase, TW.BasesHostile, hook.Add, timer.Create =
		saved.Infantry, saved.Escort, saved.CV, saved.Base, saved.Hostile, saved.Hook, saved.Timer
end
