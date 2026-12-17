-- Ship A judge: an independent tick clock plus two known stalls. Dev-only: ship_a_run.py copies this file into the
-- judge's server clone; it is never part of the mod and reads nothing from it except whether TW has loaded (its first vehicle or squad).
--
-- The plan (data/tw_judge/ship_a.json) is drawn by the runner:
--   { mode = "inject"|"quiet", tw = {seconds after TW is up, ...}, out = {...}, ms = 120 }
-- "tw" stalls busy-wait inside a TW_-named timer whose function lives in a file under lua/tw/; "out" stalls do the same in a
-- timer with no TW name defined in this (non-TW) file.
-- The clock is this file's own Tick hook on SysTime: it shares nothing with the mod's measurement.
local DIR = "tw_judge"
local Plan = util.JSONToTable(file.Read(DIR .. "/ship_a.json", "DATA") or "") or { mode = "quiet", tw = {}, out = {}, ms = 120 }
local Gaps, Events, Last, Up = {}, {}, nil, nil
local KEEP_MS, MAX_GAPS = 30, 4000

local function Record(Kind, Name, T, Ms) Events[#Events + 1] = { kind = Kind, name = Name, t = T, ms = Ms } end
include("tw/zz_judge_ship_a_stall.lua") -- defines JudgeShipA_TwStall in a file under lua/tw/ (TW's namespace)

local BadAt = 0
--- True when no tick of 30 ms or more happened in the last 2 s: a stall injected now has a tick to itself.
function JudgeShipA_Calm() return CurTime() - BadAt >= 2 end

local function OutsideStall(Name)
	local Left = 120
	local function Try()
		if not JudgeShipA_Calm() and Left > 0 then
			Left = Left - 1
			timer.Create(Name, 1, 1, Try)
			return
		end
		local T0, C0 = SysTime(), CurTime()
		while SysTime() - T0 < Plan.ms / 1000 do end
		Record("out", Name, C0, (SysTime() - T0) * 1000)
	end
	return Try
end

hook.Add("Tick", "JudgeShipA_Clock", function()
	local Now = SysTime()
	if Last then
		local Ms = (Now - Last) * 1000
		if Ms >= KEEP_MS then BadAt = CurTime() if #Gaps < MAX_GAPS then Gaps[#Gaps + 1] = { t = CurTime(), ms = Ms } end end
	end
	Last = Now
	if not Up and TW and ((TW.Units and TW.Units.List and #TW.Units.List > 0) or (TW.Infantry and TW.Infantry.Squads and next(TW.Infantry.Squads))) then -- a map too small for vehicles still has squads
		Up = CurTime()
		for I, At in ipairs(Plan.tw or {}) do
			local Name = "TW_JudgeStall_" .. I
			JudgeShipA_TwStall(Name, At, Plan.ms, Record)
		end
		for I, At in ipairs(Plan.out or {}) do
			local Name = "JudgeOutsideStall_" .. I
			timer.Create(Name, At, 1, OutsideStall(Name))
		end
	end
end)

local function Flush()
	file.CreateDir(DIR)
	file.Write(DIR .. "/ship_a_clock.json", util.TableToJSON({ plan = Plan, up = Up, now = CurTime(), gaps = Gaps, events = Events }))
end
timer.Create("JudgeShipA_Flush", 5, 0, Flush)
