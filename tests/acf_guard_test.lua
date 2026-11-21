-- ACF map-penetration loop guard (lua/pb/sv_acf_guards.lua): the back trace keeps hitting the world, never the
-- struck map entity. ACF's loop would spin forever; the guard must give up with "no penetration".
return function(check, root)
	local saved = { ACF = ACF, util = util, hook = hook, MASK = MASK_SOLID_BRUSHONLY, debug_getinfo = debug.getinfo }
	local mapped = {}
	local v = { __index = {} }
	local function Vec(x) return setmetatable({ X = x }, v) end
	v.__add = function(a, b) return Vec(a.X + b.X) end
	v.__sub = function(a, b) return Vec(a.X - b.X) end
	v.__mul = function(a, b) return Vec((type(a) == "table" and a.X or a) * (type(b) == "table" and b.X or b)) end
	v.__div = function(a, b) return Vec(a.X / b) end
	v.__index.Length = function(s) return math.abs(s.X) end
	v.__index.GetNormalized = function() return Vec(1) end
	local traces = 0
	util = { TraceLine = function() traces = traces + 1; return { Hit = true, HitNonWorld = false, HitPos = Vec(0), Entity = "world" } end }
	hook = { Add = function() end }
	MASK_SOLID_BRUSHONLY = 0
	ACF = { InchToMm = 25.4, Ballistics = {
		GetPenetrationSetup = function() return 1, 100, 100, Vec(0), Vec(1) end,
		DoRicochet = function() return "Ricochet" end,
	} }
	function ACF.Ballistics.PenetrateMapEntity() end -- stands in for ACF's original
	debug.getinfo = function(f, w) return { short_src = "addons/acf-3/lua/acf/ballistics/world_pen_sh.lua", linedefined = 171 } end
	PB.ACFGuards = nil
	dofile(root .. "lua/pb/sv_acf_guards.lua")
	local ok = PB.ACFGuards.Install()
	check(ok == true and ACF.Ballistics.PenetrateMapEntity ~= nil, "acf guard: installs over the known ACF function")
	local bullet = { Flight = Vec(1), Filter = {} }
	local r = ACF.Ballistics.PenetrateMapEntity(bullet, { Entity = "func_brush", HitPos = Vec(0) })
	check(r == false and traces < 40 and PB.ACFGuards.Trips == 1, "acf guard: endless back-trace loop gives up (" .. traces .. " traces)")
	debug.getinfo = function() return { short_src = "world_pen_sh.lua", linedefined = 999 } end
	PB.ACFGuards.Original = nil
	ACF.Ballistics.PenetrateMapEntity = function() end
	check(PB.ACFGuards.Install() == false, "acf guard: skips a changed ACF function")
	ACF, util, hook, MASK_SOLID_BRUSHONLY, debug.getinfo = saved.ACF, saved.util, saved.hook, saved.MASK, saved.debug_getinfo

	-- Seat guard: an owner that is not a player gets no seat (no CheckLimit call); a player's call is ACF's own.
	local savedIV, savedACF, calls = IsValid, ACF, 0
	ACF = ACF or {}
	IsValid = function(x) return type(x) == "table" and x.Valid == true end
	ACF.GenerateLuaSeat = function(_, p) calls = calls + 1 return p:CheckLimit("vehicles") and "pod" or nil end
	PB.ACFGuards.SeatGuarded = nil
	check(PB.ACFGuards.InstallSeat() == true, "seat guard: installs over ACF's seat generator")
	local world = { Valid = true, IsPlayer = function() return false end }
	check(ACF.GenerateLuaSeat({}, world) == nil and calls == 0 and PB.ACFGuards.SeatSkipped >= 1,
		"seat guard: a world-owned baseplate gets no seat and no CheckLimit call")
	check(ACF.GenerateLuaSeat({}, nil) == nil and calls == 0, "seat guard: no owner at all gets no seat")
	local ply = { Valid = true, IsPlayer = function() return true end, CheckLimit = function() return true end }
	check(ACF.GenerateLuaSeat({}, ply) == "pod" and calls == 1, "seat guard: a player's seat is ACF's own call")
	check(PB.ACFGuards.InstallSeat() == true and calls == 1, "seat guard: installing twice does not wrap twice")
	IsValid, ACF = savedIV, savedACF
end
