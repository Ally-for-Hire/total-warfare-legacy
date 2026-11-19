-- ACF map-penetration loop guard (lua/pb/sv_acf_guards.lua): the back trace keeps hitting the world, never the
-- struck map entity. ACF's loop would spin forever; the guard must give up with "no penetration".
return function(Check, Root)
	local Saved = { ACF = ACF, util = util, hook = hook, MASK = MASK_SOLID_BRUSHONLY, debug_getinfo = debug.getinfo }
	local Mapped = {}
	local V = { __index = {} }
	local function Vec(X) return setmetatable({ X = X }, V) end
	V.__add = function(A, B) return Vec(A.X + B.X) end
	V.__sub = function(A, B) return Vec(A.X - B.X) end
	V.__mul = function(A, B) return Vec((type(A) == "table" and A.X or A) * (type(B) == "table" and B.X or B)) end
	V.__div = function(A, B) return Vec(A.X / B) end
	V.__index.Length = function(S) return math.abs(S.X) end
	V.__index.GetNormalized = function() return Vec(1) end
	local Traces = 0
	util = { TraceLine = function() Traces = Traces + 1; return { Hit = true, HitNonWorld = false, HitPos = Vec(0), Entity = "world" } end }
	hook = { Add = function() end }
	MASK_SOLID_BRUSHONLY = 0
	ACF = { InchToMm = 25.4, Ballistics = {
		GetPenetrationSetup = function() return 1, 100, 100, Vec(0), Vec(1) end,
		DoRicochet = function() return "Ricochet" end,
	} }
	function ACF.Ballistics.PenetrateMapEntity() end -- stands in for ACF's original
	debug.getinfo = function(F, W) return { short_src = "addons/acf-3/lua/acf/ballistics/world_pen_sh.lua", linedefined = 171 } end
	PB.ACFGuards = nil
	dofile(Root .. "lua/pb/sv_acf_guards.lua")
	local Ok = PB.ACFGuards.Install()
	Check(Ok == true and ACF.Ballistics.PenetrateMapEntity ~= nil, "acf guard: installs over the known ACF function")
	local Bullet = { Flight = Vec(1), Filter = {} }
	local R = ACF.Ballistics.PenetrateMapEntity(Bullet, { Entity = "func_brush", HitPos = Vec(0) })
	Check(R == false and Traces < 40 and PB.ACFGuards.Trips == 1, "acf guard: endless back-trace loop gives up (" .. Traces .. " traces)")
	debug.getinfo = function() return { short_src = "world_pen_sh.lua", linedefined = 999 } end
	PB.ACFGuards.Original = nil
	ACF.Ballistics.PenetrateMapEntity = function() end
	Check(PB.ACFGuards.Install() == false, "acf guard: skips a changed ACF function")
	ACF, util, hook, MASK_SOLID_BRUSHONLY, debug.getinfo = Saved.ACF, Saved.util, Saved.hook, Saved.MASK, Saved.debug_getinfo
end
