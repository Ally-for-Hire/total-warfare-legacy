-- War placement (sv_war_place.lua): only real open sky counts as outdoors (TW.Nav.Outdoors). A trace that hits nothing has left the world (the
-- void under the map), which must never count as open sky.
return function(check, root)
	local saved = { util = util, CS = CONTENTS_SOLID, CW = CONTENTS_WATER, NC = TW.NetCheck, Every = timer.Create }
	CONTENTS_SOLID, CONTENTS_WATER = 1, 32
	TW.NetCheck = TW.NetCheck or {}
	local sky, contents = { Hit = true, HitSky = true, StartSolid = false }, 0
	util = setmetatable({
		TraceLine = function(t) for k, v in pairs(sky) do t.output[k] = v end return t.output end,
		PointContents = function() return contents end,
	}, { __index = saved.util })
	dofile(root .. "lua/tw/sv_war.lua")
	dofile(root .. "lua/tw/sv_war_place.lua")
	dofile(root .. "lua/tw/sv_problems.lua")
	check(TW.War.Place and TW.War.RunFix and TW.War.Problems and TW.War.Start, "war: start, placement and the problem list are one TW.War across three files")
	local out = TW.Nav.Outdoors
	check(out ~= nil, "war: one outdoors probe, TW.Nav.Outdoors")
	for _, f in ipairs({ "sv_war_place.lua" }) do
		local src = io.open(root .. "lua/tw/" .. f):read("*a")
		check(not src:find("HitSky == true", 1, true), "war: " .. f .. " asks TW.Nav.Outdoors, no sky trace of its own")
	end
	local p = Vector(0, 0, 0)
	check(out(p) == true, "war: ground under a skybox hit is outdoors")
	sky = { Hit = false, HitSky = false, StartSolid = false }
	check(out(p) == false, "war: a trace that hits nothing (left the world, under the map) is not outdoors")
	sky = { Hit = true, HitSky = true, StartSolid = true }
	check(out(p) == false, "war: a point inside solid is not outdoors")
	sky, contents = { Hit = true, HitSky = true, StartSolid = false }, 1
	check(out(p) == false, "war: solid contents at the point are not outdoors")
	contents = 32
	check(out(p) == false, "war: water is not outdoors ground")
	-- An aimed start stays on the aimed piece, even when the map reports no sky anywhere and a bigger piece lies under it.
	sky, contents = { Hit = true, HitSky = false, StartSolid = false }, 0
	local savedNav = TW.Nav
	local pos, comp = {}, {}
	for i = 1, 100 do pos[i], comp[i] = Vector(i * 100, 0, 0), 1 end      -- surface piece around the aim point
	for i = 101, 600 do pos[i], comp[i] = Vector(i * 100, 0, -5000), 2 end -- larger piece under the map
	TW.Nav = { Ready = true, Count = 600, Pos = pos, Comp = comp, DryComp = comp,
		Nearest = function(p) local b, bd for i = 1, 600 do local d = pos[i]:DistToSqr(p) if not bd or d < bd then b, bd = i, d end end return b end }
	local cands = TW.WarNavCandidates(Vector(500, 0, 0))
	local under = 0
	for _, c in ipairs(cands or {}) do if c.z < -1000 then under = under + 1 end end
	check(cands and #cands > 0 and under == 0, "war: an aimed start uses only the aimed (surface) piece, never a bigger one under the map")
	-- "Start war" (map-wide) keeps to the aimed height when areas lie at very different heights (owner), both under sky.
	sky = { Hit = true, HitSky = true, StartSolid = false }
	local function Heights(list)
		local hi, lo = 0, 0
		for _, q in ipairs(list or {}) do if q.z < -1000 then lo = lo + 1 else hi = hi + 1 end end
		return hi, lo
	end
	local hi, lo = Heights(TW.WarNavCandidates(nil, 40))
	check(hi > 0 and lo == 0, "war: a map-wide start aimed at the upper area stays at that height (" .. hi .. "/" .. lo .. ")")
	hi, lo = Heights(TW.WarNavCandidates(nil, -4900))
	check(lo > 0 and hi == 0, "war: a map-wide start aimed at the lower area stays at that height")
	hi, lo = Heights(TW.WarNavCandidates(nil, 20000))
	check(lo > 0 and hi == 0, "war: aimed at a height with no ground, it takes the largest open area")
	TW.Nav = savedNav
	util, CONTENTS_SOLID, CONTENTS_WATER = saved.util, saved.CS, saved.CW

	-- Ending a war removes only the bases the war made; hand-placed (persistent) bases stay and stay saved.
	local function FakeBase(war)
		local b = { Removed = false, War = war, Persist = not war }
		function b:GetWarMade() return self.War end
		function b:SetWarMade(v) self.War = v end
		function b:SetPersistent(v) self.Persist = v end
		function b:Remove() self.Removed = true end
		return b
	end
	local savedAB, savedZones, savedUnreg = TW.ActiveBases, TW.Zones, TW.UnregisterBase
	TW.UnregisterBase = function(b) b.Unregistered = true end
	local manual, made = FakeBase(false), FakeBase(false)
	TW.War.Tag(made)
	check(made.War == true and made.Persist == false, "war: a war-made base is tagged and never saved with the map")
	TW.ActiveBases = function() return { manual, made } end
	TW.Zones = { ClearAuto = function() end }
	TW.War.End(nil)
	check(made.Removed and not manual.Removed, "war: ending the war removes the war's bases and keeps a hand-placed base")
	check(made.Unregistered and not manual.Unregistered, "war: an ended base leaves the active list at once (a new war started now does not count it)")
	TW.War.End(nil, true)
	check(manual.Removed, "war: 'end all' removes every base")
	TW.ActiveBases, TW.Zones, TW.UnregisterBase = savedAB, savedZones, savedUnreg

	-- No ACF-3 (or one without the All-In-One controller): a war could place its bases and announce itself, and no
	-- vehicle would ever come. Start refuses with the sentence the problems list shows, and places nothing.
	if TW.NetCheck.Diagnose then
		local w = TW.War
		check(w.Blocked({ HasVehicleMod = true, HasController = true }) == nil and w.Blocked({ HasVehicleMod = true }) == nil, "war: with ACF-3 present nothing blocks a start")
		local noAcf, old = w.Blocked({ HasVehicleMod = false }), w.Blocked({ HasVehicleMod = true, HasController = false })
		check(type(noAcf) == "string" and noAcf:find("ACF-3", 1, true) ~= nil and type(old) == "string" and old:find("controller", 1, true) ~= nil,
			"war: a missing ACF-3 or a controller-less one blocks the start, in the problem list's words")
		TW.Providers.Register("soldier", { Available = function() return true end }) -- Total Warfare: our soldiers can fight with no vehicle mod
		check(w.Blocked({ HasVehicleMod = false, InfantryOn = true }) == nil and w.Blocked({ HasVehicleMod = false, InfantryOn = false }) ~= nil,
			"war: with infantry on, a missing vehicle mod blocks nothing (the soldier provider fights alone); with infantry off it still does")
		local sFacts, sPlace, sNote, placed, said = w.Facts, w.Place, TW.NotifyPlayer, 0, nil
		local sColor = Color
		Color = Color or function(r, g, b) return { r = r, g = g, b = b } end
		w.Facts = function() return { HasVehicleMod = false } end
		w.Place = function() placed = placed + 1 return {} end
		TW.NotifyPlayer = function(_, text) said = text end
		local okS, errS = pcall(w.Start, { Valid = true, IsValid = function() return true end }, { sides = 2 })
		check(okS and placed == 0 and said == noAcf, "war: Start places nothing without ACF-3 and tells the player why (" .. tostring(errS) .. " / " .. tostring(said) .. ")")
		w.Facts, w.Place, TW.NotifyPlayer, Color = sFacts, sPlace, sNote, sColor
	else
		check(false, "war: the diagnosis is loaded for the start check")
	end


end
