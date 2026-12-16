-- Ship A judge: the TW-side stall. ship_a_run.py copies this file into the judge's server clone as lua/tw/zz_judge_ship_a_stall.lua,
-- so the busy-wait function's source file is in TW's namespace, and the timer carries a TW_ name. Dev-only, never part of the mod.
-- The stall waits for a quiet moment (JudgeShipA_Calm) so that no natural stall shares its tick; it gives up after Tries seconds.
JudgeShipA_TwStall = function(Name, At, Ms, Record, Tries)
	local Left = Tries or 120
	local function Try()
		if not JudgeShipA_Calm() and Left > 0 then
			Left = Left - 1
			timer.Create(Name, 1, 1, Try)
			return
		end
		local T0, C0 = SysTime(), CurTime()
		while SysTime() - T0 < Ms / 1000 do end
		Record("tw", Name, C0, (SysTime() - T0) * 1000)
	end
	timer.Create(Name, At, 1, Try)
end
