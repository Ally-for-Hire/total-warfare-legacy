-- A wounded man (sv_wounded.lua) looks like one: he keeps his gun, sits or crouches with his back to cover when there is
-- some beside him, and lies down in the open. Poses measured on the models: "zombie_slump_idle_02" on a player model sat
-- him bolt upright with his legs through the floor (live: "soldiers resting looks a little strange").
return function(check, root)
	local saved = { Drama = TW.Drama, Wounded = TW.Wounded, timer = timer, TraceLine = util.TraceLine, Morale = TW.Morale }
	local step, wall
	timer = setmetatable({ Create = function(_, _, _, fn) step = fn end }, { __index = saved.timer })
	TW.Drama = { On = function() return true end, HumanDist2 = function() return 0 end, Cry = function() end }
	TW.Wounded, TW.Morale = nil, nil
	util.TraceLine = function(t) t.output.Hit = wall ~= nil and wall(t) or false t.output.StartSolid = false end
	dofile(root .. "lua/tw/sv_wounded.lua")
	local w = TW.Wounded
	w.WOUND, w.THROES = 1, 0

	local function Man(names)
		local n = { Gun = "w_irifle", Yaw = 0, loco = { SetVelocity = function() end } }
		n.LookupSequence = function(_, name) for i, have in ipairs(names) do if have == name then return i end end return -1 end
		n.ResetSequence = function(s, i) s.Seq = names[i] end
		n.NameWeapon = function(s, m) s.Gun = m end
		n.SetAngles = function(s, a) s.Yaw = a.y end
		n.GetPos = function() return Vector(0, 0, 0) end
		n.WorldSpaceCenter = n.GetPos
		for _, k in ipairs({ "SetCycle", "SetPlaybackRate", "SetHealth", "SetCollisionGroup", "NextThink" }) do n[k] = function() end end
		return n
	end
	local hit = { IsExplosionDamage = function() return false end, GetAttacker = function() end, GetInflictor = function() end }
	local playerValue = { "zombie_slump_idle_02", "zombie_slump_idle_01", "cidle_ar2" }

	local open = Man(playerValue)
	check(w.Catch(open, hit) == true and open.Seq == "zombie_slump_idle_01", "wounded: in the open he lies slumped, never sat bolt upright")
	check(open.Gun == "w_irifle", "wounded: he keeps hold of his gun")

	wall = function(t) return t.endpos.x > 10 end -- cover to the east
	local covered = Man(playerValue)
	w.Catch(covered, hit)
	check(covered.Seq == "cidle_ar2" and math.abs(math.abs(covered.Yaw) - 180) <= 45 and covered.TW_Down.Rest,
		"wounded: beside cover he crouches with his back to it")
	local citizen = Man({ "Sit_Ground", "Lying_Down" })
	w.Catch(citizen, hit)
	check(citizen.Seq == "Sit_Ground", "wounded: a citizen sits slumped against it")
	wall = nil
	local combine = Man({ "CrouchIdle" })
	check(w.Catch(combine, hit) == false, "wounded: a model with no lying pose and no cover is left to fall")

	timer, util.TraceLine, TW.Drama, TW.Wounded, TW.Morale = saved.timer, saved.TraceLine, saved.Drama, saved.Wounded, saved.Morale
end
