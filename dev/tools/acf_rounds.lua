-- ACF's own round math, run outside the game: loads the installed ACF-3 round functions, ammo types and gun classes
-- with the few globals they touch stubbed, so a round's penetration is ACF's number and not a copy of its formula.
-- Used by dev/tools/rounds.lua (the generated round table) and by tests. Returns Load(acfRoot) -> Convert, ACF.
local function Anything()
	local any = {}
	setmetatable(any, { __index = function() return any end, __call = function() return any end })
	return any
end

local function Load(root)
	local Classes, types, bases = {}, {}, {}
	local acf = setmetatable({ Classes = Classes }, { __index = function() return Anything() end })
	local env
	function Classes.DefineClass(name, base, build)
		local class = setmetatable({}, { __index = types[base] })
		types[name], bases[name] = class, base
		if build then
			env.MENU_FIELD = function(_, field, options) class["Default_" .. field] = options and options.Default end
			env.FIELD = env.MENU_FIELD
			build(class, types[base] or Anything())
		end
		return class
	end
	function Classes.GetTypeFieldByName() return nil end
	function Classes.GetTypeByName(name) return types[name] end
	setmetatable(Classes, { __index = function() return Anything() end }) -- the registry calls that change nothing here
	local math_ = setmetatable({
		Clamp = function(v, lo, hi) return math.min(math.max(v, lo), hi) end,
		Remap = function(v, a, b, c, d) return c + (v - a) / (b - a) * (d - c) end,
		Round = function(v, d) local m = 10 ^ (d or 0) return math.floor(v * m + 0.5) / m end,
	}, { __index = math })
	env = setmetatable({
		ACF = acf, math = math_, SERVER = false, CLIENT = false,
		Lerp = function(t, a, b) return a + (b - a) * t end,
		isnumber = function(v) return type(v) == "number" end, isstring = function(v) return type(v) == "string" end,
		hook = { Add = function() end, Run = function() end },
		Vector = Anything(), Angle = Anything(), Color = Anything(),
		MENU_FIELD = function() end, FIELD = function() end,
		_G = nil,
	}, { __index = function(_, key)
		local real = _G[key]
		if real ~= nil then return real end
		return Anything()
	end })
	local function Run(path)
		local file = assert(io.open(root .. "/" .. path))
		-- GMod's own "continue" (in code never run here: calling it would raise)
		local source = file:read("*a"):gsub("%f[%w_]continue%f[^%w_]", 'error("continue")')
		file:close()
		local chunk = assert(loadstring(source, "@" .. path))
		setfenv(chunk, env)
		chunk()
	end
	-- the constants, read from ACF's own globals file: one numeric assignment per line
	for line in io.lines(root .. "/acf/core/globals.lua") do
		local name, value = line:match("^%s*ACF%.([%w_]+)%s*=%s*([%d%.eE%+%-]+)%s*%-?%-?")
		if name and tonumber(value) then rawset(acf, name, tonumber(value)) end
	end
	-- fragments change nothing about penetration, but the display data asks for them
	rawset(acf, "Damage", { getFragmentInfo = function() return { Count = 0, Mass = 0, Velocity = 0 } end,
		getFragmentPenetration = function() return 0 end })
	Run("acf/core/round_functions.lua")
	rawset(acf, "GetWeaponBlacklist", function(whitelist)
		return { Whitelist = whitelist }
	end)
	for _, gun in ipairs({ "cannon", "autocannon", "machinegun", "howitzer", "rotaryautocannon", "lightautocannon", "semiauto", "shortcannon" }) do
		local ok = pcall(Run, "acf/entities/guns/" .. gun .. ".lua")
		assert(ok or gun == "semiauto" or gun == "shortcannon", "could not load gun " .. gun)
	end
	for _, ammo in ipairs({ "baseammo", "ap", "apcr", "apds", "apfsds", "aphe", "he", "heat", "heatfs" }) do
		Run("acf/entities/ammo_types/" .. ammo .. ".lua")
	end

	--- ACF's computed round for weapon at caliber (mm): ammo ("AP") with fields (RoundLength cm, PropellantScale, ...).
	--- Returns { pen (mm at the muzzle), vel (m/s), mass (kg, projectile), length (cm), filler (kg) }, or nil when ACF bars it.
	local function Convert(weapon, caliber, ammo, fields)
		local class, kind = types["ACF.Guns." .. weapon], types["ACF.Ammunition." .. ammo]
		if not class or not kind or not class.Round then return nil end
		local list = kind.Blacklist or {}
		if list.Whitelist then
			if not list.Whitelist["ACF.Guns." .. weapon] then return nil end
		elseif list["ACF.Guns." .. weapon] then return nil end
		local round = setmetatable({}, { __index = function(_, k)
			local v = kind[k]
			if v == nil then return kind["Default_" .. k] end
			return v
		end })
		for k, v in pairs(fields or {}) do round[k] = v end
		round.Weapon = { Caliber = caliber, GetType = function() return class end }
		if round.VerifyData then round:VerifyData() end
		local data, gui = round:BaseConvert()
		if not data or not data.ProjMass then return nil end
		local pen = gui and tonumber(gui.MaxPen)
		return { pen = pen, vel = data.MuzzleVel, mass = data.ProjMass, length = data.RoundLength, filler = data.FillerMass }
	end
	return Convert, acf, types
end

return Load
