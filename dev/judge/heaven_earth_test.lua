-- Judge's headless test for slice 0, the heaven and earth contract (dev/docs/BUILD_PLAN.md section 4 "Heaven and earth").
-- Requirement ids: HE-PLACE (place value by time is heaven's only output), HE-SCALE (one scale where heaven and earth
-- meet), HE-ABSTRACT (the Abstract resolver from the same numbers).
--
--   luajit dev/judge/heaven_earth_test.lua "<addon root>/" [seed]
--
-- Loads lua/tw/sv_place.lua and lua/tw/sv_abstract.lua with dofile in plain LuaJIT. Cases are drawn at test time from
-- a seed taken from the clock (printed); pass the printed seed as the second argument to replay a failure.
-- Every number below marked "proposed" is the owner's to change (see dev/judge/README.md).

local Root = arg and arg[1] or "./"
if Root:sub(-1) ~= "/" and Root:sub(-1) ~= "\\" then Root = Root .. "/" end
local Seed = tonumber(arg and arg[2]) or ((os.time() * 7919 + math.floor(os.clock() * 1e6)) % 2147483646 + 1)
print(("seed=%d  (replay: luajit dev/judge/heaven_earth_test.lua \"%s\" %d)"):format(Seed, Root, Seed))

local Passed, Failed = 0, 0
local function Check(name, cond, detail)
	if cond then Passed = Passed + 1 print("PASS " .. name)
	else Failed = Failed + 1 print("FAIL " .. name .. (detail and (" -- " .. tostring(detail)) or "")) end
end

-- Own random source (Park-Miller): the code under test may call math.random without disturbing the cases.
local S = Seed
local function Rnd() S = (S * 16807) % 2147483647 return S / 2147483647 end
local function RF(a, b) return a + (b - a) * Rnd() end
local function RI(a, b) return a + math.floor(Rnd() * (b - a + 1)) end
local unpack = table.unpack or unpack
local NaN, Inf = 0 / 0, 1 / 0
local function Near(a, b, tol) return type(a) == "number" and a == a and math.abs(a - b) <= (tol or 1e-9) * (1 + math.abs(b)) end
local function Finite(x) return type(x) == "number" and x == x and x ~= Inf and x ~= -Inf end

local function Ser(v)
	if type(v) == "number" then return string.format("%.17g", v) end
	if type(v) ~= "table" then return tostring(v) end
	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. Ser(v[k]) end
	return "{" .. table.concat(parts, ",") .. "}"
end

-- Load ----------------------------------------------------------------------------------------------------------
local PlacePath, AbstractPath = Root .. "lua/tw/sv_place.lua", Root .. "lua/tw/sv_abstract.lua"
local function Exists(p) local f = io.open(p, "rb") if f then f:close() return true end return false end
local Missing = false
for _, p in ipairs({ PlacePath, AbstractPath }) do
	if not Exists(p) then print("MISSING " .. p) Missing = true end
end
if Missing then print("0 passed, 1 failed (code under test is missing)") os.exit(1) end

local Before = {}
for k in pairs(_G) do Before[k] = true end
TW = {} SERVER = true CLIENT = false AddCSLuaFile = function() end
for _, p in ipairs({ PlacePath, AbstractPath }) do
	local ok, err = pcall(dofile, p)
	if not ok then print("FAIL load " .. p .. " -- " .. tostring(err)) print("0 passed, 1 failed") os.exit(1) end
end
local Leaked = {}
for k in pairs(_G) do if not Before[k] and k ~= "TW" and k ~= "SERVER" and k ~= "CLIENT" and k ~= "AddCSLuaFile" then Leaked[#Leaked + 1] = tostring(k) end end
Check("load: no new globals besides TW", #Leaked == 0, table.concat(Leaked, ","))
local P, A = TW.Place, TW.Abstract
Check("load: TW.Place is a table with Write/Value/Clear/Prune/Sum", type(P) == "table" and type(P.Write) == "function"
	and type(P.Value) == "function" and type(P.Clear) == "function" and type(P.Prune) == "function" and type(P.Sum) == "function")
Check("load: TW.Abstract.Resolve is a function", type(A) == "table" and type(A.Resolve) == "function")
if type(P) ~= "table" or type(A) ~= "table" then print(("%d passed, %d failed"):format(Passed, Failed + 1)) os.exit(1) end

local Sides = { "red", "blue", "green" }
local function ClearAll() for _, s in ipairs(Sides) do P.Clear(s) end P.Clear("flood") P.Clear("hostile") end

local function Section(name, fn)
	local ok, err = pcall(fn)
	if not ok then Failed = Failed + 1 print("FAIL " .. name .. " raised an error -- " .. tostring(err)) end
end

-- HE-PLACE ------------------------------------------------------------------------------------------------------
Section("HE-PLACE", function()
	ClearAll()
	-- Value is read inside [from, to) and is 0 outside, for many random windows; other sides and other cells read 0.
	local bad, n = {}, 0
	for i = 1, 400 do
		local side, cell = Sides[RI(1, 3)], 100 + i
		local from = RF(-500, 5000)
		local to, v = from + RF(0.25, 300), RF(0.5, 8)
		if P.Write(side, cell, v, from, to) ~= true then bad[#bad + 1] = "write refused " .. i
		else
			local span = to - from
			local inside = { from, from + span * Rnd(), from + span * 0.999 }
			local outside = { from - RF(0.001, 500), to, to + RF(0.001, 500) }
			for _, t in ipairs(inside) do if not Near(P.Value(side, cell, t), v, 1e-7) then bad[#bad + 1] = ("inside t=%g got %s want %g"):format(t, tostring(P.Value(side, cell, t)), v) end end
			for _, t in ipairs(outside) do if P.Value(side, cell, t) ~= 0 then bad[#bad + 1] = ("outside t=%g got %s"):format(t, tostring(P.Value(side, cell, t))) end end
			for _, other in ipairs(Sides) do
				if other ~= side and P.Value(other, cell, from + span * 0.5) ~= 0 then bad[#bad + 1] = "leaked to side " .. other end
			end
			if P.Value(side, cell + 100000, from + span * 0.5) ~= 0 then bad[#bad + 1] = "leaked to another cell" end
		end
		n = n + 1
		if #bad > 3 then break end
	end
	Check("HE-PLACE window: value inside [from,to), 0 outside, sides and cells independent (400 random windows)", #bad == 0, bad[1])

	-- Two sides write the same cell and time with different values; each reads only its own.
	local c = 5000
	P.Write("red", c, 3, 0, 100) P.Write("blue", c, 5, 20, 80)
	Check("HE-PLACE two sides on one cell are independent", Near(P.Value("red", c, 50), 3) and Near(P.Value("blue", c, 50), 5)
		and Near(P.Value("red", c, 10), 3) and P.Value("blue", c, 10) == 0)

	-- Overlaps add (random values), and a partial overlap changes only the overlap.
	local bad2 = {}
	for i = 1, 100 do
		local cell, v1, v2, v3 = 6000 + i, RF(0.5, 3), RF(0.5, 3), RF(0.5, 3)
		P.Write("red", cell, v1, 0, 100) P.Write("red", cell, v2, 50, 150) P.Write("red", cell, v3, 60, 70)
		local want = { [25] = v1, [55] = v1 + v2, [65] = v1 + v2 + v3, [75] = v1 + v2, [125] = v2, [175] = 0 }
		for t, w in pairs(want) do if not Near(P.Value("red", cell, t), w, 1e-7) then bad2[#bad2 + 1] = ("t=%d got %s want %g"):format(t, tostring(P.Value("red", cell, t)), w) end end
	end
	Check("HE-PLACE overlapping writes on one cell add", #bad2 == 0, bad2[1])

	-- Clear removes one side only; the side can be written again.
	P.Write("red", 7000, 2, 0, 10) P.Write("blue", 7000, 4, 0, 10)
	P.Clear("red")
	Check("HE-PLACE Clear(side) empties that side only", P.Value("red", 7000, 5) == 0 and Near(P.Value("blue", 7000, 5), 4))
	Check("HE-PLACE a cleared side can be written again", P.Write("red", 7000, 2, 0, 10) == true and Near(P.Value("red", 7000, 5), 2))
	Check("HE-PLACE Clear on a bad side does not error", pcall(P.Clear, nil) and pcall(P.Clear, 5) and pcall(P.Clear, {}))

	-- Prune drops rows ended before t and keeps the rest.
	ClearAll()
	P.Write("red", 8000, 2, 0, 10) P.Write("red", 8000, 3, 0, 100) P.Write("blue", 8000, 7, 0, 5)
	P.Prune(-1e9)
	Check("HE-PLACE Prune far in the past drops nothing", Near(P.Value("red", 8000, 5), 5) and Near(P.Value("blue", 8000, 1), 7))
	P.Prune(50)
	Check("HE-PLACE Prune(t) drops rows that ended before t (all sides)", Near(P.Value("red", 8000, 5), 3) and P.Value("blue", 8000, 1) == 0)
	Check("HE-PLACE Prune(t) keeps rows still running at t", Near(P.Value("red", 8000, 75), 3))
	Check("HE-PLACE Prune on bad time does not error", pcall(P.Prune, nil) and pcall(P.Prune, NaN) and pcall(P.Prune, {}) and Near(P.Value("red", 8000, 75), 3))

	-- Hostile input: refused without error, storage does not grow.
	ClearAll()
	local base = { "red", 7, 2, 0, 10 }
	local bads = { [1] = { false, true, 5, {}, "" }, [2] = { 0, -1, 1.5, NaN, Inf, -Inf, {}, true },
		[3] = { NaN, Inf, -Inf, {}, true }, [4] = { NaN, Inf, -Inf, {}, true }, [5] = { NaN, Inf, -Inf, {}, true, 0, -3 } }
	local cases = { {}, { "red" }, { "red", 7 }, { "red", 7, 2 }, { "red", 7, 2, 0 } }
	for slot, list in pairs(bads) do
		for _, bv in ipairs(list) do local a = { unpack(base) } a[slot] = bv cases[#cases + 1] = a end
	end
	for slot = 1, 5 do local a = { unpack(base) } a[slot] = nil cases[#cases + 1] = { n = 5, unpack(a, 1, 5) } end
	cases[#cases + 1] = { "red", 7, 2, 10, 10 } cases[#cases + 1] = { "red", 7, 2, 10, 9 }
	local errs, accepted = {}, {}
	for i, a in ipairs(cases) do
		local ok, r = pcall(P.Write, unpack(a, 1, a.n or 5))
		if not ok then errs[#errs + 1] = i .. ": " .. tostring(r) elseif r == true then accepted[#accepted + 1] = i end
	end
	Check("HE-PLACE hostile Write calls (" .. #cases .. " kinds) raise no error", #errs == 0, errs[1])
	Check("HE-PLACE hostile Write calls are refused (return not true)", #accepted == 0, "accepted case(s) " .. table.concat(accepted, ","))
	local grew = 0
	for _, s in ipairs(Sides) do for cell = 1, 10 do for _, t in ipairs({ -5, 0, 5, 9.9 }) do if P.Value(s, cell, t) ~= 0 then grew = grew + 1 end end end end
	Check("HE-PLACE refused writes store nothing", grew == 0, grew .. " non-zero reads")
	collectgarbage() collectgarbage()
	local m0 = collectgarbage("count")
	for r = 1, 400 do for _, a in ipairs(cases) do pcall(P.Write, unpack(a, 1, a.n or 5)) end end
	collectgarbage() collectgarbage()
	Check("HE-PLACE 400 rounds of hostile writes grow memory under 1 MB", collectgarbage("count") - m0 < 1024, ("%.0f KB"):format(collectgarbage("count") - m0))
	local hv = { { nil, 1, 1 }, { "red", nil, 1 }, { "red", "x", 1 }, { "red", 1.5, 1 }, { "red", 1, NaN }, { "red", 1, Inf }, { "red", 1, {} }, { {}, 1, 1 }, { 5, 5, 5 } }
	local vbad = {}
	for i, a in ipairs(hv) do
		local ok, r = pcall(P.Value, a[1], a[2], a[3])
		if not ok or r ~= 0 then vbad[#vbad + 1] = i .. ":" .. tostring(r) end
	end
	Check("HE-PLACE Value on bad input returns 0 and does not error", #vbad == 0, vbad[1])
	local okh, rh = pcall(P.Write, "red", 8, 1e300, 0, 10)
	Check("HE-PLACE a huge value is refused or clamped to a finite number", okh and (rh ~= true or (Finite(P.Value("red", 8, 5)) and P.Value("red", 8, 5) < 1e300)), tostring(rh))
	Check("HE-PLACE huge or negative times do not error", pcall(P.Write, "red", 9, 1, -1e300, 1e300) and pcall(P.Write, "red", 9, 1, 1e308, 1e308 * 10))

	-- The row cap holds under a flood, one side's flood does not starve another, and Clear frees the side.
	ClearAll()
	local N, t0 = 30000, os.clock()
	for i = 1, N do P.Write("flood", i, 1, 0, 1e9) end
	local flood = os.clock() - t0
	local kept, probes = 0, 3000
	for _ = 1, probes do if P.Value("flood", RI(1, N), 5) > 0.5 then kept = kept + 1 end end
	local est = kept / probes * N
	print(("  (flood of %d writes took %.2f s; rows kept ~%d)"):format(N, flood, est))
	Check("HE-PLACE row cap: a flood of 30000 writes on one side keeps at most ~22500 rows (proposed cap 20000)", est <= 0.75 * N, ("about %d kept"):format(est))
	Check("HE-PLACE row cap is not tiny: at least 1000 rows per side (proposed)", est >= 1000, ("about %d kept"):format(est))
	Check("HE-PLACE a flooded side does not block another side", P.Write("blue", 1, 2, 0, 10) == true and Near(P.Value("blue", 1, 5), 2))
	P.Clear("flood")
	Check("HE-PLACE Clear frees a flooded side for new writes", P.Write("flood", 1, 1, 0, 10) == true and Near(P.Value("flood", 1, 5), 1))
	ClearAll()
end)

-- HE-SCALE ------------------------------------------------------------------------------------------------------
Section("HE-SCALE", function()
	local bad = {}
	for i = 1, 300 do
		local h, m, s, p, k = RF(-100, 100), RF(-100, 100), RF(0, 5), RF(-1000, 1000), RF(-100, 100)
		local got, want = P.Sum(h, m, s, p, k), h - s * m + p + k
		if not Near(got, want, 1e-9) then bad[#bad + 1] = ("Sum(%g,%g,%g,%g,%g)=%s want %g"):format(h, m, s, p, k, tostring(got), want) end
	end
	Check("HE-SCALE Sum = hurtW - selfRegard*harmW + place + knowing on 300 random inputs", #bad == 0, bad[1])
	local h, m, s, p, k = RF(1, 50), RF(1, 50), RF(0.5, 3), RF(1, 50), RF(1, 50)
	Check("HE-SCALE Sum counts nil terms as 0", Near(P.Sum(nil, nil, nil, nil, nil), 0) and Near(P.Sum(h, nil, nil, nil, nil), h)
		and Near(P.Sum(nil, m, s, nil, nil), -s * m) and Near(P.Sum(h, m, s, nil, k), h - s * m + k))
	Check("HE-SCALE Sum counts NaN and infinite terms as 0 (result stays finite)", Near(P.Sum(NaN, m, s, p, k), -s * m + p + k)
		and Near(P.Sum(h, Inf, s, p, k), h + p + k) and Near(P.Sum(h, m, NaN, p, k), h + p + k)
		and Near(P.Sum(h, m, s, -Inf, k), h - s * m + k) and Near(P.Sum(h, m, s, p, NaN), h - s * m + p))
	-- A one-for-one trade of equal worth is a loss when a life matters more to its owner than a kill.
	local lose, even, win, flip, mono = {}, {}, {}, {}, {}
	for i = 1, 200 do
		local X, sr = RF(1, 500), RF(1.01, 6)
		if not (P.Sum(X, X, sr, 0, 0) < 0) then lose[#lose + 1] = ("X=%g sr=%g"):format(X, sr) end
		if not Near(P.Sum(X, X, 1, 0, 0), 0, 1e-9) then even[#even + 1] = tostring(X) end
		local lowsr = RF(0, 0.99)
		if not (P.Sum(X, X, lowsr, 0, 0) > 0) then win[#win + 1] = ("X=%g sr=%g"):format(X, lowsr) end
		-- Raising place alone flips the sign: threshold is (sr-1)*X.
		local th = (sr - 1) * X
		local dlt = RF(0.01, 1) * X + 1e-6
		if not (P.Sum(X, X, sr, th - dlt, 0) < 0 and P.Sum(X, X, sr, th + dlt, 0) > 0) then flip[#flip + 1] = ("X=%g sr=%g"):format(X, sr) end
		local p1, p2 = RF(-100, 100), RF(-100, 100)
		if p1 < p2 and not (P.Sum(X, X, sr, p1, 0) < P.Sum(X, X, sr, p2, 0)) then mono[#mono + 1] = "x" end
	end
	Check("HE-SCALE selfRegard > 1: an equal one-for-one trade scores below zero (200 draws)", #lose == 0, lose[1])
	Check("HE-SCALE opposite: selfRegard = 1 makes the equal trade exactly even", #even == 0, even[1])
	Check("HE-SCALE opposite: selfRegard < 1 makes the equal trade positive (the sign is not hard-coded)", #win == 0, win[1])
	Check("HE-SCALE raising place value alone flips the trade from negative to positive", #flip == 0, flip[1])
	Check("HE-SCALE the sum rises with place value and with nothing else changed", #mono == 0)
end)

-- HE-ABSTRACT ---------------------------------------------------------------------------------------------------
local T0 = RF(0, 5000)
local function Rows(nA, nB, f)
	-- f(side, index, ids) -> row fields (Hp, W, SelfRegard, Hurt, Exits, Cell); Ids are a1.. and b1..
	local ids = { red = {}, blue = {} }
	for i = 1, nA do ids.red[i] = "a" .. i end
	for i = 1, nB do ids.blue[i] = "b" .. i end
	local rows = {}
	for _, spec in ipairs({ { "red", nA }, { "blue", nB } }) do
		for i = 1, spec[2] do
			local r = f(spec[1], i, ids)
			r.Id, r.Side = ids[spec[1]][i], spec[1]
			rows[#rows + 1] = r
		end
	end
	return rows, ids
end
local function Ctx(extra)
	local c = { Seconds = 60, Step = 1, Seed = Seed, T0 = T0 }
	for k, v in pairs(extra or {}) do c[k] = v end
	return c
end
local function Run(rows, ctx)
	local ok, out = pcall(A.Resolve, rows, ctx)
	if not ok then return nil, tostring(out) end
	return out
end
local function HurtAll(enemies, h) local t = {} for _, id in ipairs(enemies) do t[id] = h end return t end
local function Total(out, ids, key) local s = 0 for _, id in ipairs(ids) do s = s + (out.Rows[id].Hp or 0) end return s end

-- Conservation: the resolver's output accounts for every piece.
local function Conserve(rows, out, ctx)
	if type(out) ~= "table" or type(out.Rows) ~= "table" or type(out.Events) ~= "table" or type(out.Lost) ~= "table" then return "out lacks Rows/Events/Lost" end
	local byId, nIn = {}, 0
	for _, r in ipairs(rows) do byId[r.Id] = r nIn = nIn + 1 end
	local nOut = 0
	for id, o in pairs(out.Rows) do
		nOut = nOut + 1
		if not byId[id] then return "invented id " .. tostring(id) end
		if not (Finite(o.Hp) and o.Hp <= byId[id].Hp + 1e-9) then return "Hp rose or is not finite for " .. id end
		if (o.Dead == true) ~= (o.Hp <= 0) then return "Dead flag disagrees with Hp for " .. id end
		if o.Dead and byId[id].Hp <= 0 then return "row started dead" end
	end
	if nOut ~= nIn then return ("%d rows in, %d out"):format(nIn, nOut) end
	local cell, covered, deaths, lastT = {}, {}, 0, -1e300
	for id, r in pairs(byId) do cell[id] = r.Cell end
	for i, e in ipairs(out.Events) do
		if not (Finite(e.T) and e.T >= lastT - 1e-9 and e.T >= ctx.T0 - 1e-9 and e.T <= ctx.T0 + ctx.Seconds + (ctx.Step or 1) + 1e-9) then return ("event %d time %s out of order or outside the run"):format(i, tostring(e.T)) end
		lastT = e.T
		if e.Kind == "death" then
			deaths = deaths + 1
			local hit = false
			for _, id in ipairs({ e.Who or false, e.Whom or false }) do
				if id and byId[id] and out.Rows[id].Dead then hit = true covered[id] = true end
			end
			if not hit then return "death event names no dead row at event " .. i end
		elseif e.Kind == "moved" then
			local who = byId[e.Who]
			if not who then return "moved event names an unknown row" end
			if e.From ~= cell[e.Who] then return ("%s moved From %s but was in %s"):format(e.Who, tostring(e.From), tostring(cell[e.Who])) end
			local allowed = false
			for _, x in ipairs(who.Exits or {}) do if x == e.To then allowed = true end end
			if not allowed then return e.Who .. " moved to a cell not in its Exits" end
			cell[e.Who] = e.To
		else return "unknown event kind " .. tostring(e.Kind) end
	end
	local dead, lost = 0, {}
	for id, o in pairs(out.Rows) do
		if o.Dead then
			dead = dead + 1 lost[byId[id].Side] = (lost[byId[id].Side] or 0) + 1
			if not covered[id] then return id .. " died with no death event" end
		end
		if o.Cell ~= cell[id] then return ("%s ends in %s but its events end in %s"):format(id, tostring(o.Cell), tostring(cell[id])) end
	end
	if deaths ~= dead then return ("%d death events but %d dead rows"):format(deaths, dead) end
	for side, n in pairs(lost) do if (out.Lost[side] or 0) ~= n then return "Lost[" .. side .. "] is " .. tostring(out.Lost[side]) .. " but " .. n .. " died" end end
	for side, n in pairs(out.Lost) do if n ~= (lost[side] or 0) then return "Lost[" .. side .. "] counts deaths that did not happen" end end
	return nil
end

local function MixedFight(n, withExits)
	return Rows(n, n, function(side, i, ids)
		local cell = RI(1, 10)
		return { Cell = cell, Hp = RF(20, 200), W = RF(1, 5), SelfRegard = RF(0.5, 3), Exits = withExits and { cell % 10 + 1, (cell + 4) % 10 + 1 } or nil, Hurt = {} }
	end)
end
local function FillHurt(rows)
	for _, r in ipairs(rows) do
		for _, e in ipairs(rows) do if e.Side ~= r.Side and e.Cell == r.Cell then r.Hurt[e.Id] = RF(0.5, 3) end end
	end
	return rows
end

Section("HE-ABSTRACT basics", function()
	local rows = FillHurt(MixedFight(30, true))
	local copy = Ser(rows)
	local ctx = Ctx({ Place = function(side, cell, t) return (cell * 7) % 5 end })
	local out, err = Run(rows, ctx)
	Check("HE-ABSTRACT Resolve returns a result", out ~= nil, err)
	if not out then return end
	Check("HE-ABSTRACT never edits its input", Ser(rows) == copy)
	Check("HE-ABSTRACT conserves: every Id once, none invented, Hp never rises, Dead matches Hp, Lost matches death events, moves chain through Exits", Conserve(rows, out, ctx) == nil, Conserve(rows, out, ctx))
	local a, b = Run(rows, ctx), Run(rows, ctx)
	Check("HE-ABSTRACT one seed gives one outcome (two runs identical)", Ser(a) == Ser(b))
	local e1 = Run({}, Ctx())
	Check("HE-ABSTRACT an empty row list gives an empty outcome", e1 ~= nil and next(e1.Rows or { 1 }) == nil and #(e1.Events or { 1 }) == 0)
	local d, derr = Run({ { Id = "x", Side = "red", Cell = 1, Hp = 5, W = 1, SelfRegard = 1, Hurt = {} } }, { Seconds = 10, Seed = 1 })
	Check("HE-ABSTRACT works with Step, Place, T0 omitted (defaults)", d ~= nil and d.Rows.x and d.Rows.x.Hp == 5 and not d.Rows.x.Dead, derr)
end)

Section("HE-ABSTRACT the damage rate", function()
	-- A 1-on-1 where A wins: B dies at Hp_b / a, A keeps Hp_a - b * that. Holds for any step size.
	local bad = {}
	for i = 1, 24 do
		local ha, hb, a, b, step = RF(50, 200), RF(50, 200), RF(2, 10), RF(2, 10), ({ 0.25, 1, 2 })[RI(1, 3)]
		if ha / b > 1.4 * hb / a then
			local rows = { { Id = "A", Side = "red", Cell = 1, Hp = ha, W = 1, SelfRegard = 1.5, Hurt = { B = a } },
				{ Id = "B", Side = "blue", Cell = 1, Hp = hb, W = 1, SelfRegard = 1.5, Hurt = { A = b } } }
			local ctx = Ctx({ Step = step, Seconds = hb / a * 3 + 10 })
			local out, err = Run(rows, ctx)
			local tD = hb / a
			local tol = 2 * step * math.max(a, b) + 1e-6
			if not out then bad[#bad + 1] = err
			elseif not (out.Rows.B.Dead and not out.Rows.A.Dead) then bad[#bad + 1] = "wrong winner"
			elseif math.abs(out.Rows.A.Hp - (ha - b * tD)) > tol then bad[#bad + 1] = ("A Hp %g want %g step %g"):format(out.Rows.A.Hp, ha - b * tD, step) end
			if out then
				local ts
				for _, e in ipairs(out.Events) do if e.Kind == "death" then ts = e.T - ctx.T0 end end
				if not ts or math.abs(ts - tD) > 2 * step + 0.01 then bad[#bad + 1] = ("death at %s want %g"):format(tostring(ts), tD) end
			end
		end
	end
	Check("HE-ABSTRACT Hurt is hp per second: duels end when and with what Hp the rates say, at steps 0.25, 1 and 2", #bad == 0, bad[1])
end)

Section("HE-ABSTRACT take the fact away", function()
	local function Fight(hurtA, hurtB, cellB)
		local rows = Rows(6, 6, function(side, i, ids)
			local foes = side == "red" and ids.blue or ids.red
			local h = side == "red" and hurtA or hurtB
			return { Cell = (side == "blue" and cellB) or 1, Hp = 100, W = 2, SelfRegard = 1.5, Hurt = h and HurtAll(foes, h) or {} }
		end)
		local out, err = Run(rows, Ctx({ Seconds = 30 }))
		return rows, out, err
	end
	local function Sum(out, side) local s = 0 for id, o in pairs(out.Rows) do if id:sub(1, 1) == (side == "red" and "a" or "b") then s = s + o.Hp end end return s end
	local _, none = Fight(nil, nil, 1)
	local _, zero = Fight(0, 0, 1)
	Check("HE-ABSTRACT no Hurt anywhere: nobody loses Hp, nobody dies", none and Near(Sum(none, "red"), 600) and Near(Sum(none, "blue"), 600) and #none.Events == 0)
	Check("HE-ABSTRACT Hurt of zero equals no Hurt", zero and Near(Sum(zero, "red"), 600) and Near(Sum(zero, "blue"), 600))
	local _, both = Fight(3, 3, 1)
	Check("HE-ABSTRACT opposite: with Hurt present both sides lose Hp", both and Sum(both, "red") < 600 - 1 and Sum(both, "blue") < 600 - 1)
	local _, one = Fight(3, nil, 1)
	Check("HE-ABSTRACT a side whose rows have empty Hurt takes nothing off the other (it loses Hp, the other loses none)", one and Near(Sum(one, "red"), 600) and Sum(one, "blue") < 600 - 1)
	local _, apart = Fight(3, 3, 2)
	Check("HE-ABSTRACT Hurt acts only while both stay in one cell (rows in two cells, no exits: no damage)", apart and Near(Sum(apart, "red"), 600) and Near(Sum(apart, "blue"), 600))
end)

Section("HE-ABSTRACT strength decides", function()
	local function Winner(rows, ids)
		local out = Run(rows, Ctx({ Seconds = 200 }))
		if not out then return nil end
		local a, b = Total(out, ids.red), Total(out, ids.blue)
		return a > b + 1e-6 and "red" or b > a + 1e-6 and "blue" or "tie"
	end
	local right, total = 0, 0
	for i = 1, 100 do
		local n, strongRed = RI(3, 8), Rnd() < 0.5
		local f = RF(1.5, 3)
		local rows, ids = Rows(n, n, function(side, _, ids)
			local mult = ((side == "red") == strongRed) and f or 1
			return { Cell = 1, Hp = 100, W = 1, SelfRegard = 1.5, Hurt = HurtAll(side == "red" and ids.blue or ids.red, RF(1, 2) * mult) }
		end)
		local sr, sb = 0, 0
		for _, r in ipairs(rows) do local s = 0 for _, v in pairs(r.Hurt) do s = s + v end if r.Side == "red" then sr = sr + s else sb = sb + s end end
		local want = sr > sb and "red" or "blue"
		if sr / sb > 1.4 or sb / sr > 1.4 then total = total + 1 if Winner(rows, ids) == want then right = right + 1 end end
	end
	Check(("HE-ABSTRACT more total w*hurt wins (equal numbers, harder hitting): %d of %d, need 90%% (proposed)"):format(right, total), total >= 40 and right >= 0.9 * total)
	right, total = 0, 0
	for i = 1, 100 do
		local nSmall = RI(3, 6)
		local nBig = math.ceil(nSmall * RF(1.5, 3))
		local bigRed = Rnd() < 0.5
		local h = RF(1, 3)
		local rows, ids = Rows(bigRed and nBig or nSmall, bigRed and nSmall or nBig, function(side, _, ids)
			return { Cell = 1, Hp = 100, W = 1, SelfRegard = 1.5, Hurt = HurtAll(side == "red" and ids.blue or ids.red, h) }
		end)
		total = total + 1
		if Winner(rows, ids) == (bigRed and "red" or "blue") then right = right + 1 end
	end
	Check(("HE-ABSTRACT more total w*hurt wins (same hitting, more men): %d of %d, need 90%% (proposed)"):format(right, total), right >= 0.9 * total)
	-- Opposite: identical line-ups give no side an edge from its name or from where it sits in the list.
	local first, low, decided = 0, 0, 0
	for i = 1, 60 do
		local n = RI(3, 6)
		local hurts, hps = {}, {}
		for j = 1, n do hurts[j], hps[j] = RF(1, 3), RF(60, 140) end
		local nameLow, nameHigh = ({ "aaa", "bbb", "ccc" })[RI(1, 2)], "zzz"
		local firstIsLow = Rnd() < 0.5
		local ids = { [nameLow] = {}, [nameHigh] = {} }
		for j = 1, n do ids[nameLow][j], ids[nameHigh][j] = "L" .. j, "H" .. j end
		local rows = {}
		local order = firstIsLow and { nameLow, nameHigh } or { nameHigh, nameLow }
		for _, side in ipairs(order) do
			local foes = ids[side == nameLow and nameHigh or nameLow]
			for j = 1, n do rows[#rows + 1] = { Id = ids[side][j], Side = side, Cell = 1, Hp = hps[j], W = 1, SelfRegard = 1.5, Hurt = HurtAll(foes, hurts[j]) } end
		end
		local out = Run(rows, Ctx({ Seconds = 300 }))
		if out then
			local lo, hi = Total(out, ids[nameLow]), Total(out, ids[nameHigh])
			if math.abs(lo - hi) > 1e-6 then
				decided = decided + 1
				if lo > hi then low = low + 1 end
				if (lo > hi) == firstIsLow then first = first + 1 end
			end
		end
	end
	Check(("HE-ABSTRACT identical line-ups: no edge for the first-listed side (%d of %d decided) or the lower-named side (%d of %d), each within 30-70%% (proposed)"):format(first, decided, low, decided),
		decided < 10 or (first >= 0.3 * decided and first <= 0.7 * decided and low >= 0.3 * decided and low <= 0.7 * decided))
end)

-- Situation 6: outnumbered rows with a way out leave a cell worth nothing and hold one worth a lot.
Section("HE-ABSTRACT situation 6 (leave the worthless ground, hold the last base)", function()
	local rec
	local function Sit6(placeFn, srA, bExit, seed)
		local hA, hB = RF(0.5, 1.5), RF(6, 10)
		local w = RF(1, 5)
		local rows, ids = Rows(6, 18, function(side, _, ids)
			if side == "red" then return { Cell = 1, Hp = 1e5, W = w, SelfRegard = srA, Exits = { 2 }, Hurt = HurtAll(ids.blue, hA) } end
			return { Cell = 1, Hp = 1e5, W = w, SelfRegard = RF(1.2, 3), Exits = bExit and { 3 } or nil, Hurt = HurtAll(ids.red, hB) }
		end)
		rec = { calls = 0, sides = {}, cells = {}, tmin = 1e300, tmax = -1e300 }
		local ctx = Ctx({ Seed = seed or Seed, Place = function(side, cell, t)
			rec.calls = rec.calls + 1 rec.sides[side] = true rec.cells[side .. ":" .. tostring(cell)] = true
			rec.tmin, rec.tmax = math.min(rec.tmin, t), math.max(rec.tmax, t)
			return placeFn(side, cell, t)
		end })
		local out, err = Run(rows, ctx)
		return out, ids, rows, ctx, err
	end
	local function Left(out, ids, side, cell)
		local n = 0 for _, id in ipairs(ids[side]) do if out.Rows[id].Cell == cell then n = n + 1 end end
		return n / #ids[side]
	end
	local HIGH = 1e7
	local out, ids, rows, ctx, err = Sit6(function() return 0 end, RF(1.2, 3), false)
	if not out then Check("HE-ABSTRACT situation 6 runs", false, err) return end
	Check("HE-ABSTRACT outnumbered, exit open, place value 0 everywhere: at least 80% leave for the exit", Left(out, ids, "red", 2) >= 0.8, Left(out, ids, "red", 2))
	Check("HE-ABSTRACT the same fight conserves every piece", Conserve(rows, out, ctx) == nil, Conserve(rows, out, ctx))
	Check("HE-ABSTRACT the resolver asks Place about its own side's cells (the exit and the held cell) and keeps t inside the run",
		rec.cells["red:1"] and rec.cells["red:2"] and rec.tmin >= T0 - 1e-9 and rec.tmax <= T0 + 61, ("calls=%d t=[%g,%g]"):format(rec.calls, rec.tmin - T0, rec.tmax - T0))
	local hold = Sit6(function(side, cell) return (side == "red" and cell == 1) and HIGH or 0 end, RF(1.2, 3), false)
	Check("HE-ABSTRACT opposite: the same men on a cell of high place value stay (at least 80% still there)", hold and Left(hold, ids, "red", 1) >= 0.8, hold and Left(hold, ids, "red", 1))
	-- More place value never makes more men leave.
	local prev, mono, curve = 2, true, {}
	local srFixed = RF(1.2, 3)
	for _, v in ipairs({ 0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e7 }) do
		local o = Sit6(function(side, cell) return (side == "red" and cell == 1) and v or 0 end, srFixed, false)
		local f = o and Left(o, ids, "red", 2) or 2
		curve[#curve + 1] = ("%g:%.2f"):format(v, f)
		if f > prev + 1e-9 then mono = false end
		prev = f
	end
	Check("HE-ABSTRACT raising place value never makes more men leave (" .. table.concat(curve, " ") .. ")", mono)
	-- Self-regard is what makes a bad fight worth leaving: with none, men trade and stay.
	local brave = Sit6(function() return 0 end, 0, false)
	Check("HE-ABSTRACT opposite: with self_regard 0 the same outnumbered men do not flee (at least 80% stay)", brave and Left(brave, ids, "red", 1) >= 0.8, brave and Left(brave, ids, "red", 1))
	-- The stronger side does not flee a fight it is winning, and a high place value elsewhere does pull it away.
	local win = Sit6(function() return 0 end, RF(1.2, 3), true)
	local pulled = Sit6(function(side, cell) return (side == "blue" and cell == 3) and HIGH or 0 end, RF(1.2, 3), true)
	Check("HE-ABSTRACT opposite: the stronger side with an exit and no place value stays (at least 80%)", win and Left(win, ids, "blue", 1) >= 0.8, win and Left(win, ids, "blue", 1))
	Check("HE-ABSTRACT place value alone pulls even the winning side to another cell (at least 80% go)", pulled and Left(pulled, ids, "blue", 3) >= 0.8, pulled and Left(pulled, ids, "blue", 3))
	-- Place value is by time: held until t = T0+30, then nothing.
	local late = Sit6(function(side, cell, t) return (side == "red" and cell == 1 and t < T0 + 30) and HIGH or 0 end, RF(1.2, 3), false)
	local early, total = 0, 0
	if late then
		for _, e in ipairs(late.Events) do if e.Kind == "moved" then total = total + 1 if e.T < T0 + 30 - 2 then early = early + 1 end end end
	end
	Check(("HE-ABSTRACT place value by time: men hold while it lasts and leave after (%d of %d moves early, final at exit %.2f)"):format(early, total, late and Left(late, ids, "red", 2) or -1),
		late and total > 0 and early <= 0.1 * total and Left(late, ids, "red", 2) >= 0.8)
	-- With no Place in ctx the default is Place.Value, so a write by heaven moves the same men.
	ClearAll()
	local C
	for _, v in ipairs({ 1e30, 1e12, 1e9, 1e6, 1e4, 1e3, 1e2 }) do
		if P.Write("red", 1, v, T0 - 1, T0 + 1000) == true then C = P.Value("red", 1, T0) break end
	end
	P.Clear("red")
	local function DefaultLeft(withWrite)
		ClearAll()
		if withWrite and C then P.Write("red", 1, C, T0 - 1, T0 + 1000) end
		local rs, rids = Rows(6, 18, function(side, _, ids)
			if side == "red" then return { Cell = 1, Hp = 1e5, W = 1, SelfRegard = 2, Exits = { 2 }, Hurt = HurtAll(ids.blue, 1) } end
			return { Cell = 1, Hp = 1e5, W = 1, SelfRegard = 2, Hurt = HurtAll(ids.red, 8) }
		end)
		local o = Run(rs, { Seconds = 60, Seed = Seed, T0 = T0 })
		ClearAll()
		return o and Left(o, rids, "red", 2) or nil
	end
	local f0, f1 = DefaultLeft(false), DefaultLeft(true)
	Check(("HE-ABSTRACT default Place.Value: a write by heaven keeps men who would leave (left %s without, %s with the write; clamp max %s)"):format(tostring(f0), tostring(f1), tostring(C)),
		f0 and f1 and f0 >= 0.8 and f1 <= f0 and (C == nil or C < 200 or f1 <= 0.2))
end)

Section("HE-ABSTRACT cut runs and refused rows", function()
	local function Duel(extra) -- two valid rows, one fight cell, nothing leaves
		local rows = { { Id = "A", Side = "red", Cell = 1, Hp = 1e9, W = 1, SelfRegard = 1, Hurt = { B = 1 } },
			{ Id = "B", Side = "blue", Cell = 1, Hp = 1e9, W = 1, SelfRegard = 1, Hurt = {} } }
		for _, r in ipairs(extra or {}) do rows[#rows + 1] = r end
		return rows
	end
	local MAX = A.MAX_STEPS
	Check("HE-ABSTRACT MAX_STEPS is a positive whole number the test can read", type(MAX) == "number" and MAX >= 1 and MAX == math.floor(MAX), tostring(MAX))
	if type(MAX) ~= "number" then return end
	local o1 = Run(Duel(), Ctx({ Seconds = 60, Step = 1 }))
	Check("HE-ABSTRACT a run within MAX_STEPS says Steps = 60 and Cut = false", o1 and o1.Steps == 60 and o1.Cut == false, o1 and ("Steps=" .. tostring(o1.Steps) .. " Cut=" .. tostring(o1.Cut)))
	local o2 = Run(Duel(), Ctx({ Seconds = 10, Step = 0.5 }))
	Check("HE-ABSTRACT Steps counts steps of the given size (10 s at 0.5 = 20)", o2 and o2.Steps == 20 and o2.Cut == false, o2 and tostring(o2.Steps))
	local o3 = Run(Duel(), Ctx({ Seconds = MAX, Step = 1 }))
	Check("HE-ABSTRACT opposite: exactly MAX_STEPS steps is not a cut (Steps = MAX_STEPS, Cut = false)", o3 and o3.Steps == MAX and o3.Cut == false, o3 and ("Steps=" .. tostring(o3.Steps) .. " Cut=" .. tostring(o3.Cut)))
	local o4 = Run(Duel(), Ctx({ Seconds = MAX + 500, Step = 1 }))
	Check("HE-ABSTRACT asking for more than MAX_STEPS says Cut = true and Steps = MAX_STEPS", o4 and o4.Cut == true and o4.Steps == MAX, o4 and ("Steps=" .. tostring(o4.Steps) .. " Cut=" .. tostring(o4.Cut)))
	local o5 = Run(Duel(), Ctx({ Seconds = 60, Step = 60 / (MAX * 2) }))
	Check("HE-ABSTRACT a tiny step that needs 2x MAX_STEPS also says Cut = true", o5 and o5.Cut == true and o5.Steps == MAX, o5 and ("Steps=" .. tostring(o5.Steps) .. " Cut=" .. tostring(o5.Cut)))
	-- Refused rows: bad Hp or Cell stays in Rows, flagged, dead, no death event, not in Lost, and takes no part.
	local bads = {}
	local function Bad(id, f) local r = { Id = id, Side = "blue", Cell = 1, Hp = 100, W = 1, SelfRegard = 1, Hurt = { A = 50 } } f(r) bads[#bads + 1] = r end
	Bad("hp_nan", function(r) r.Hp = NaN end) Bad("hp_inf", function(r) r.Hp = Inf end) Bad("hp_zero", function(r) r.Hp = 0 end)
	Bad("hp_neg", function(r) r.Hp = -5 end) Bad("hp_str", function(r) r.Hp = "x" end) Bad("hp_nil", function(r) r.Hp = nil end)
	Bad("cell_zero", function(r) r.Cell = 0 end) Bad("cell_neg", function(r) r.Cell = -1 end) Bad("cell_frac", function(r) r.Cell = 1.5 end)
	Bad("cell_nil", function(r) r.Cell = nil end) Bad("cell_nan", function(r) r.Cell = NaN end) Bad("cell_str", function(r) r.Cell = "x" end)
	local rows = { { Id = "A", Side = "red", Cell = 1, Hp = 100, W = 1, SelfRegard = 1, Hurt = {} } }
	for _, r in ipairs(bads) do rows[#rows + 1] = r end
	rows[#rows + 1] = { Id = "ok", Side = "blue", Cell = 5, Hp = 40, W = 1, SelfRegard = 1, Hurt = {} }
	local copy = Ser(rows)
	local out, err = Run(rows, Ctx({ Seconds = 20 }))
	Check("HE-ABSTRACT a run with bad rows still returns a result", out ~= nil, err)
	if not out then return end
	Check("HE-ABSTRACT bad rows do not edit the input", Ser(rows) == copy)
	local missing, unflagged, notdead = {}, {}, {}
	for _, r in ipairs(bads) do
		local o = out.Rows[r.Id]
		if not o then missing[#missing + 1] = r.Id
		else
			if o.Refused ~= true then unflagged[#unflagged + 1] = r.Id end
			if o.Dead ~= true then notdead[#notdead + 1] = r.Id end
		end
	end
	Check("HE-ABSTRACT every bad row (12 kinds of bad Hp or Cell) stays in Rows exactly once", #missing == 0, table.concat(missing, ","))
	Check("HE-ABSTRACT every bad row has Refused = true", #unflagged == 0, table.concat(unflagged, ","))
	Check("HE-ABSTRACT every bad row is Dead", #notdead == 0, table.concat(notdead, ","))
	local ev, named = 0, {}
	for _, e in ipairs(out.Events) do
		if e.Kind == "death" or e.Who == nil then ev = ev + 1 end
		for _, b in ipairs(bads) do if e.Who == b.Id or e.Whom == b.Id then named[#named + 1] = b.Id end end
	end
	Check("HE-ABSTRACT a refused row has no event at all (no death, no move)", #named == 0, named[1])
	local lostBlue = 0
	for _, n in pairs({ out.Lost.blue or 0 }) do lostBlue = n end
	Check("HE-ABSTRACT refused rows are not counted in Lost", (out.Lost.blue or 0) == 0 and (out.Lost.red or 0) == 0, ("blue=%s red=%s"):format(tostring(out.Lost.blue), tostring(out.Lost.red)))
	Check("HE-ABSTRACT a refused row takes no part: the valid row that it 'hurts' keeps all its Hp", out.Rows.A and Near(out.Rows.A.Hp, 100) and not out.Rows.A.Dead, out.Rows.A and tostring(out.Rows.A.Hp))
	-- Opposite: a valid row is never Refused, in plain fights, in a mixed fight, and at the edge of validity.
	local plain = FillHurt(MixedFight(30, true))
	local po = Run(plain, Ctx())
	local refusedValid = 0
	if po then for _, r in ipairs(plain) do if po.Rows[r.Id].Refused then refusedValid = refusedValid + 1 end end end
	Check("HE-ABSTRACT opposite: no valid row in a 60-row fight is Refused", po ~= nil and refusedValid == 0, refusedValid)
	Check("HE-ABSTRACT opposite: the valid rows beside the bad ones (A and ok) are not Refused", not out.Rows.A.Refused and not out.Rows.ok.Refused and not out.Rows.ok.Dead)
	local edge = Run({ { Id = "e1", Side = "red", Cell = 1, Hp = 1e-6, W = 1, SelfRegard = 1, Hurt = {} }, { Id = "e2", Side = "red", Cell = 2 ^ 20, Hp = 1e12, W = 1, SelfRegard = 1, Hurt = {} } }, Ctx({ Seconds = 5 }))
	Check("HE-ABSTRACT opposite: tiny positive Hp, a large whole Cell and a huge Hp are valid, not Refused", edge and not edge.Rows.e1.Refused and not edge.Rows.e2.Refused and not edge.Rows.e1.Dead and not edge.Rows.e2.Dead)
end)

Section("HE-ABSTRACT cost", function()
	local rows = FillHurt(MixedFight(150, true))
	local ctx = Ctx({ Seconds = 60, Step = 1, Place = function(side, cell, t) return (cell * 7) % 5 end })
	local t0 = os.clock()
	local out, err = Run(rows, ctx)
	local dt = os.clock() - t0
	print(("  (300 rows, 60 s, step 1 took %.3f s; bound 3 s proposed)"):format(dt))
	Check("HE-ABSTRACT 300 rows for 60 s finish in under 3 s (proposed) and conserve", out ~= nil and dt < 3 and Conserve(rows, out, ctx) == nil, err or dt)
	-- Same run reading the real Place with one cell holding as many rows as the cap allows: a full store must stay cheap.
	ClearAll()
	local filled = 0
	for i = 1, 200000 do if P.Write("red", 1, 1, T0 + i * 0.001, T0 + 1000 + i * 0.001) == true then filled = filled + 1 else break end end
	local rows2 = Rows(150, 150, function(side, i, ids) return { Cell = 1, Hp = 100, W = 1, SelfRegard = 1.5, Exits = { 2, 3 }, Hurt = {} } end)
	local t1 = os.clock()
	local out2, err2 = Run(rows2, { Seconds = 60, Seed = Seed, T0 = T0 })
	local dt2 = os.clock() - t1
	ClearAll()
	print(("  (300 rows, 60 s, default Place with %d rows on the cell took %.3f s; bound 3 s proposed)"):format(filled, dt2))
	Check("HE-ABSTRACT 300 rows for 60 s on the real Place with a full cell finish in under 3 s (proposed)", out2 ~= nil and dt2 < 3, err2 or dt2)
end)

-- Blind to the test, and heaven never touches a body: text scan of the two files ---------------------------------
local function Strip(src)
	src = src:gsub("%-%-%[(=*)%[.-%]%1%]", "")
	return (src:gsub("%-%-[^\n]*", ""))
end
local Forbidden = { "Entity", "ents%.", "SetPos", "SetVelocity", "GetPos", "player%.", "Player%s*%(", "NPC", "NextBot", "IsValid", "game%.",
	"GetMap", "gm_%w+", "rp_%w+", "ttt_%w+", "judge", "Judge", "swarm", "gluatest", "GLuaTest", "run_tests", "tw_test", "TW_TEST", "IsTest", "dev/" }
local function Scan(text)
	local hits = {}
	for _, pat in ipairs(Forbidden) do
		local from = text:find("%f[%w_]" .. pat) or text:find(pat)
		if from then hits[#hits + 1] = pat end
	end
	return hits
end
Section("HE-ABSTRACT text scan", function()
	local planted = Scan("local e = Entity(1) e:SetPos(v)  game.GetMap() local x = 'gm_construct'")
	Check("scan self-test: a planted body touch, map name and test flag are all found", #planted >= 4, #planted)
	Check("scan self-test: the same words in comments are ignored", #Scan(Strip("-- Entity SetPos gm_construct judge\n--[[ ents. player. ]] local a = 1")) == 0)
	for _, p in ipairs({ PlacePath, AbstractPath }) do
		local f = io.open(p, "rb") local src = f:read("*a") f:close()
		local hits = Scan(Strip(src))
		Check("HE-PLACE/HE-ABSTRACT " .. p:match("[^/]+$") .. " touches no entity, player, map name or test flag", #hits == 0, table.concat(hits, ","))
	end
end)

print(("%d passed, %d failed"):format(Passed, Failed))
os.exit(Failed > 0 and 1 or 0)
