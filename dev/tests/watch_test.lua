-- The spectator view (sv_watch.lua): fights are ranked by how many enemies are close, one spot per fight.
return function(check, root)
	local saved = TW.Watch
	TW.Watch = nil
	dofile(root .. "lua/tw/sv_watch.lua")
	local w = TW.Watch
	local function Hostile(a, b) return a ~= b and not (a == "red" and b == "pink" or a == "pink" and b == "red") end
	local function F(base, x, y) return { Ent = base .. x, Base = base, Pos = Vector(x, y or 0, 0) } end
	-- a big fight at 0 (three red against two blue), a small one far away, allies side by side, a lone unit
	local fighters = { F("red", 0), F("red", 100), F("red", 200), F("blue", 300), F("blue", 400),
		F("red", 20000), F("blue", 20100), F("pink", 40000), F("red", 40100), F("blue", 90000) }
	local spots = w.Spots(fighters, Hostile)
	check(#spots == 2, "watch: two fights; allies side by side and a lone unit are not fights")
	check(spots[1].Score == 3 and spots[1].Pos.x < 1000 and spots[2].Pos.x >= 20000 and spots[2].Pos.x < 30000,
		"watch: the bigger fight comes first, and one spot stands for each fight")
	check(#w.Spots({}, Hostile) == 0, "watch: nobody fighting, no spots")
	-- The battle cam's pick (sv_ambience.lua) when no vehicle is under fire: the busiest fight among hundreds of soldiers,
	-- judged on a bounded sample so a 2 s timer never walks every pair.
	local crowd, asked = {}, 0
	for i = 1, 400 do crowd[i] = F(i % 2 == 0 and "red" or "blue", 50000 + (i % 40) * 30, math.floor(i / 40) * 30) end
	local function Counted(a2, b2) asked = asked + 1 return Hostile(a2, b2) end
	local busiest = w.Busiest(crowd, Counted)
	check(busiest and busiest.Score > 0 and busiest.Pos.x >= 50000, "watch: the busiest fight is found among 400 soldiers")
	check(asked <= w.SAMPLE * w.SAMPLE, "watch: the busiest fight is judged on a bounded sample (" .. asked .. " pairs)")
	check(w.Busiest({ F("red", 0), F("red", 50) }, Hostile) == nil and w.Busiest({}, Hostile) == nil, "watch: no fight, no pick")
	TW.Watch = saved
end
