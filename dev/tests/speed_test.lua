-- War speed (sv_speed.lua): the ask is clamped, and the speed steps down when the machine cannot keep up and back up
-- when there is room. The engine side (same tick at every speed) is measured by dev/tools/speed.py.
return function(check, root)
	local env = setmetatable({ TW = { SPEED_MAX = 4 }, concommand = { Add = function() end }, hook = { Add = function() end, Remove = function() end },
		game = { SetTimeScale = function() end, GetTimeScale = function() return 1 end } }, { __index = _G })
	local chunk = assert(loadfile(root .. "lua/tw/sv_speed.lua"))
	setfenv(chunk, env)
	chunk()
	local speed = env.TW.Speed
	check(speed.Clamp("3") == 3 and speed.Clamp(99) == 4 and speed.Clamp(0.1) == 1 and speed.Clamp(-5) == 1, "speed: an asked speed is held to 1..max")
	check(speed.Clamp("fast") == nil and speed.Clamp(0 / 0) == nil and speed.Clamp(math.huge) == nil and speed.Clamp(nil) == nil, "speed: only a finite number is a speed")
	local function State() return { Want = 4, Now = 4, Slow = 0, Room = 0 } end
	local function Run(s, rate, seconds, frameMs)
		for _ = 1, seconds do speed.Govern(s, rate, frameMs) end
		return s.Now
	end
	check(Run(State(), 3.9, 60) == 4, "speed: a machine that keeps up is left alone")
	check(Run(State(), 2.2, 2) == 4 and Run(State(), 2.2, 3) == 2, "speed: three slow seconds step down to what was delivered, one slow second does not")
	local s = State()
	Run(s, 2.2, 3)
	check(Run(s, 2, 14) == 2 and Run(s, 2, 1) == 2.5, "speed: after fifteen kept seconds it tries half a step more")
	for _ = 1, 200 do speed.Govern(s, s.Now) end -- the machine now delivers whatever is applied
	check(s.Now == 4, "speed: with room it returns to the asked speed and no higher")
	check(Run(State(), 4, 3, 80) == 3.5, "speed: a host below 20 fps lowers the speed even at the full rate")
	check(Run({ Want = 4, Now = 1, Slow = 0, Room = 0 }, 0.5, 30) == 1, "speed: it never goes below 1")
end
