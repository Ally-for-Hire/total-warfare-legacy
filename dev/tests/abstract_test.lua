-- The abstract resolver (lua/tw/sv_abstract.lua): outcomes from the same numbers a body weighs, one seed one outcome.
return function(check, root)
	local savedTW = TW
	TW = {}
	dofile(root .. "lua/tw/sv_place.lua")
	dofile(root .. "lua/tw/sv_abstract.lua")
	local a, p = TW.Abstract, TW.Place

	local function Duel(extra)
		local rows = {
			{ Id = "a", Side = "red", Cell = 1, Hp = 100, W = 1, SelfRegard = 1, Hurt = { b = 10 }, Exits = { 2 } },
			{ Id = "b", Side = "blue", Cell = 1, Hp = 100, W = 1, SelfRegard = 1, Hurt = { a = 5 } },
		}
		for k, v in pairs(extra or {}) do rows[1][k] = v end
		return rows
	end
	local function Zero() return 0 end

	-- the stronger row wins a fight that nobody leaves
	local rows = Duel({ Exits = {} })
	local out = a.Resolve(rows, { Seconds = 30, Place = Zero })
	check(out.Rows.b.Dead and not out.Rows.a.Dead, "abstract: the row doing more hurt wins an even fight")
	check(out.Rows.a.Hp == 100 - 5 * 10 and out.Rows.b.Hp == 0, "abstract: hp follows hurt per second (a " .. out.Rows.a.Hp .. ")")
	check(out.Lost.blue == 1 and out.Lost.red == nil, "abstract: Lost counts deaths per side")
	local died = false
	for _, e in ipairs(out.Events) do if e.Kind == "death" and e.Who == "a" and e.Whom == "b" then died = true end end
	for _, e in ipairs(out.Events) do check(e.Kind ~= "death" or e.Whom ~= "a", "abstract: a death event names the victim in Whom, never the killer") end
	check(died, "abstract: the death is an event with who and by whom")
	check(rows[1].Hp == 100 and rows[2].Hp == 100 and rows[2].Cell == 1, "abstract: the input rows are never edited")
	check(out.Rows.a and out.Rows.b, "abstract: every id appears in the output")

	-- nobody is healed, nobody created, hp never below 0
	local total = 0
	for _, r in pairs(out.Rows) do check(r.Hp >= 0 and r.Hp <= 100, "abstract: hp stays within [0, start]") total = total + 1 end
	check(total == 2, "abstract: no row is created")

	-- leaving and holding come only out of the sum: the same row holds or goes as the numbers move
	local hold = a.Resolve(Duel(), { Seconds = 1, Place = Zero }) -- hurt 10 beats 0.5*5*... nothing worth leaving for
	check(hold.Rows.a.Cell == 1, "abstract: with no value elsewhere a row that wins its fight holds")
	local pull = a.Resolve(Duel(), { Seconds = 1, Place = function(_, c) return c == 2 and 50 or 0 end })
	check(pull.Rows.a.Cell == 2, "abstract: heaven's place value in the exit cell draws the row out of a fight")
	local pullb = a.Resolve(Duel({ SelfRegard = 0 }), { Seconds = 1, Place = function(_, c) return c == 2 and 5 or 0 end })
	check(pullb.Rows.a.Cell == 1, "abstract: place value below the hurt it is doing does not move it")
	local weak = Duel()
	weak[1].Hurt = { b = 1 }
	weak[2].Hurt = { a = 40 }
	local broke = a.Resolve(weak, { Seconds = 1, Place = Zero })
	check(broke.Rows.a.Cell == 2 and broke.Rows.a.Hp == 100, "abstract: a row taking more than it is worth to give breaks off on self regard alone")
	local brave = Duel()
	brave[1].Hurt = { b = 1 } brave[1].SelfRegard = 0 brave[2].Hurt = { a = 40 }
	check(a.Resolve(brave, { Seconds = 1, Place = Zero }).Rows.a.Cell == 1, "abstract: with no self regard the same row stays")
	local moved = false
	for _, e in ipairs(broke.Events) do if e.Kind == "moved" and e.Who == "a" and e.From == 1 and e.To == 2 then moved = true end end
	check(moved, "abstract: a move is an event with from and to")

	-- the default reads TW.Place, and a row cannot leave into a fight it would lose worse
	p.Write("red", 2, 500, 0, 100)
	check(a.Resolve(Duel(), { Seconds = 1 }).Rows.a.Cell == 2, "abstract: with no ctx.Place it reads TW.Place.Value")
	p.Clear("red")

	-- one seed, one outcome; the same ties broken the same way
	local tie = { { Id = "a", Side = "red", Cell = 1, Hp = 50, W = 1, SelfRegard = 1, Hurt = { b = 1 }, Exits = { 2, 3, 4, 5 } },
		{ Id = "b", Side = "blue", Cell = 1, Hp = 50, W = 1, SelfRegard = 1, Hurt = { a = 9 } } }
	local function Cells(seed) return a.Resolve(tie, { Seconds = 3, Seed = seed, Place = Zero }).Rows.a.Cell end
	check(Cells(7) == Cells(7) and Cells(12345) == Cells(12345), "abstract: one seed gives one outcome")

	-- hostile input is bounded and never errors
	local junk = a.Resolve({ 5, "x", {}, { Id = "z" }, { Id = "z", Hp = 9 }, { Id = "n", Side = "red", Cell = 0 / 0, Hp = 0 / 0, W = "w", Hurt = 7, Exits = { 0 / 0, -1, 1.5 } },
		{ Id = "k", Side = "red", Cell = 2, Hp = 10, W = math.huge, Hurt = { z = 0 / 0 } } }, { Seconds = 0 / 0, Step = -3, Seed = "s" })
	check(junk.Rows.z.Hp == 0 and junk.Rows.z.Dead and junk.Rows.n.Dead and junk.Rows.k.Hp == 10, "abstract: bad rows are dead or inert, each id once")
	check(next(a.Resolve(nil, nil).Rows) == nil and next(a.Resolve("x", 5).Events) == nil, "abstract: no rows, no context")
	local long = a.Resolve(Duel({ Exits = {} }), { Seconds = 1e12, Step = 1e-6, Place = Zero })
	check(long.Rows.a and long.Rows.b, "abstract: an absurd Seconds/Step is cut to MAX_STEPS and returns")

	-- a run cut at MAX_STEPS says so, and says how many steps it ran
	local whole = a.Resolve(Duel({ Exits = {} }), { Seconds = 5, Place = Zero })
	check(whole.Steps == 5 and whole.Cut == false, "abstract: a whole run reports its steps and Cut = false (" .. tostring(whole.Steps) .. ")")
	check(a.Resolve(Duel(), { Seconds = a.MAX_STEPS, Place = Zero }).Cut == false, "abstract: exactly MAX_STEPS is not a cut")
	check(long.Cut == true and long.Steps == a.MAX_STEPS, "abstract: an absurd Seconds/Step reports Cut = true and Steps = MAX_STEPS")
	local over = a.Resolve(Duel(), { Seconds = a.MAX_STEPS + 1, Place = Zero })
	check(over.Cut == true and over.Steps == a.MAX_STEPS, "abstract: one step past MAX_STEPS is a cut")
	check(a.Resolve(Duel(), { Seconds = math.huge, Place = Zero }).Cut == true, "abstract: an endless Seconds is a cut")
	local none = a.Resolve(Duel(), { Seconds = 0 / 0, Place = Zero })
	check(none.Steps == 0 and none.Cut == false, "abstract: nothing asked, nothing run, no cut")

	-- a row that cannot fight is refused, kept once, and is neither a death nor a loss
	local bad = a.Resolve({
		{ Id = "nohp", Side = "red", Cell = 1, Hp = 0 / 0, Hurt = { ok = 5 } },
		{ Id = "zero", Side = "red", Cell = 1, Hp = 0, Hurt = { ok = 5 } },
		{ Id = "inf", Side = "red", Cell = 1, Hp = math.huge, Hurt = { ok = 5 } },
		{ Id = "nocell", Side = "red", Cell = 1.5, Hp = 10, Hurt = { ok = 5 } },
		{ Id = "ok", Side = "blue", Cell = 1, Hp = 10, W = 1, Hurt = { nohp = 5, zero = 5, inf = 5, nocell = 5 } },
	}, { Seconds = 3, Place = Zero })
	for _, id in ipairs({ "nohp", "zero", "inf", "nocell" }) do
		check(bad.Rows[id] and bad.Rows[id].Refused == true and bad.Rows[id].Dead == true, "abstract: " .. id .. " is kept as refused")
	end
	check(bad.Rows.ok.Refused == nil and bad.Rows.ok.Hp == 10 and not bad.Rows.ok.Dead, "abstract: a refused row neither fights nor hurts a good one")
	check(#bad.Events == 0 and next(bad.Lost) == nil, "abstract: a refused row leaves no death event and no loss")
	local hurt = a.Resolve(Duel({ Exits = {} }), { Seconds = 30, Place = Zero })
	check(hurt.Rows.b.Dead and hurt.Rows.b.Refused == nil and hurt.Lost.blue == 1, "abstract: a row that dies in the fight is dead, not refused")
	TW = savedTW
end
