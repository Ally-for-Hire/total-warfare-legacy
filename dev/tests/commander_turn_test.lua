-- Sides take turns (sv_commander.lua Cmd.Tick): one side per tick, and each is still seen to once a second.
return function(check, root)
	local saved = { TW.ActiveBases, TW.Units, TW.Vehicles, TW.CV, TW.Quota, TW.Adapt, TW.Commander }
	TW.CV = { Enabled = { GetBool = function() return true end } }
	TW.Units = { ForBase = function() return {} end }
	TW.Vehicles, TW.Quota = TW.Vehicles or {}, TW.Quota or {}
	TW.Quota.CapNow = TW.Quota.CapNow or function() return 0 end
	TW.Adapt = { New = function() return {} end, PersistSelector = function() end }
	TW.Commander = nil
	dofile(root .. "lua/tw/sv_commander.lua")
	local seen, tick, bases = {}, {}, {}
	for i = 1, 4 do
		bases[i] = { TWState = {}, IsValid = function() return true end, GetBaseActive = function() return false end,
			SetUnitCount = function() seen[i] = (seen[i] or 0) + 1 tick[#tick] = tick[#tick] + 1 end }
	end
	TW.ActiveBases = function() return bases end
	local cmd = TW.Commander
	check(cmd.Tick ~= nil, "commander: the sides take turns")
	if cmd.Tick then
		for slice = 0, cmd.SLICES - 1 do tick[#tick + 1] = 0 cmd.Tick(slice) end
		local most = 0
		for _, n in ipairs(tick) do most = math.max(most, n) end
		check(seen[1] == 1 and seen[2] == 1 and seen[3] == 1 and seen[4] == 1, "commander: every side is seen to once a second")
		check(most == 1, "commander: no tick handles two sides")
	end
	TW.ActiveBases, TW.Units, TW.Vehicles, TW.CV, TW.Quota, TW.Adapt, TW.Commander = unpack(saved, 1, 7)
end
