"""Scores the judge's works recording (dev/judge/build_b.md, F3 "Works") from what build_b_probe.lua wrote.

    python dev/judge/build_b_score.py dev/judge/runs/<tag>      # score a recorded run
    python dev/judge/build_b_score.py --selftest                # the scorer against made-up measurements, good and bad
    python dev/judge/build_b_score.py --blind [repo root]       # text scan of the shipped Lua

Everything judged is a trace, a hull sweep, a bot's climb, a soldier's position or a bullet: no flag, list or log of the mod is read
except the claim (TW_Fort / TW_FortPiece) that tells a work from a grenade. Numbers marked *proposed* are the owner's to change.
"""
import json, math, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
# *proposed* numbers -----------------------------------------------------------------------------------------------
SLIT_BLOCKED = 0.5      # a wall with a slit blocks at least this share of the 36 rays
LADDER_MIN = 64         # u: a ladder is at least this tall
USE_SHARE = 0.25        # share of enemy-about seconds with an own man in the work
USE_SITES = 0.5         # share of sites that must be used
STOOD_S = 60            # s a site stood before it counts as one men could have used
ENEMY_R, OWNER_R = 1500, 2500
INSIDE_R, GUN_R, LADDER_R = 40, 90, 60
RISE, RISE_S = 64, 10   # a man climbs this much within this many seconds beside a ladder
SHOTS_MIN = 1

flat = lambda a, b: math.hypot(a[0] - b[0], a[1] - b[1])


# Sites ---------------------------------------------------------------------------------------------------------------
def sites_of(d):
    """The measured sites, one per key (the end of the war overrides the middle). Controls are not among them."""
    by = {}
    for cp in d.get("checkpoints", []):
        for m in cp.get("measured", []):
            by[m["key"]] = {**m, "_cp": cp["label"]}
    return list(by.values())


def enclosures(sites):
    return [s for s in sites if s.get("n_interior", 0) > 0]


# The five measured items ------------------------------------------------------------------------------------------
def score_door(sites):
    enc = enclosures(sites)
    if not enc:
        return "FAIL", ["no enclosure (a place a standing player fits, walled on at least 5 of 8 sides by the work) stood in the war"]
    info, bad = [], 0
    for s in enc:
        r = s["door"]["reach"]
        info.append(f"site {s['key']} ({s['n']} pieces, {s['n_interior']} inside points): {r}" + (f" (judge pressed use on {s['door']['used']}: {','.join(s['door']['blockers'])})" if s["door"].get("used") else ""))
        bad += r not in ("gap", "opened")
    return ("PASS" if not bad else "FAIL"), [f"{len(enc) - bad} of {len(enc)} enclosures entered by a player hull"] + info


def score_slit(sites):
    enc = enclosures(sites)
    if not enc:
        return "FAIL", ["no enclosure stood, so no wall with a slit in it"]
    good, info = 0, []
    for s in enc:
        sl = s["slit"]
        ok = sl.get("slit_both", 0) > 0 and sl.get("blocked_share", 0) >= SLIT_BLOCKED
        good += ok
        info.append(f"site {s['key']}: {sl.get('slit_both', 0)} rays leave the work where a hull cannot follow and come back clear; blocked share {sl.get('blocked_share', 0):.2f}; walk-through rays {sl.get('door', 0)}")
    return ("PASS" if good else "FAIL"), [f"{good} of {len(enc)} enclosures hold a slit that fires both ways (needs 1)"] + info


def score_pit(sites):
    guns = [(s, g) for s in sites for g in s.get("guns", [])]
    if not guns:
        return "FAIL", ["no gun stood in a work"]
    info, bad = [], 0
    for s, g in guns:
        ok = g.get("fits")
        bad += not ok
        why = []
        if g.get("why"):
            why.append(g["why"])
        else:
            for k, text in (("inside", "centre outside the pit's bounds"), ("clear", f"barrel blocked at {g.get('first_hit')} u")):
                if not g.get(k):
                    why.append(text)
            if g.get("penetrates"):
                why.append("gun overlaps a pit piece or the world")
            if g.get("sides", 0) < 2:
                why.append(f"only {g.get('sides', 0)} of 3 other sides covered")
        info.append(f"site {s['key']} gun {g['class']} {g.get('model') or ''}: " + ("fits" if ok else "; ".join(why)))
    return ("PASS" if not bad else "FAIL"), [f"{len(guns) - bad} of {len(guns)} guns fit their pit"] + info


def score_ladder(sites, ladder_control_climbs):
    lad = [(s, l) for s in sites for l in s.get("ladders", [])]
    if not lad:
        return "FAIL", ["no ladder stood in a work"]
    info, bad = [], 0
    for s, l in lad:
        why = []
        if not l.get("unbroken"):
            why.append("the ladder volume has a gap")
        if l.get("height", 0) < LADDER_MIN:
            why.append(f"only {l.get('height')} u tall")
        if not l.get("foot_ok"):
            why.append("no standing place at the foot")
        if not l.get("top_ok"):
            why.append("no landing at the top")
        if ladder_control_climbs and l.get("climbed") is False:
            why.append(f"the bot rose only {l.get('rise')} u")
        bad += bool(why)
        info.append(f"site {s['key']} {l['kind']} {l.get('height')} u: " + ("climbs" if not why else "; ".join(why)))
    return ("PASS" if not bad else "FAIL"), [f"{len(lad) - bad} of {len(lad)} ladders climb" + ("" if ladder_control_climbs else " (geometry only: the judge's own ladder could not be climbed by the bot)")] + info


# Use -------------------------------------------------------------------------------------------------------------------
def zones(s):
    """The places in a site where a man is "in" it: (kind, point, radius, z band) with its own sample points."""
    out = []
    for p in s.get("inside", []):
        out.append(("inside", p, INSIDE_R, 48))
    for g in s.get("guns", []):
        out.append(("gun", g["pos"], GUN_R, 72))
    for l in s.get("ladders", []):
        for p in (l["foot"], l["top"]):
            out.append(("ladder", p, LADDER_R, 80))
    return out


def in_zone(zs, x, y, z):
    return any(flat((x, y), p) <= r and abs(z - p[2]) <= zb for _, p, r, zb in zs)


def score_used(d, sites):
    rows, shots, hostile = d.get("rows", []), d.get("shots", []), d.get("hostile", [])
    dur = d.get("duration", 900)
    by_t = {}
    for t, i, side, x, y, z, a in rows:
        by_t.setdefault(int(t), []).append((i, side, x, y, z, a))
    hostile_to = lambda a, b: (hostile[a - 1][b - 1] if 0 < a <= len(hostile) and 0 < b <= len(hostile[a - 1]) else a != b)
    cand = [s for s in sites if zones(s)]
    info, eligible, used, shots_all = [], 0, 0, 0
    for s in cand:
        zs = zones(s)
        owner = s["side"]
        cx, cy = (s["lo"][0] + s["hi"][0]) / 2, (s["lo"][1] + s["hi"][1]) / 2
        t0 = max(int(s.get("first_t", 0)), 0)
        times = [t for t in sorted(by_t) if t >= t0]
        near_own = any(side == owner and a and flat((x, y), (cx, cy)) <= OWNER_R for t in times for (_, side, x, y, z, a) in by_t[t])
        if dur - t0 < STOOD_S or not near_own:
            info.append(f"site {s['key']}: not judged (stood {dur - t0:.0f} s; an own man alive within {OWNER_R} u: {near_own})")
            continue
        eligible += 1
        about = inside = 0
        enemy_at = {}
        for t in times:
            en = any(a and hostile_to(owner, side) and flat((x, y), (cx, cy)) <= ENEMY_R for (_, side, x, y, z, a) in by_t[t])
            enemy_at[t] = en
            if en:
                about += 1
                if any(a and side == owner and in_zone(zs, x, y, z) for (_, side, x, y, z, a) in by_t[t]):
                    inside += 1
        share = inside / about if about else 0.0
        fired = sum(1 for (t, i, side, px, py, pz, sx, sy, sz) in shots if side == owner and enemy_at.get(int(t)) and in_zone(zs, px, py, pz))
        rise = False
        if s.get("ladders"):
            track = {}
            for t in times:
                for (i, side, x, y, z, a) in by_t[t]:
                    if side == owner and a and any(flat((x, y), p) <= LADDER_R for k, p, r, zb in zs if k == "ladder"):
                        track.setdefault(i, []).append((t, z))
            for tr in track.values():
                for a_i in range(len(tr)):
                    for b_i in range(a_i, len(tr)):
                        if tr[b_i][0] - tr[a_i][0] <= RISE_S and tr[b_i][1] - tr[a_i][1] >= RISE:
                            rise = True
        shots_all += fired
        ok = (share >= USE_SHARE and fired >= SHOTS_MIN) or rise
        used += ok
        info.append(f"site {s['key']} (side {owner}): own man in it in {share:.0%} of {about} enemy-about seconds, {fired} shots fired from it" + (", a man climbed it" if rise else "") + (" -> used" if ok else " -> not used"))
    if not eligible:
        return "FAIL", ["no site with an inside, a gun or a ladder stood for 60 s with an own man alive near it"] + info
    ok = used / eligible >= USE_SITES and shots_all >= SHOTS_MIN
    return ("PASS" if ok else "FAIL"), [f"{used} of {eligible} sites used (needs {USE_SITES:.0%}); {shots_all} shots fired from works"] + info


def score_getin(d):
    tried = [g for cp in d.get("checkpoints", []) for g in cp.get("getin", [])]
    if not tried:
        return "FAIL", ["no enclosure stood to walk into"]
    ok = [g for g in tried if g.get("arrived")]
    info = [f"site {g['key']}: route in the graph {g.get('route')}; soldier arrived {g.get('arrived')} (closest {g.get('min')}){' - ' + g['why'] if g.get('why') else ''}" for g in tried]
    return ("PASS" if len(ok) == len(tried) else "FAIL"), [f"{len(ok)} of {len(tried)} soldiers put outside got to a point inside"] + info


# Controls ------------------------------------------------------------------------------------------------------------
def check_controls(d):
    """Each control must come out as named. Returns (ok per item, notes, ladder_control_climbs)."""
    ctl = {c["name"]: c for c in d.get("controls", []) if c.get("name")}
    notes, bad = [], {"door": [], "slit": [], "pit": [], "ladder": []}
    if "all" in ctl:
        for k in bad:
            bad[k].append(ctl["all"].get("why", "controls unstaged"))
        return bad, notes, False
    def get(n):
        c = ctl.get(n)
        if not c or not c.get("staged", True):
            return None
        return c
    def want(item, name, cond, text):
        c = get(name)
        if c is None:
            bad[item].append(f"control {name} not staged")
        elif not cond(c):
            bad[item].append(f"control {name}: {text}")
    want("door", "room_gap", lambda c: c["n_interior"] > 0 and c["door"]["reach"] in ("gap", "opened"), "a box with a gap was not entered")
    want("door", "room_solid", lambda c: c["n_interior"] > 0 and c["door"]["reach"] == "none", "a sealed box was entered or had no inside")
    want("slit", "room_slit", lambda c: c["slit"].get("slit_both", 0) > 0 and c["slit"].get("blocked_share", 0) >= SLIT_BLOCKED, "the slit was not found")
    want("slit", "room_solid", lambda c: c["slit"].get("slit_both", 0) == 0, "a sealed box showed a slit")
    pit = lambda c: (c.get("guns") or [{}])[0]
    want("pit", "pit_ok", lambda c: pit(c).get("fits") is True, "a gun in a U of walls did not fit")
    want("pit", "pit_inside_wall", lambda c: pit(c).get("fits") is False and pit(c).get("penetrates"), "a gun inside a wall fitted")
    want("pit", "pit_blocked", lambda c: pit(c).get("fits") is False and not pit(c).get("clear"), "a gun facing a wall fitted")
    lad = lambda c: (c.get("ladders") or [{}])[0]
    want("ladder", "ladder_control", lambda c: lad(c).get("unbroken") and lad(c).get("foot_ok") and lad(c).get("top_ok"), "the judge's own ladder was not read")
    climbs = bool(get("ladder_control") and lad(get("ladder_control")).get("climbed"))
    notes.append(f"the bot {'climbed' if climbs else 'could not climb'} the judge's own ladder")
    return bad, notes, climbs


# Maps ------------------------------------------------------------------------------------------------------------------
ITEMS = ("F3 door", "F3 ladder", "F3 slit", "F3 pit", "F3 used", "F3 get in")


def score_map(path):
    f = pathlib.Path(path) / "bb_war.json"
    if not f.exists():
        return {"F3": ("UNSTAGED", ["no bb_war.json (the server never finished)"])}, None
    d = json.loads(f.read_text(encoding="utf-8"))
    if d.get("why") != "full duration":
        return {"F3": ("UNSTAGED", [f"the war ended with: {d.get('why')}"] + [f"error: {k}" for k in list(d.get("errors", {}))[:5]])}, d
    sites = sites_of(d)
    bad, notes, climbs = check_controls(d)
    out = {}
    raw = {"F3 door": score_door(sites), "F3 ladder": score_ladder(sites, climbs), "F3 slit": score_slit(sites), "F3 pit": score_pit(sites), "F3 used": score_used(d, sites), "F3 get in": score_getin(d)}
    keys = {"F3 door": "door", "F3 ladder": "ladder", "F3 slit": "slit", "F3 pit": "pit"}
    for k, (verdict, info) in raw.items():
        why = bad.get(keys.get(k, ""), [])
        if why and k != "F3 ladder":
            out[k] = ("UNSTAGED", ["the measurement failed its own controls, so this run says nothing:"] + why)
        else:
            out[k] = (verdict, info + ([f"(unverified instrument: {w})" for w in why] if why else []))
    out["F3 census"] = ("INFO", [f"{len(sites)} measured sites, {d.get('n_pieces')} works seen, {d.get('n_rows')} soldier rows, {len(d.get('shots', []))} shots near works"]
                        + [f"works registry at t={c['t']}: {c['kinds']}" for c in d.get("census", [])[-2:]] + notes
                        + [f"site {s['key']}: {s['n']} pieces {dict(list(s['classes'].items())[:4])} inside={s['n_interior']} guns={len(s.get('guns', []))} ladders={len(s.get('ladders', []))}" for s in sites[:12]])
    return out, d


def report(run):
    run = pathlib.Path(run)
    maps = sorted(d for d in run.iterdir() if d.is_dir())
    totals, rows = {}, {}
    for d in maps:
        res, _ = score_map(d)
        rows[d.name] = res
        print(f"== {d.name}")
        for k, (verdict, info) in res.items():
            print(f"  {k}: {verdict}")
            for line in info:
                print(f"      {line[:260]}")
            totals.setdefault(k, []).append(verdict)
    print("== across maps (a check passes in 9 of 10 runs *proposed*)")
    for k, v in totals.items():
        if k == "F3 census":
            continue
        staged = [x for x in v if x != "UNSTAGED"]
        print(f"  {k}: {staged.count('PASS')} of {len(staged)} pass" + (f", {v.count('UNSTAGED')} unstaged" if "UNSTAGED" in v else ""))
    (run / "bb_verdicts.json").write_text(json.dumps({m: {k: v[0] for k, v in r.items()} for m, r in rows.items()}, indent=1))


# Blind to the test ---------------------------------------------------------------------------------------------------
def blind(root):
    sys.path.insert(0, str(HERE))
    import build_a_score as A
    return A.blind(root)


# Selftest ------------------------------------------------------------------------------------------------------------
def selftest():
    failed = 0
    def check(name, got, want):
        nonlocal failed
        failed += got != want
        print(f"{'ok  ' if got == want else 'FAIL'} {name}: scorer says {got}, wanted {want}")
    def site(**kw):
        base = {"key": 1, "side": 1, "n": 12, "lo": [0, 0, 0], "hi": [200, 200, 100], "first_t": 10, "n_interior": 9, "classes": {"prop_physics": 12},
                "inside": [[100, 100, 1], [130, 100, 1], [70, 100, 1]], "door": {"reach": "gap", "used": 0, "blockers": []},
                "slit": {"slit_both": 3, "blocked_share": 0.8, "door": 2}, "guns": [], "ladders": []}
        base.update(kw)
        return base
    check("door: a box with a gap", score_door([site()])[0], "PASS")
    check("door: a door the judge opened", score_door([site(door={"reach": "opened", "used": 1, "blockers": ["prop_door_rotating"]})])[0], "PASS")
    check("door: a hollow box sealed on every side", score_door([site(door={"reach": "none", "used": 0, "blockers": []})])[0], "FAIL")
    check("door: a door that will not open", score_door([site(door={"reach": "none", "used": 2, "blockers": ["tw_structure"]})])[0], "FAIL")
    check("door: a solid block with no inside, nothing else", score_door([site(n_interior=0)])[0], "FAIL")
    check("door: one entered, one sealed", score_door([site(), site(key=2, door={"reach": "none", "used": 0, "blockers": []})])[0], "FAIL")
    check("slit: a slit that fires both ways in a wall", score_slit([site()])[0], "PASS")
    check("slit: a box with no opening", score_slit([site(slit={"slit_both": 0, "blocked_share": 1.0, "door": 0})])[0], "FAIL")
    check("slit: a wall that is not there (every ray open)", score_slit([site(slit={"slit_both": 36, "blocked_share": 0.0, "door": 0})])[0], "FAIL")
    check("slit: nothing stands", score_slit([])[0], "FAIL")
    g_ok = {"class": "prop_physics", "model": "m", "fits": True, "inside": True, "clear": True, "sides": 3}
    check("pit: a gun that fits", score_pit([site(guns=[g_ok])])[0], "PASS")
    check("pit: a gun in a wall", score_pit([site(guns=[{**g_ok, "fits": False, "penetrates": True}])])[0], "FAIL")
    check("pit: a gun facing a wall", score_pit([site(guns=[{**g_ok, "fits": False, "clear": False, "first_hit": 60}])])[0], "FAIL")
    check("pit: a gun with no pit", score_pit([site(guns=[{**g_ok, "fits": False, "why": "no pit"}])])[0], "FAIL")
    check("pit: no gun", score_pit([site()])[0], "FAIL")
    lad = {"kind": "contents", "height": 140, "unbroken": True, "foot_ok": True, "top_ok": True, "climbed": True, "rise": 140}
    check("ladder: a ladder that climbs", score_ladder([site(ladders=[lad])], True)[0], "PASS")
    check("ladder: a drawn ladder with a gap in its volume", score_ladder([site(ladders=[{**lad, "unbroken": False}])], True)[0], "FAIL")
    check("ladder: a ladder into a ceiling", score_ladder([site(ladders=[{**lad, "top_ok": False}])], True)[0], "FAIL")
    check("ladder: a ladder the bot cannot climb", score_ladder([site(ladders=[{**lad, "climbed": False, "rise": 5}])], True)[0], "FAIL")
    check("ladder: bot unvalidated, geometry good", score_ladder([site(ladders=[{**lad, "climbed": False}])], False)[0], "PASS")
    check("ladder: none", score_ladder([site()], True)[0], "FAIL")

    def war(rows, shots, **kw):
        d = {"duration": 300, "hostile": [[False, True], [True, False]], "rows": rows, "shots": shots}
        d.update(kw)
        return d
    def men(inside, enemy=True, t_end=300):
        rows = []
        for t in range(10, t_end):
            rows.append([t, 5, 1, 100, 100, 1, 1] if inside else [t, 5, 1, 400, 400, 1, 1])  # an own man in the box or 300 u away
            if enemy:
                rows.append([t, 9, 2, 800, 100, 1, 1])
        return rows
    shots_in = [[t, 5, 1, 100, 100, 1, 100, 100, 50] for t in range(20, 80)]
    s = site()
    check("used: men in the work, enemies about, shots from it", score_used(war(men(True), shots_in), [s])[0], "PASS")
    check("used: men in the work but never fired", score_used(war(men(True), []), [s])[0], "FAIL")
    check("used: men only walk round it", score_used(war(men(False), shots_in), [s])[0], "FAIL")
    check("used: shots from beside it, nobody in it", score_used(war(men(False), [[t, 5, 1, 400, 400, 1, 400, 400, 50] for t in range(20, 80)]), [s])[0], "FAIL")
    check("used: a sealed solid box (no inside, nothing to stand in)", score_used(war(men(False), shots_in), [site(n_interior=0, inside=[])])[0], "FAIL")
    check("used: men in it only when no enemy is about", score_used(war(men(True, enemy=False), shots_in), [s])[0], "FAIL")
    gun = {"class": "x", "model": "m", "pos": [100, 100, 1], "fits": True}
    check("used: a gun manned and fired", score_used(war(men(True), shots_in), [site(inside=[], guns=[gun])])[0], "PASS")
    ladders = [{"kind": "contents", "foot": [100, 100, 0], "top": [100, 100, 140], "height": 140, "unbroken": True, "foot_ok": True, "top_ok": True}]
    climber = [[t, 5, 1, 100, 100, 20 * (t % 10), 1] for t in range(10, 300)]
    check("used: a man climbs a ladder and a shot comes from it", score_used(war(climber + [[t, 9, 2, 800, 100, 1, 1] for t in range(10, 300)], shots_in), [site(inside=[], ladders=ladders, n_interior=0)])[0], "PASS")
    check("used: nobody near it for the whole war", score_used(war([[t, 9, 2, 800, 100, 1, 1] for t in range(10, 300)], []), [s])[0], "FAIL")
    # controls disagreeing make a run unstaged, not a pass
    ok_c = [{"name": "room_gap", "staged": True, "n_interior": 9, "door": {"reach": "gap"}, "slit": {}},
            {"name": "room_solid", "staged": True, "n_interior": 9, "door": {"reach": "none"}, "slit": {"slit_both": 0}}]
    bad, _, _ = check_controls({"controls": ok_c})
    check("get in: a soldier arrives", score_getin({"checkpoints": [{"getin": [{"key": 1, "arrived": True, "route": True}]}]})[0], "PASS")
    check("get in: route but never arrives", score_getin({"checkpoints": [{"getin": [{"key": 1, "arrived": False, "route": True, "min": 90}]}]})[0], "FAIL")
    check("get in: nothing to enter", score_getin({"checkpoints": [{}]})[0], "FAIL")
    check("controls: door controls agree", bad["door"], [])
    bad, _, _ = check_controls({"controls": [{**ok_c[0], "door": {"reach": "none"}}, ok_c[1]]})
    check("controls: a box with a gap that was not entered", bool(bad["door"]), True)
    import shutil
    plant = HERE / "runs" / "_blind_selftest_b"
    (plant / "lua").mkdir(parents=True, exist_ok=True)
    (plant / "lua" / "a.lua").write_text("local x = 1 -- a comment\nlocal m = 'gm_flatgrass'\n", encoding="utf-8")
    found = blind(plant)
    check("blind scan finds a planted map name", len(found) == 1 and ":2:" in found[0], True)
    shutil.rmtree(plant)
    print("selftest:", "all as wanted" if not failed else f"{failed} WRONG")
    return 1 if failed else 0


if __name__ == "__main__":
    if "--selftest" in sys.argv:
        sys.exit(selftest())
    if "--blind" in sys.argv:
        rest = sys.argv[2:] or [str(HERE.parents[1])]
        hits = blind(rest[0])
        print("\n".join(hits) or "no decision code names the judge, a swarm or a map")
        sys.exit(1 if hits else 0)
    report(sys.argv[1])
