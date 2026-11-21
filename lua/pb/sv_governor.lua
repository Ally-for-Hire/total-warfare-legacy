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
-- A listen server ticks inside the host's frames: below 66 fps one frame runs two ticks back to back, so gaps of 0 and
-- about 30 ms alternate while the mean stays on target. There a tick counts as slow only past LAG_MS_LISTEN (a hitch a
-- player feels); 20 ms throttled a healthy listen server to a quarter of its war (live: mean 15.0 ms, 34% of gaps
-- over 20 ms, the war cut to one vehicle a side).
-- Scale multiplies the vehicle and infantry caps and divides the purchase rate. It only limits new purchases: nothing on
-- the field is removed. pb_governor 0 turns it off (Scale 1).

PB = PB or {}
PB.Gov = PB.Gov or {}
local Gov = PB.Gov

Gov.WINDOW, Gov.LAG_MS, Gov.LAG_SHARE, Gov.LAG_MEAN, Gov.LAG_MS_LISTEN = 20, 20, 0.10, 1.10, 50
Gov.DECREASE, Gov.INCREASE, Gov.FLOOR = 0.75, 0.125, 0.25
Gov.Scale = Gov.Scale or 1
Gov.Log = Gov.Log or {}

local CV = CreateConVar("pb_governor", "1", FCVAR_ARCHIVE, "1 = PB fields fewer vehicles and soldiers while the server is lagging, and more again when it recovers.", 0, 1)

--- One window's verdict and the new scale. W = { Ticks, Slow, SumMs, Interval (ms), Unfocused }. Pure (tested).
function Gov.Decide(scale, w)
	if not w or w.Ticks < 10 then return scale, "hold" end
	local share = w.Slow / w.Ticks
	local mean = w.SumMs / w.Ticks
	if (not w.Unfocused and share > Gov.LAG_SHARE) or mean > w.Interval * Gov.LAG_MEAN then
		return math.max(Gov.FLOOR, scale * Gov.DECREASE), "overloaded"
	end
	return math.min(1, scale + Gov.INCREASE), "healthy"
end

--- The slow-tick threshold for this server: dedicated servers tick evenly, listen servers in the host's frames.
function Gov.LagMs(dedicated) return dedicated and Gov.LAG_MS or Gov.LAG_MS_LISTEN end
local function Dedicated() return game ~= nil and game.IsDedicated ~= nil and game.IsDedicated() or false end

--- Caps under the current scale (at least 1 vehicle and one squad's worth of soldiers). The floor keeps a small cap
--- from scaling to nothing; an explicit pb_max_units 0 means no vehicles and stays 0.
function Gov.MaxUnits()
	local cap = PB.CV.MaxUnits:GetInt()
	return cap <= 0 and 0 or math.max(1, math.floor(cap * Gov.Scale + 0.5))
end
function Gov.MaxNPCs() return math.max(math.min(PB.CV.MaxNPCs:GetInt(), PB.CV.SquadSize:GetInt()), math.floor(PB.CV.MaxNPCs:GetInt() * Gov.Scale + 0.5)) end
function Gov.SpawnInterval() return PB.CV.SpawnInterval:GetFloat() / Gov.Scale end

local Win = { Ticks = 0, Slow = 0, SumMs = 0, Interval = 15, Unfocused = false }
local Last, WinStart

local function Close(now)
	local old = Gov.Scale
	local new, why = Gov.Decide(old, Win)
	if not CV:GetBool() then new, why = 1, "off" end
	Gov.Scale, Gov.LastWhy = new, why
	if new ~= old then
		table.insert(Gov.Log, 1, { At = math.floor(now), From = old, To = new, Why = why, Slow = Win.Slow, Ticks = Win.Ticks,
			MeanMs = Win.Ticks > 0 and math.floor(Win.SumMs / Win.Ticks * 10) / 10 or 0 })
		Gov.Log[11] = nil
		MsgN(string.format("[PB] governor: %s, war scale %.2f -> %.2f (%d of %d ticks over %d ms)", why, old, new, Win.Slow, Win.Ticks, Gov.LagMs(Dedicated())))
	end
	Win.Ticks, Win.Slow, Win.SumMs, Win.Unfocused = 0, 0, 0, false
end

if hook and SysTime then
	hook.Add("Tick", "PB_Governor", function()
		local t = SysTime()
		if Last then
			local ms = (t - Last) * 1000
			if ms < 5000 then -- a map load or a paused game is not a measurement
				Win.Ticks, Win.SumMs = Win.Ticks + 1, Win.SumMs + ms
				if ms > Gov.LagMs(Dedicated()) then Win.Slow = Win.Slow + 1 end
			end
		end
		Last = t
		WinStart = WinStart or t
		if t - WinStart >= Gov.WINDOW then
			WinStart = t
			Win.Interval = (engine and engine.TickInterval and engine.TickInterval() or 1 / 66) * 1000
			for _, p in ipairs(player.GetHumans()) do if p:GetInfoNum("pb_live_focus", 1) == 0 then Win.Unfocused = true end end
			Close(CurTime())
		end
	end)
end
