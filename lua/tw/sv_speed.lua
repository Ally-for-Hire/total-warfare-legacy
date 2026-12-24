-- War speed (tw_speed, the menu's War speed row). game.SetTimeScale runs more ticks a second at the same tick length, so
-- every clock, timer and physics step in the war stays in step: it is the same war, sooner. A server that cannot run the
-- ticks falls behind the asked speed (and a listen host's frames slow), so the speed steps down to what the machine
-- delivers and back up when there is room. Only real-time readings govern it.
TW = TW or {}
local Speed = TW.Speed or {}
TW.Speed = Speed
local min, max, floor, abs = math.min, math.max, math.floor, math.abs

local SLOW_SHARE, KEPT_SHARE = 0.85, 0.95 -- of the applied speed: below the first it is not keeping up
local SLOW_S, ROOM_S, STEP = 3, 15, 0.5 -- seconds of each before a step, and the step
local FRAME_MS = 50 -- a listen host slower than this (20 fps) counts as not keeping up

--- Asked speed as a number inside [1, TW.SPEED_MAX]; nil for anything that is not a finite number.
function Speed.Clamp(x)
	x = tonumber(x)
	if not x or x ~= x or x == math.huge or x == -math.huge then return nil end
	return min(max(x, 1), TW.SPEED_MAX)
end

--- One second's reading for S = { Want, Now, Slow, Room }: Rate is game seconds per real second, FrameMs the listen
--- host's frame time or nil. Returns the speed to run next.
function Speed.Govern(s, rate, frameMs)
	if s.Now > 1 and (rate < s.Now * SLOW_SHARE or frameMs and frameMs > FRAME_MS) then
		s.Slow, s.Room = s.Slow + 1, 0
		if s.Slow >= SLOW_S then
			-- to what was delivered, and at least one step down (a slow host may still deliver the full rate)
			s.Now, s.Slow = max(1, min(floor(rate / STEP) * STEP, s.Now - STEP)), 0
		end
	elseif s.Now < s.Want and rate >= s.Now * KEPT_SHARE and not (frameMs and frameMs > FRAME_MS) then
		s.Room, s.Slow = s.Room + 1, 0
		if s.Room >= ROOM_S then s.Now, s.Room = min(s.Want, s.Now + STEP), 0 end
	else
		s.Slow, s.Room = 0, 0
	end
	return s.Now
end

local function HostFrameMs()
	for _, ply in ipairs(player.GetHumans()) do
		if ply.IsListenServerHost and ply:IsListenServerHost() then
			local ms = ply:GetInfoNum("tw_frame_ms", 0)
			return ms > 0 and ms or nil
		end
	end
end

local function Say(text)
	if TW.Notify then TW.Notify(text, Color(255, 220, 90)) end
end

local LastSys, LastCur

local function Release()
	Speed.State = nil
	hook.Remove("Tick", "TW_Speed")
end

local function Watch()
	local state = Speed.State
	if not state then return end
	local now = SysTime()
	if not LastSys then LastSys, LastCur = now, CurTime() return end
	local span = now - LastSys
	if span < 1 then return end
	local rate = (CurTime() - LastCur) / span
	LastSys, LastCur = now, CurTime()
	-- somebody else set the time scale: it is theirs now
	if abs(game.GetTimeScale() - state.Now) > 0.01 then return Release() end
	if span > 3 then return end -- a pause, a map load or a freeze says nothing about the speed
	local was = state.Now
	local speed = Speed.Govern(state, rate, HostFrameMs())
	if speed ~= was then
		game.SetTimeScale(speed)
		Say(speed < was and string.format("War speed lowered to %gx: this machine cannot keep up with %gx.", speed, was)
			or string.format("War speed back up to %gx.", speed))
		if speed == 1 and state.Want == 1 then Release() end
	end
end

--- Sets the war speed. Returns the speed now asked for, or nil for a value that is not a number.
function Speed.Set(x)
	local want = Speed.Clamp(x)
	if not want then return nil end
	if want == 1 then
		Release()
		game.SetTimeScale(1)
	else
		Speed.State = { Want = want, Now = want, Slow = 0, Room = 0 }
		LastSys = nil
		game.SetTimeScale(want)
		hook.Add("Tick", "TW_Speed", Watch)
	end
	return want
end

--- The speed asked for and the speed applied.
function Speed.Get()
	if Speed.State then return Speed.State.Want, Speed.State.Now end
	local now = game.GetTimeScale()
	return now, now
end

concommand.Add("tw_speed", function(ply, _, args)
	if not TW.Allowed(ply, "destructive") then return end
	local function Reply(text)
		if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, text) else print(text) end
	end
	if args[1] == nil then
		local want, now = Speed.Get()
		return Reply(string.format("[TW] war speed %gx (asked %gx). tw_speed <1-%g> changes it.", now, want, TW.SPEED_MAX))
	end
	local want = Speed.Set(args[1])
	if not want then return Reply("[TW] tw_speed takes a number from 1 to " .. TW.SPEED_MAX .. ".") end
	Say(string.format("War speed %gx.", want))
end, nil, "Run the war faster: tw_speed 1 to " .. TW.SPEED_MAX .. " (admin or listen host). The same war, sooner; it lowers itself if the machine cannot keep up. tw_speed alone prints the speed.")

-- a map change or server stop leaves the engine as it was found
hook.Add("ShutDown", "TW_Speed", function() if Speed.State then game.SetTimeScale(1) end end)
if Speed.State then hook.Add("Tick", "TW_Speed", Watch) end -- a hot reload keeps governing
