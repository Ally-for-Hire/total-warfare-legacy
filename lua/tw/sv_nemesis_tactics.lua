-- Commanders, how they fight: the warlord's temperament laid over the side's doctrine (sh_doctrine.lua D.Overlay) and over its
-- general's numbers (sv_general.lua). After sv_nemesis.lua.
local N = TW.Nemesis
N.View = N.View or setmetatable({}, { __mode = "k" }) -- base -> { Temper, Headless, From, Profile }

-- sh_doctrine.lua's D.Of is what every system asks how a side fights; the warlord's view goes in its Overlay slot, set
-- by plain assignment so a reload or a profiler wrapping D.Of can never make it call itself.
function TW.Doctrine.Overlay(side, profile)
	local view = side and N.View[side]
	if not view then return profile end
	if view.From ~= profile then view.From, view.Profile = profile, N.Doctrine(profile, view.Temper, view.Headless) end
	return view.Profile
end

local function SetOrders(general, orders)
	for _, key in ipairs(general.NemKeys or {}) do rawset(general.Cfg, key, nil) end
	local keys = {}
	for key, value in pairs(orders) do
		rawset(general.Cfg, key, value)
		keys[#keys + 1] = key
	end
	general.NemKeys = keys
end

N.War = N.War or setmetatable({}, { __mode = "k" }) -- base -> { Target, Until, Next }

--- The enemy base Base's warlord is marching on now, or nil. The infantry's raiders sweep toward it (sv_infantry.lua).
function N.Objective(base)
	local war = N.Enabled:GetBool() and N.War[base]
	if war and war.Target and war.Until > CurTime() and IsValid(war.Target) then return war.Target end
end

-- Declares and ends offensives; the general leans toward the target through WarAim (sv_general.lua G:Utility).
local function March(base, chief, headless, general)
	local now = CurTime()
	local war = N.War[base] or { Next = now + N.PUSH_FIRST }
	N.War[base] = war
	local lead = chief and not headless
	if war.Target and not (lead and now < war.Until and IsValid(war.Target) and TW.BasesHostile(base, war.Target)) then
		war.Target, war.Next = nil, now + (chief and N.REST[chief.Nature] or 180)
	end
	if lead and not war.Target and now >= war.Next then
		local foes = {}
		for _, other in ipairs(TW.ActiveBases()) do
			if other ~= base and TW.BasesHostile(base, other) then
				foes[#foes + 1] = { Name = other:GetFactionName(), Base = other, Dist = base:GetPos():Distance(other:GetPos()) }
			end
		end
		local foe = N.PickTarget(chief, foes)
		if foe then
			war.Target, war.Until = foe.Base, now + N.PUSH_FOR
			if N.Marched then N.Marched(base, chief, foe.Name) end
		end
	end
	if general then general.WarAim = war.Target and war.Target:GetPos() or nil end
end

--- Lays the warlord's temperament over Base's doctrine and general (nothing when commanders are off).
function N.Apply(base)
	local name = base:GetFactionName()
	local side = N.Enabled:GetBool() and N.State.Sides[name]
	local chief = side and N.ChiefOf(side)
	local headless = side and (N.Headless[name] or 0) > CurTime() or false
	local temper = chief and chief.Nature
	if temper or headless then
		local view = N.View[base]
		if not view or view.Temper ~= temper or view.Headless ~= headless then N.View[base] = { Temper = temper, Headless = headless } end
	else
		N.View[base] = nil
	end
	local general = base.TWState and base.TWState.General
	March(base, chief, headless, general)
	if not general then return end
	local heat = 0
	if chief then
		for _, other in ipairs(TW.ActiveBases()) do
			if other ~= base and TW.BasesHostile(base, other) then heat = math.max(heat, chief.Grudges[other:GetFactionName()] or 0) end
		end
	end
	SetOrders(general, side and N.Orders(temper, headless, heat) or {})
end
