-- Load governor (dev/docs/PERF.md, dev/PLAN.md Phase 7 "measured tick lag feeds back into caps before anyone notices").
-- The server's own tick health decides how much war PB fields. Every WINDOW seconds the tick intervals of that window are
-- judged: overloaded when more than LAG_SHARE of ticks ran over LAG_MS, or the mean interval is LAG_MEAN times the tick
-- interval. Control is AIMD (additive increase, multiplicative decrease, the stable rule for sharing a capacity one cannot
-- see): overloaded -> Scale x DECREASE (not below FLOOR); healthy -> Scale + INCREASE (not above 1). One long tick (a GC
-- pause, a paste) does not count as overload; sustained slowness does. While a human's game window is unfocused (a
-- singleplayer client sleeps about 50 ms a frame and the server ticks inside those frames) the gaps say nothing, so the
-- window is judged by the mean alone: a server that keeps up with real time is healthy, one that falls behind is
-- overloaded. It used to hold the scale instead, which left a war cut to one vehicle a side for as long as the owner
-- was away from the PC.
-- Tick gaps are batched on both kinds of server, so a tick counts as slow only past LAG_MS (a hitch a player feels). A
-- listen server ticks inside the host's frames: below 66 fps one frame runs two ticks back to back, so gaps of 0 and
-- about 30 ms alternate while the mean stays on target. A dedicated Windows srcds batches too (live with a client
-- joined: mean 15.1 ms, 199 of 1321 gaps over 20 ms, 1-2 over 50 ms). A 20 ms mark cut healthy wars of both kinds to
-- the floor; sustained overload still shows in the mean.
-- Scale multiplies the vehicle and infantry caps and divides the purchase rate. It only limits new purchases: nothing on
-- the field is removed. pb_governor 0 turns it off (Scale 1).

PB = PB or {}
PB.Gov = PB.Gov or {}
local Gov = PB.Gov

Gov.WINDOW, Gov.LAG_MS, Gov.LAG_SHARE, Gov.LAG_MEAN = 20, 50, 0.10, 1.10
Gov.DECREASE, Gov.INCREASE, Gov.FLOOR = 0.75, 0.125, 0.25
Gov.Scale = Gov.Scale or 1
Gov.Log = Gov.Log or {}

local governorCvar = PB.CV.Governor

--- One window's verdict and the new scale. Window = { Ticks, Slow, SumMs, Interval (ms), Unfocused }. Pure (tested).
function Gov.Decide(scale, window)
	if not window or window.Ticks < 10 then return scale, "hold" end
	local share = window.Slow / window.Ticks
	local mean = window.SumMs / window.Ticks
	if (not window.Unfocused and share > Gov.LAG_SHARE) or mean > window.Interval * Gov.LAG_MEAN then
		return math.max(Gov.FLOOR, scale * Gov.DECREASE), "overloaded"
	end
	return math.min(1, scale + Gov.INCREASE), "healthy"
end

--- The slow-tick threshold: the same on dedicated and listen servers (both batch tick gaps, see the header).
function Gov.LagMs() return Gov.LAG_MS end

--- Caps under the current scale (at least 1 vehicle and one squad's worth of soldiers). The floor keeps a small cap
--- from scaling to nothing; an explicit pb_max_units 0 means no vehicles and stays 0.
--- The map's size factor (PB.MapScale, sv_netcheck.lua NC.WarScale; 1 until the map is measured or with pb_map_scale 0).
function Gov.MapScale()
	local convar = PB.CV.MapScale
	return (not convar or convar:GetBool()) and PB.MapScale or 1
end
--- Vehicles: the setting, times the map's size (never under one a side, none on a map too small to drive on), times
--- the lag scale.
--- An event battle (PB.Battle: pb_war_start battle, the menu's Start a battle) fields pb_battle_mass times the usual
--- soldiers and squads, and as many times faster; 1 in an ordinary war.
function Gov.Mass()
	local convar = PB.CV.BattleMass
	return PB.Battle and convar and math.max(1, convar:GetFloat()) or 1
end
-- What PB's own scaling may reach. SCALE_MAX: the biggest map's factor (sv_netcheck.lua NC.WarScale), which a battle
-- does not exceed.
Gov.SCALE_MAX = 3
--- The war's size factor: the map's, times a battle's mass.
function Gov.WarScale() return math.min(Gov.MapScale() * Gov.Mass(), Gov.SCALE_MAX) end
--- pb_max_units is the most vehicles there will ever be. A small war fields fewer, never under one a side; a big map or a battle shows in its infantry
--- and zones, not in more vehicles. The lag scale shrinks it further.
--- The war's vehicle ceiling before the lag scale: what the commander trims down to when more stand on the map.
function Gov.CeilingUnits()
	local cap = PB.CV.MaxUnits:GetInt()
	if cap <= 0 then return 0 end
	if PB.MapVehicles == false and Gov.MapScale() ~= 1 then return 0 end -- measured too small to drive on
	local scale = Gov.WarScale()
	if scale < 1 then cap = math.max(math.min(cap, 2), math.floor(cap * scale + 0.5)) end
	return cap
end
function Gov.MaxUnits()
	local cap = Gov.CeilingUnits()
	if cap <= 0 then return 0 end
	return math.max(1, math.floor(cap * Gov.Scale + 0.5))
end
function Gov.MaxNPCs()
	local size = PB.CV.SquadSize:GetInt()
	local cap = PB.CV.MaxNPCs:GetInt()
	cap = math.max(math.min(cap, size), math.floor(cap * Gov.WarScale() + 0.5))
	return math.max(math.min(cap, size), math.floor(cap * Gov.Scale + 0.5))
end
--- Rifle squads a base keeps (pb_squads_per_base) under the map's size: at least one, 0 stays 0.
function Gov.SquadsPerBase()
	local cap = PB.CV.SquadsPerBase:GetInt()
	if cap <= 0 then return 0 end
	return math.max(1, math.floor(cap * Gov.WarScale() + 0.5))
end
function Gov.SpawnInterval() return PB.CV.SpawnInterval:GetFloat() / Gov.Scale / Gov.Mass() end

local Win = { Ticks = 0, Slow = 0, SumMs = 0, Interval = 15, Unfocused = false }
local Last, WinStart

local function Close(now)
	local old = Gov.Scale
	local new, why = Gov.Decide(old, Win)
	if not governorCvar:GetBool() then new, why = 1, "off" end
	Gov.Scale, Gov.LastWhy = new, why
	if new ~= old then
		table.insert(Gov.Log, 1, { At = math.floor(now), From = old, To = new, Why = why, Slow = Win.Slow, Ticks = Win.Ticks,
			MeanMs = Win.Ticks > 0 and math.floor(Win.SumMs / Win.Ticks * 10) / 10 or 0 })
		Gov.Log[11] = nil
		MsgN(string.format("[PB] governor: %s, war scale %.2f -> %.2f (%d of %d ticks over %d ms)", why, old, new, Win.Slow, Win.Ticks, Gov.LagMs()))
	end
	Win.Ticks, Win.Slow, Win.SumMs, Win.Unfocused = 0, 0, 0, false
end

--- True while the listen-server host's game window is unfocused (cl_hud.lua pb_live_focus): their throttled frames
--- carry the server's ticks, so slow ticks then say nothing about load. Only the host counts: the value is a client
--- setting, and a remote player must not be able to switch a lag signal off.
function Gov.HostUnfocused(players)
	for _, p in ipairs(players) do
		if p:IsListenServerHost() and p:GetInfoNum("pb_live_focus", 1) == 0 then return true end
	end
	return false
end

if hook and SysTime then
	hook.Add("Tick", "PB_Governor", function()
		local sysNow = SysTime()
		if Last then
			local ms = (sysNow - Last) * 1000
			if ms < 5000 then -- a map load or a paused game is not a measurement
				Win.Ticks, Win.SumMs = Win.Ticks + 1, Win.SumMs + ms
				if ms > Gov.LagMs() then Win.Slow = Win.Slow + 1 end
			end
		end
		Last = sysNow
		WinStart = WinStart or sysNow
		if sysNow - WinStart >= Gov.WINDOW then
			WinStart = sysNow
			Win.Interval = (engine and engine.TickInterval and engine.TickInterval() or 1 / 66) * 1000
			Win.Unfocused = Gov.HostUnfocused(player.GetHumans())
			Close(CurTime())
		end
	end)
end
