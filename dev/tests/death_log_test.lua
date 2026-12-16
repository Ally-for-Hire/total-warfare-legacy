-- An engine death (immobile, knocked_out) never hit names why the drivetrain stopped (ws78: WCV-105 died "immobile" at
-- 0.99 health and no line said which engine state ACF had set).
return function(check, root)
	local meta = TW.Units.Meta
	check(type(meta.DeathLog) == "function", "death log: Unit:DeathLog exists")
	if type(meta.DeathLog) ~= "function" then return end
	local lines = {}
	local savedMsg = MsgN
	local savedLoud = rawget(TW.CV, "DebugPrint")
	TW.CV.DebugPrint = { GetBool = function() return true end }
	MsgN = function(s) lines[#lines + 1] = s end
	local function Run(why, lastHit)
		lines = {}
		local u = setmetatable({ Id = 6, Entry = { Name = "WCV-105" }, DeathWhy = why, Spawned = 0, LastHit = lastHit }, { __index = meta })
		u.WaterLog = function() end
		u.DriveWhy = function() return "engines disabled: Bad parent chain" end
		u:DeathLog(255)
		return table.concat(lines, "\n")
	end
	local out = Run("immobile", 0)
	check(out:find("why=immobile", 1, true) and out:find("drive: engines disabled: Bad parent chain", 1, true), "death log: an immobile death names its engines (" .. out .. ")")
	check(Run("knocked_out", 0):find("drive: ", 1, true), "death log: a knocked-out death names its engines")
	check(not Run("crew", 0):find("drive: ", 1, true), "death log: a crew death has no drive line")
	MsgN, TW.CV.DebugPrint = savedMsg, savedLoud
end
