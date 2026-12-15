-- Placer (lua/tw/sv_placer.lua): one site score for every placement. Any impossible criterion (no ground, water,
-- blocked, overlap within a vehicle lane, too steep) zeroes it; otherwise slope, road access and height dominance
-- weigh in. Ground comes from an injected probe, so every case here is a made-up terrain.
return function(check, root)
	dofile(root .. "lua/tw/sv_structure.lua")
	dofile(root .. "lua/tw/sv_placer.lua")
	local s, p = TW.Structure, TW.Placer

	local function Hut(hx, hy)
		return s.New({ Kind = "hut", X = 0, Y = 0, Z = 0, Pieces = { { X = 0, Y = 0, Z = 60, HX = hx or 100, HY = hy or 80, HZ = 60, Stage = 2 } } })
	end
	-- Terrain as a function of (x, y): returns ground z, wet, wall. Calls counts every probe.
	local calls = 0
	local function Terrain(fn) return function(x, y, z) calls = calls + 1 return fn(x, y, z) end end
	local flat = Terrain(function() return 0, false, false end)
	local hut = Hut()

	local score, site = p.Score(hut, 0, 0, 0, { Probe = flat })
	check(score > 0 and score <= 1 and site.X == 0 and site.Z == 0, "placer: flat dry open ground is a site (" .. tostring(score) .. ")")

	-- Impossible criteria zero the score and say why.
	local function Why(probe, x, y, extra)
		local ctx = extra or {}
		ctx.Probe = probe
		local sc, why = p.Score(hut, x or 0, y or 0, 0, ctx)
		return sc, why
	end
	local sc, why = Why(Terrain(function(x) return 0, x > 50, false end))
	check(sc == 0 and why == "wet", "placer: water under any part of the footprint refuses it (" .. tostring(why) .. ")")
	sc, why = Why(Terrain(function(x, y) return 0, false, y < -60 end))
	check(sc == 0 and why == "blocked", "placer: something solid in the footprint refuses it (" .. tostring(why) .. ")")
	sc, why = Why(Terrain(function(x) if x < -90 then return nil end return 0 end))
	check(sc == 0 and why == "no ground", "placer: an edge over a drop refuses it (" .. tostring(why) .. ")")
	sc, why = Why(Terrain(function(x) return x * 0.5 end))
	check(sc == 0 and why == "steep", "placer: a slope past the limit refuses it (" .. tostring(why) .. ")")
	sc, why = Why(Terrain(function() return "up", false, false end))
	check(sc == 0 and why == "no ground", "placer: a probe answer that is not a number is no ground")

	-- Slope: a gentle slope is allowed but scores below flat; a slope across the short side is caught too.
	local gentle = p.Score(hut, 0, 0, 0, { Probe = Terrain(function(x) return x * 0.1 end) })
	check(gentle > 0 and gentle < score, "placer: a gentle slope scores below flat (" .. gentle .. " < " .. score .. ")")
	local across = p.Score(Hut(400, 40), 0, 0, 0, { Probe = Terrain(function(_, y) return y * 0.5 end) })
	check(across == 0, "placer: a steep slope across the short side is caught")
	local _, stepSite = p.Score(hut, 0, 0, 0, { Probe = Terrain(function(x) return x * 0.1 end) })
	check(stepSite.Z == 10 and stepSite.Drop == 20, "placer: the site stands on its highest ground and reports the drop to fill")

	-- Overlap: an existing structure refuses the site, and so does one closer than a vehicle lane.
	local other = Hut()
	other.X = 0
	local ctx = { Probe = flat, Structures = { other } }
	sc, why = p.Score(hut, 150, 0, 0, ctx)
	check(sc == 0 and why == "overlap", "placer: overlapping a structure refuses it")
	sc, why = p.Score(hut, 250, 0, 0, ctx)
	check(sc == 0 and why == "overlap", "placer: 50 u from a structure leaves no vehicle lane, refused")
	check(p.Score(hut, 400, 0, 0, ctx) > 0, "placer: a lane's width away is fine")
	-- Yaw matters: a long hut fits beside the other only when turned to run alongside it.
	local long = Hut(300, 40)
	check(p.Score(long, 0, 300, 0, ctx) > 0, "placer: a long hut running alongside fits")
	check(p.Score(long, 0, 300, 90, ctx) == 0, "placer: the same hut turned across the gap does not")

	-- Road access: near the preferred distance beats far; no road at all is neutral.
	local roads = { { x = 0, y = 0 } }
	local nearRoad = p.Score(hut, 380, 0, 0, { Probe = flat, Roads = roads })
	local farRoad = p.Score(hut, 4000, 0, 0, { Probe = flat, Roads = roads })
	check(nearRoad > farRoad, "placer: a site by the road beats one far from it (" .. nearRoad .. " > " .. farRoad .. ")")
	check(p.Score(hut, 4000, 0, 0, { Probe = flat, Roads = {} }) == p.Score(hut, 4000, 0, 0, { Probe = flat }), "placer: no road known is neutral")
	-- A footprint (grown by half the lane) may not cross a road: a point, or a segment between consecutive points of
	-- one road (a point with Break starts a new road), in the site's turned frame.
	local function RoadWhy(template, x, y, yaw, rs)
		local sc2, why2 = p.Score(template, x, y, yaw, { Probe = flat, Roads = rs })
		return sc2 == 0 and why2 or "ok"
	end
	check(RoadWhy(hut, 0, 0, 0, { { x = 0, y = 0 } }) == "road", "placer: a road point under the footprint refuses it")
	local corner = { { x = 50, y = 200 }, { x = 200, y = 50 } }
	check(RoadWhy(hut, 0, 0, 0, corner) == "road", "placer: a road segment cutting a corner refuses it, both ends outside")
	check(RoadWhy(hut, 0, 0, 0, { corner[1], { x = 200, y = 50, Break = true } }) == "ok", "placer: two roads are not joined across a Break")
	check(RoadWhy(hut, 300, 0, 0, { { x = 0, y = 0 } }) == "ok" and RoadWhy(hut, 0, 240, 0, { { x = -500, y = 0 }, { x = 500, y = 0 } }) == "ok",
		"placer: a road three half extents off is allowed")
	local along = { { x = -500, y = 200 }, { x = 500, y = 200 } }
	check(RoadWhy(long, 0, 0, 0, along) == "ok" and RoadWhy(long, 0, 0, 90, along) == "road", "placer: the road test turns with the site")
	-- Centre: a bell on the distance to ctx.Centre, weighed only when the want gives it weight.
	local centre = { x = 0, y = 0 }
	local nearC = p.Score(hut, 200, 0, 0, { Probe = flat, Centre = centre, Want = { Centre = 1 } })
	local farC = p.Score(hut, 3000, 0, 0, { Probe = flat, Centre = centre, Want = { Centre = 1 } })
	check(nearC > farC, "placer: with Centre weight a near site beats a far one (" .. nearC .. " > " .. farC .. ")")
	check(p.Score(hut, 200, 0, 0, { Probe = flat, Centre = centre }) == p.Score(hut, 3000, 0, 0, { Probe = flat, Centre = centre }),
		"placer: no Centre weight is neutral")

	-- Height dominance: weighed only when asked for, and only then probed around the site.
	local hill = Terrain(function(x, y) return 400 - math.sqrt(x * x + y * y) * 0.2 end)
	local want = { Height = 1 }
	local top = p.Score(hut, 0, 0, 0, { Probe = hill, Want = want })
	local hollow = p.Score(hut, 0, 0, 0, { Probe = Terrain(function(x, y) return math.sqrt(x * x + y * y) * 0.2 end), Want = want })
	check(top > hollow, "placer: a hilltop beats a hollow for a site that wants height (" .. top .. " > " .. hollow .. ")")
	calls = 0
	p.Score(hut, 0, 0, 0, { Probe = hill })
	local plain = calls
	calls = 0
	p.Score(hut, 0, 0, 0, { Probe = hill, Want = want })
	check(calls > plain, "placer: the ring around the site is probed only when height counts (" .. plain .. " vs " .. calls .. ")")
	check(plain <= p.MAX_PROBES and calls <= p.MAX_PROBES, "placer: probes per site stay bounded")
	calls = 0
	p.Score(Hut(2048, 2048), 0, 0, 0, { Probe = flat, Want = want })
	check(calls <= p.MAX_PROBES, "placer: the largest footprint still stays under the probe bound (" .. calls .. ")")

	-- The engine probe: one brush trace down, built on the first call (the mock's floor is at z 0).
	local savedPC = util.PointContents
	util.PointContents = function() return 0 end
	local gz, wet, wall = p.EngineProbe(10, 20, 100)
	util.PointContents = savedPC
	check(gz == 0 and wet == false and not wall, "placer: the engine probe finds the ground under a point (" .. tostring(gz) .. ")")

	-- Best: the highest score wins, impossible ones are counted by reason, nothing possible gives nil.
	local wetLeft = Terrain(function(x) return 0, x < -1000, false end)
	local cands = { { x = -2000, y = 0 }, { x = 4000, y = 0 }, { x = 380, y = 0 }, { x = 150, y = 0 } }
	local best, bestScore, fails = p.Best(hut, cands, { Probe = wetLeft, Roads = roads, Structures = { other } })
	check(best and best.X == 380 and bestScore == nearRoad, "placer: Best takes the highest-scoring candidate")
	check(fails.wet == 1 and fails.overlap == 1, "placer: Best counts the refusals by reason")
	check(p.Best(hut, { { x = -2000, y = 0 } }, { Probe = wetLeft }) == nil, "placer: no possible candidate gives nil")
	local tie = p.Best(hut, { { x = 9000, y = 0 }, { x = -9000, y = 0 } }, { Probe = flat })
	check(tie.X == 9000, "placer: equal scores go to the first candidate")
	local yields = 0
	p.Best(hut, cands, { Probe = wetLeft, Roads = roads, Structures = { other } }, function() yields = yields + 1 end)
	check(yields == #cands, "placer: Best yields once per candidate it looks at, so a job can pause between them (" .. yields .. ")")

	-- Hostile input: refused or bounded, never trusted.
	check(p.Score(hut, 0 / 0, 0, 0, { Probe = flat }) == 0, "placer: a position that is not a number is refused")
	check(p.Score(nil, 0, 0, 0, { Probe = flat }) == 0, "placer: no structure is refused")
	check(p.Score(hut, 0, 0, 0, {}) == 0, "placer: no ground probe is refused")
	local wild = { Slope = 1e9, MaxSlope = -5 }
	local gentle = Terrain(function(x) return x * 0.1, false, false end)
	local wildScore, wildWhy = p.Score(hut, 0, 0, 0, { Probe = gentle, Want = wild })
	check(wildScore == 0 and wildWhy == "steep" and p.Score(hut, 0, 0, 0, { Probe = flat, Want = wild }) == 1,
		"placer: wild weights are clamped (the slope limit to 0.05: a 0.1 slope is refused, flat ground scores 1)")
	local many = {}
	for i = 1, p.MAX_CANDIDATES + 50 do many[i] = { x = i * 1000, y = 0 } end
	calls = 0
	p.Best(hut, many, { Probe = flat })
	local perSite = calls
	calls = 0
	p.Score(hut, 0, 0, 0, { Probe = flat })
	check(perSite <= calls * p.MAX_CANDIDATES, "placer: Best looks at no more than MAX_CANDIDATES sites")
end
