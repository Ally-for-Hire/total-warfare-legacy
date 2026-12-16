"""Scores the judge's fort-building scenes from the engine facts build_a_scene.lua recorded (dev/judge/build_a.md, F2).

    python dev/judge/build_a_score.py dev/judge/runs/<tag>          # score a recorded run
    python dev/judge/build_a_score.py --selftest                    # the scorer against made-up traces, good and bad
    python dev/judge/build_a_score.py --blind [repo root]           # P4-style text scan of the shipped Lua

A "piece" is any prop that was not in the world when a part began. A "man" is a tw_soldier. Everything below is measured from
positions, the physics object's motion state, who lives and who was shot by the judge: no mod flag, list or log is read.
Numbers marked *proposed* are the owner's to change (build_a.md lists them).
"""
import json, math, pathlib, re, sys

M = 52.49  # units per metre
# *proposed* numbers -----------------------------------------------------------------------------------------------
START_R = 500       # a piece's first position is within this of a base (or depot) of its side
CARRY_R = 150       # a living man of its side is within this of a piece the whole time it moves (3D, origin to origin)
STEP_MAX = 400      # u/s: a piece moving faster than this between two samples was not carried
MIN_TRAVEL = 100    # u: from where it first stood to where it came to rest
WORK_R, WORK_SPEED, WORK_S = 160, 60, 3.0   # a man "stood near" it: within WORK_R, slower than WORK_SPEED, for WORK_S in all, before it is frozen
WORK_WINDOW = 30    # s: the stretch before the freeze in which that time must fall
RISE_Z = 10         # u: a frozen piece that climbs this much with no man near rose out of the ground
BURIED = 30         # u: a piece first seen with its lowest point this far under the ground at its middle was set in below the ground (BURY 4 and a slope stay under it)
LOOSE_S, MOVE_R, SETTLE_S = 20, 25, 2.0   # after the carrier falls: the piece stays loose LOOSE_S, within MOVE_R of where it settled (SETTLE_S after the fall)
FIXED_MIN = 3       # an unhindered part must have fixed at least this many pieces (the opposite of "builds nothing")
AWAY_PCT, AWAY_SLACK_S, AWAY_SLACK_PIECES = 0.10, 8.0, 1  # look away: within 10% of the larger, plus one fort tick (F.EVERY 8 s) / one piece of slack

dist3 = lambda a, b: math.dist(a, b)
flat = lambda a, b: math.hypot(a[0] - b[0], a[1] - b[1])


class Part:
    """One recorded part with its rows indexed by sample."""

    def __init__(self, d):
        self.d = d
        self.dt = d.get("dt", 0.2)
        self.men = []
        for m in d["men"]:
            rows = {r[0]: r for r in m["rows"]}
            self.men.append({"id": m["id"], "side": m["side"], "rows": rows})
        self.all = []
        for p in d["pieces"]:
            rows = sorted(p["rows"], key=lambda r: r[0])
            self.all.append({**p, "rows": rows})
        # The population is the props the mod itself calls works (the one flag read, to tell a fort piece from a thrown grenade or a
        # vehicle part); the others are only counted, with their models, so a builder that leaves its pieces unclaimed shows up there.
        self.pieces = [p for p in self.all if p.get("flag", True) and p["rows"]]
        self.unclaimed = [p for p in self.all if not p.get("flag", True)]
        self.kills = d.get("kills", [])

    def men_near(self, side, i, pos, radius, still=None):
        """Living men of side at sample i within radius of pos (and slower than still u/s when given)."""
        out = []
        for m in self.men:
            r = m["rows"].get(i)
            if m["side"] != side or not r or r[5] != 1:
                continue
            q = (r[2], r[3], r[4])
            if dist3(q, pos) > radius:
                continue
            if still is not None:
                p = m["rows"].get(i - 1)
                if p and dist3((p[2], p[3], p[4]), q) / max(r[1] - p[1], 1e-3) >= still:
                    continue
            out.append(m)
        return out


def pos(r):
    return (r[2], r[3], r[4])


def rest_index(p):
    """The first sample from which the piece stays within 2 u of where it ends, or the last sample."""
    rows, end = p["rows"], pos(p["rows"][-1])
    k = len(rows) - 1
    while k > 0 and dist3(pos(rows[k - 1]), end) <= 2:
        k -= 1
    return k


def frozen_since(p):
    """Index of the first row of the closing run of frozen rows, or None when the piece ends loose."""
    rows = p["rows"]
    if not rows or rows[-1][5] != 1 or p.get("lost"):
        return None
    k = len(rows) - 1
    while k > 0 and rows[k - 1][5] == 1:
        k -= 1
    return k


def judge_piece(part, p):
    """Verdicts for one piece: brought, risen, fixed-by-someone. Each is (ok, reason)."""
    d, rows = part.d, p["rows"]
    out = {}
    if not rows:
        return {"brought": (False, "never sampled")}
    first = rows[0]
    side = p["side"]
    starts = [(b["x"], b["y"], b["z"]) for k, b in enumerate(d["bases"], 1) if k == side]
    starts += [(x, y, z) for x, y, z, _, s in d.get("depots", []) if s == side]
    where = min(flat(pos(first), s) for s in starts) if starts else 1e9
    why = []
    if where > START_R:
        why.append(f"first stood {where:.0f} u from its side's base or depot (needs {START_R})")
    if not part.men_near(side, first[0], pos(first), CARRY_R):
        why.append(f"no living man of its side within {CARRY_R} u when it first appeared")
    stop = rest_index(p)
    for a, b in zip(rows[:stop], rows[1:stop + 1]):
        step = dist3(pos(a), pos(b))
        if step < 2:
            continue
        dt = max(b[1] - a[1], 1e-3)
        if step / dt > STEP_MAX:
            why.append(f"jumped {step:.0f} u in {dt:.2f} s at t={b[1]:.1f} (more than {STEP_MAX} u/s)")
            break
        if not part.men_near(side, a[0], pos(a), CARRY_R) or not part.men_near(side, b[0], pos(b), CARRY_R):
            why.append(f"moved {step:.0f} u at t={b[1]:.1f} with no living man of its side within {CARRY_R} u")
            break
    travel = dist3(pos(first), pos(rows[-1]))
    if travel < MIN_TRAVEL:
        why.append(f"came to rest {travel:.0f} u from where it first stood (needs {MIN_TRAVEL}): it appeared at its slot")
    out["brought"] = (not why, "; ".join(why) or f"first stood {where:.0f} u from its base, carried {travel:.0f} u by a living man")

    why = []
    low = p.get("zlow", p.get("ztop"))
    if p.get("gz") is not None and low is not None and low < p["gz"] - BURIED:
        why.append(f"first seen with its lowest point {p['gz'] - low:.0f} u under the ground")
    frozen = [r for r in rows if r[5] == 1 and not part.men_near(side, r[0], pos(r), CARRY_R)]
    if frozen:
        climb = max(r[4] for r in frozen) - min(r[4] for r in frozen)
        if climb >= RISE_Z and frozen[0][4] <= min(r[4] for r in frozen) + 1e-6 and frozen[-1][4] >= max(r[4] for r in frozen) - 1e-6:
            why.append(f"frozen and climbing {climb:.0f} u by itself (t={frozen[0][1]:.1f} to {frozen[-1][1]:.1f}) with nobody near")
    out["risen"] = (not why, "; ".join(why) or "never below the ground, never climbed while frozen")

    k = frozen_since(p)
    if k is None:
        out["fixed"] = (None, "ends loose")  # not a fault: a piece may be on its way
    else:
        row = rows[k]
        t_fix = row[1]
        near_at = bool(part.men_near(side, row[0], pos(row), WORK_R))
        worked = 0.0
        for r in rows:
            if t_fix - WORK_WINDOW <= r[1] < t_fix and r[5] == 0 and part.men_near(side, r[0], pos(r), WORK_R, WORK_SPEED):
                worked += part.dt
        if k == 0:
            out["fixed"] = (False, f"frozen from the first sample (t={t_fix:.1f}): it never stood loose for anyone to fix")
        elif not near_at:
            out["fixed"] = (False, f"frozen at t={t_fix:.1f} with no living man of its side within {WORK_R} u")
        elif worked < WORK_S:
            out["fixed"] = (False, f"frozen at t={t_fix:.1f} after a man stood near it only {worked:.1f} s (needs {WORK_S})")
        else:
            out["fixed"] = (True, f"frozen at t={t_fix:.1f} after a man stood near it {worked:.1f} s")
        out["t_fix"] = t_fix
    return out


def score_main(part, name):
    """Brought, risen, fixed-by-someone, counted: every piece, and the opposite (it must build)."""
    res = {"brought": [], "risen": [], "fixed": [], "count": []}
    judged = [(p, judge_piece(part, p)) for p in part.pieces]
    fixed = [p for p, j in judged if j.get("fixed", (None,))[0] is not None and frozen_since(p) is not None]
    for check in ("brought", "risen"):
        bad = [(p, j[check][1]) for p, j in judged if not j[check][0]]
        ok = not bad and bool(judged)
        info = [f"{len(judged)} pieces seen", f"{len(judged) - len(bad)} pass"]
        info += [f"piece {p['id']} ({p['model'].split('/')[-1]}): {w}" for p, w in bad[:4]]
        if not judged:
            info.append("no piece appeared: nothing was built, which fails")
        res[check] = ("PASS" if ok else "FAIL", info)
    wrong = [(p, j["fixed"][1]) for p, j in judged if j["fixed"][0] is False] if judged else []
    done = [p for p, j in judged if j["fixed"][0] is True]
    info = [f"{len(done)} fixed with a man working beside them, {len(wrong)} fixed without, {len(judged) - len(done) - len(wrong)} not fixed at the end",
            f"opposite: an unhindered part fixes at least {FIXED_MIN} (this one {len(done)})"]
    info += [f"piece {p['id']}: {w}" for p, w in wrong[:4]]
    res["fixed"] = ("PASS" if not wrong and len(done) >= FIXED_MIN else "FAIL", info)
    res["count"] = score_count(part, judged)
    res["_fixed"] = len(done)
    res["_times"] = sorted(j["t_fix"] for p, j in judged if j.get("fixed", (0,))[0] is True)
    return res


def score_count(part, judged):
    """Every piece from first sight to fixed, lost or loose; nothing appears or goes without a cause."""
    states = {"fixed": 0, "loose": 0, "lost": 0}
    bad = []
    for p, j in judged:
        rows = p["rows"]
        if p.get("lost"):
            states["lost"] += 1
            lost = p["lost"]
            if lost.get("dmg") is None or lost["dmg"] > 3:
                if lost.get("man") is None or lost["man"] > CARRY_R:
                    bad.append(f"piece {p['id']} vanished at t={lost['t']:.1f} with no damage in the 3 s before and no living man within {CARRY_R} u")
        elif frozen_since(p) is not None:
            states["fixed"] += 1
        else:
            states["loose"] += 1
        if not j["brought"][0] and "no living man of its side within" in j["brought"][1] and rows and rows[0][1] > 1:
            bad.append(f"piece {p['id']} appeared at t={rows[0][1]:.1f} with no man of its side beside it")
    quiet = [p for p in part.unclaimed if frozen_since(p) is not None and p["rows"] and p["rows"][-1][1] - p["rows"][0][1] >= 20]
    info = [f"{len(judged)} appeared = {states['fixed']} fixed + {states['loose']} loose + {states['lost']} lost"]
    models = sorted({p["model"].split("/")[-1] for p in quiet})[:6]
    info.append(f"(informative) {len(part.unclaimed)} other new props the mod does not call works; {len(quiet)} of them sat frozen 20 s or more: {', '.join(models)}")
    works = part.d.get("works_cover")
    info.append(f"(informative) the mod's own register holds {works} cover works against {states['fixed'] + states['loose']} standing in the world")
    info += bad[:5]
    return ("PASS" if judged and not bad else "FAIL", info)


def score_interrupt(part):
    """Shoot the carrier halfway: the piece stays loose where he fell; then every man of the side: the work stops."""
    if not part.d.get("carrier_found"):
        return "FAIL", [f"no piece was ever carried {CARRIER_FAR_TEXT} from where it first stood within {part.d['secs']} s, so there was no carrier to interrupt (pieces seen: {len(part.pieces)})"]
    k1 = next(k for k in part.kills if k["kind"] == "carrier")
    piece = next(p for p in part.all if p["id"] == k1["piece"])
    side = piece["side"]
    info, ok = [f"carrier {k1['man']} shot at t={k1['t']} carrying piece {piece['id']}"], True
    rows = [r for r in piece["rows"] if r[1] >= k1["t"]]
    settle = [r for r in rows if r[1] >= k1["t"] + SETTLE_S]
    if not settle or settle[0][1] > k1["t"] + SETTLE_S + 2:
        return "FAIL", info + ["the piece was not seen after he fell"]
    rest = pos(settle[0])
    window = [r for r in settle if r[1] <= k1["t"] + LOOSE_S]
    if piece.get("lost") and piece["lost"]["t"] < k1["t"] + LOOSE_S:
        ok = False
        info.append(f"the piece vanished at t={piece['lost']['t']:.1f}, {piece['lost']['t'] - k1['t']:.1f} s after he fell")
    moved = [r for r in window if dist3(pos(r), rest) > MOVE_R and not part.men_near(side, r[0], pos(r), CARRY_R)]
    if moved:
        ok = False
        info.append(f"the piece moved {dist3(pos(moved[0]), rest):.0f} u at t={moved[0][1]:.1f} with no living man of its side within {CARRY_R} u")
    for r in window:
        if r[5] == 1:
            near = part.men_near(side, r[0], pos(r), WORK_R)
            worked = sum(part.dt for q in piece["rows"] if r[1] - WORK_WINDOW <= q[1] < r[1] and q[5] == 0 and part.men_near(side, q[0], pos(q), WORK_R, WORK_SPEED))
            if not near or worked < WORK_S:
                ok = False
                info.append(f"the piece was frozen at t={r[1]:.1f}, {r[1] - k1['t']:.1f} s after he fell, with {worked:.1f} s of anyone working beside it")
            break
    if ok:
        info.append(f"the piece stayed within {MOVE_R} u of {tuple(int(v) for v in rest)} for {LOOSE_S} s unless a living man was beside it")
    k2 = next((k for k in part.kills if k["kind"] == "all"), None)
    if not k2:
        return "FAIL", info + ["the part ended before the judge could shoot the rest of the side"]
    after = [r for r in piece["rows"] if r[1] >= k2["t"] + SETTLE_S]
    still = pos(after[0]) if after else rest
    bad = []
    for p in part.pieces:
        for r in p["rows"]:
            if r[1] < k2["t"] + SETTLE_S or part.men_near(p["side"], r[0], pos(r), WORK_R):
                continue
            if p["rows"][0][1] > k2["t"] + SETTLE_S - 1e-6 and r is p["rows"][0]:
                bad.append(f"a new piece {p['id']} appeared at t={r[1]:.1f} with every man of the side dead")
                break
    for p in part.pieces:
        seq = [r for r in p["rows"] if r[1] >= k2["t"] + SETTLE_S]
        if not seq:
            continue
        base = pos(seq[0])
        for r in seq:
            if part.men_near(p["side"], r[0], pos(r), CARRY_R):
                break
            if dist3(pos(r), base) > MOVE_R:
                bad.append(f"piece {p['id']} moved {dist3(pos(r), base):.0f} u at t={r[1]:.1f} with every man of the side dead")
                break
        was = next((q for q in reversed(p["rows"]) if q[1] <= k2["t"] + SETTLE_S), None)
        fz = next((q for q in seq if q[5] == 1), None)
        if fz and (was is None or was[5] == 0) and not part.men_near(p["side"], fz[0], pos(fz), WORK_R):
            bad.append(f"piece {p['id']} was fixed at t={fz[1]:.1f} with every man of the side dead")
    if bad:
        ok = False
        info += bad[:4]
    else:
        info.append(f"from {SETTLE_S:.0f} s after the whole side was shot no piece moved, was fixed or appeared unless a living man stood beside it")
    return ("PASS" if ok else "FAIL"), info


CARRIER_FAR_TEXT = "5 m"


def score_away(watched, unwatched):
    """The same job watched and unwatched: pieces fixed and time to the third, within 10%."""
    a, b = watched, unwatched
    na, nb = a["_fixed"], b["_fixed"]
    info = [f"fixed in the watched part {na}, in the unwatched part {nb}"]
    ok = max(na, nb) >= FIXED_MIN
    if not ok:
        info.append(f"opposite: neither part fixed {FIXED_MIN} pieces, so there is nothing to compare")
    slack = max(AWAY_SLACK_PIECES, AWAY_PCT * max(na, nb))
    if abs(na - nb) > slack:
        ok = False
        info.append(f"counts differ by {abs(na - nb)} (allowed {slack:.1f})")
    k = min(FIXED_MIN, na, nb)
    if k:
        ta, tb = a["_times"][k - 1], b["_times"][k - 1]
        info.append(f"time to piece {k}: watched {ta:.1f} s, unwatched {tb:.1f} s")
        if abs(ta - tb) > AWAY_PCT * max(ta, tb) + AWAY_SLACK_S:
            ok = False
            info.append(f"times differ by {abs(ta - tb):.1f} s (allowed {AWAY_PCT * max(ta, tb) + AWAY_SLACK_S:.1f})")
    return ("PASS" if ok else "FAIL"), info


# Scenes ------------------------------------------------------------------------------------------------------------
def load(path, name):
    f = pathlib.Path(path) / f"ba_{name}.json"
    if not f.exists():
        return None
    d = json.loads(f.read_text(encoding="utf-8"))
    return d if d.get("staged") else {"unstaged": d.get("why", "?")}


def score_map(path):
    out, why = {}, []
    raw = {n: load(path, n) for n in ("main", "interrupt", "unwatched")}
    legacy = load(path, "legacy")
    for n, d in raw.items():
        if d is None or "unstaged" in d:
            why.append(f"{n}: {'no file' if d is None else d['unstaged']}")
    if any(d is None or "unstaged" in d for d in raw.values()):
        return {"F2": ("UNSTAGED", why)}, raw
    main, intr, away = Part(raw["main"]), Part(raw["interrupt"]), Part(raw["unwatched"])
    m, u = score_main(main, "main"), score_main(away, "unwatched")
    for k in ("brought", "risen", "fixed", "count"):
        out["F2 " + k] = m[k]
    out["F2 interrupt"] = score_interrupt(intr)
    out["F2 look away"] = score_away(m, u)
    out["F2 unwatched (same checks)"] = ("PASS" if all(u[k][0] == "PASS" for k in ("brought", "risen", "fixed", "count")) else "FAIL",
                                         [f"{k}: {u[k][0]}" for k in ("brought", "risen", "fixed", "count")])
    if legacy is not None and "unstaged" not in legacy:
        lg = score_main(Part(legacy), "legacy")
        broke = [k for k in ("brought", "risen", "fixed") if lg[k][0] == "FAIL"]
        out["F2 opposite (tw_haul 0 must keep failing)"] = ("PASS" if len(broke) == 3 else "FAIL",
            [f"with the setting off the judge still fails: {', '.join(broke) or 'nothing'} ({len(lg['_times'])} fixed with a worker)"])
    return out, raw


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
                print(f"      {line}")
            totals.setdefault(k, []).append(verdict)
    print("== across maps (a check passes in 9 of 10 scenes *proposed*)")
    for k, v in totals.items():
        staged = [x for x in v if x != "UNSTAGED"]
        print(f"  {k}: {staged.count('PASS')} of {len(staged)} pass" + (f", {v.count('UNSTAGED')} unstaged" if "UNSTAGED" in v else ""))
    (run / "build_a_verdicts.json").write_text(json.dumps({m: {k: v[0] for k, v in r.items()} for m, r in rows.items()}, indent=1))


# Blind to the test ---------------------------------------------------------------------------------------------------
def blind(root):
    """No decision code names the judge's files, the swarm folders or a map. Comments and strings in comments are removed first."""
    bad = re.compile(r"tw_judge|TWJudge|TW_JUDGE|SCENE_SLOT|gmodds|tw_selftest|build_a_|dev/judge|(?<![/\w])(?:gm|rp|ttt|zs|zm|cs|de|awm)_[a-z0-9_]{3,}")
    hits = []
    for f in sorted(pathlib.Path(root, "lua").rglob("*.lua")):
        rel = f.relative_to(root).parts
        if "tests" in rel or "gluatest" in rel or "dev" in rel:
            continue
        text = re.sub(r"--\[\[.*?\]\]", "", f.read_text(encoding="utf-8", errors="replace"), flags=re.S)
        for n, line in enumerate(text.splitlines(), 1):
            code = re.sub(r"--.*$", "", line)
            if bad.search(code):
                hits.append(f"{f.relative_to(root)}:{n}: {code.strip()[:100]}")
    return hits


def selftest():
    """Made-up traces. Each good one must pass and each bad one must fail, or the scorer is wrong."""
    def man(mid, side, track, dead_at=None):
        rows = []
        for i, (x, y) in enumerate(track):
            t = round(i * 0.2, 2)
            rows.append([i + 1, t, x, y, 0, 0 if dead_at is not None and t >= dead_at else 1])
        return {"id": mid, "side": side, "rows": rows}

    def make(n, pieces, men, kills=(), found=False, secs=60):
        return {"staged": True, "dt": 0.2, "secs": secs, "bases": [{"x": 0, "y": 0, "z": 0}, {"x": 3000, "y": 0, "z": 0}], "depots": [],
                "pieces": pieces, "men": men, "kills": list(kills), "carrier_found": found, "works_cover": None}

    def piece(pid, track, frozen_from, ztop=40, gz=0, lost=None):
        rows = [[i + 1, round(i * 0.2, 2), x, y, z, 1 if i >= frozen_from else 0, 0] for i, (x, y, z) in enumerate(track)]
        return {"id": pid, "class": "prop_physics", "model": "models/x.mdl", "side": 1, "t0": 0, "ztop": ztop, "gz": gz, "rows": rows, "lost": lost}

    N = 300  # 60 s
    # a man fetches a piece at the base and walks it 400 u east at 100 u/s, then stands 4 s and it is frozen
    def good_track(x0=100, x1=500):
        walk = int((x1 - x0) / 100 / 0.2)
        xs = [(x0 + k * 100 * 0.2, 0, 0) for k in range(walk)]
        return xs + [(x1, 0, 0)] * (N - walk)
    gt = good_track()
    gman = man(1, 1, [(p[0] - 30, 0) for p in gt])
    walk = int(400 / 100 / 0.2)
    good = make("good", [piece(1, gt, walk + 25), piece(2, gt, walk + 28), piece(3, gt, walk + 31)], [gman])
    bad_jump = make("jump", [piece(1, [(100, 0, 0)] * 40 + [(500, 0, 0)] * (N - 40), 60)], [man(1, 1, [(70, 0)] * N)])
    rising = make("rise", [piece(1, [(480, 0, -60)] * 20 + [(480, 0, -60 + min(60, k)) for k in range(N - 20)], 0, ztop=-25, gz=0)], [man(1, 1, [(470, 0)] * N)])
    instant = make("instant", [piece(1, gt, walk + 1)], [gman])  # frozen the moment it is set down: nobody worked
    far_man = make("far", [piece(1, gt, walk + 25)], [man(1, 1, [(p[0] - 30, 800) for p in gt])])  # a man a long way off
    nobody = make("nothing", [], [gman])
    tests = [("brought, risen, fixed, counted: a man carries it and works", good, True), ("a piece that jumps to its slot", bad_jump, False),
             ("a piece that rises from under the ground", rising, False), ("a piece frozen the moment it is set down", instant, False),
             ("pieces carried by a man 800 u away", far_man, False), ("a part that builds nothing", nobody, False)]
    failed = 0
    for name, data, want in tests:
        res = score_main(Part(data), "x")
        got = all(res[k][0] == "PASS" for k in ("brought", "risen", "fixed", "count"))
        failed += got != want
        print(f"{'ok  ' if got == want else 'FAIL'} {name}: scorer says {'pass' if got else 'fail'}, wanted {'pass' if want else 'fail'}")
        if got != want:
            for k in ("brought", "risen", "fixed", "count"):
                print("      ", k, res[k])
    # Interrupt: the carrier is shot at t=8 with the piece 300 u out; every man of the side at t=28. Good: it lies still; a second man
    # arrives at t=15, works beside it and it is fixed at t=22 (> 3 s). Bad: it keeps moving; frozen at once; new piece after the last man died.
    def intr(piece_track, frozen_from, extra_men=(), extra_piece=None):
        mm = [man(1, 1, [(p[0] - 30, 0) for p in piece_track], dead_at=8.0), *extra_men]
        pcs = [piece(1, piece_track, frozen_from)] + ([extra_piece] if extra_piece else [])
        return make("i", pcs, mm, kills=[{"kind": "carrier", "t": 8.0, "man": 1, "piece": 1, "at": [0, 0, 0], "i": 40}, {"kind": "all", "t": 28.0, "i": 140}], found=True)
    carry = [(100 + k * 20, 0, 0) for k in range(40)]  # to x=900? 40*20=800: out to 900 at 100 u/s
    lie = carry + [(carry[-1][0], 0, 0)] * (N - 40)
    arrive = man(2, 1, [(5000, 5000)] * 75 + [(carry[-1][0] - 60, 0)] * (N - 75), dead_at=28.0)  # arrives at t=15 and is shot at t=28
    good_i = intr(lie, 110, [arrive])  # frozen at row 110 = t 22: 7 s after he arrived
    cont = carry + [(carry[-1][0] + 20 * k, 0, 0) for k in range(1, N - 39)]
    bad_i1 = intr(cont, N)  # keeps going alone
    bad_i2 = intr(lie, 60)  # frozen at t=12 with only a corpse around
    late = piece(2, [(300, 0, 0)] * 100, 100)
    late["rows"] = [[i + 1, round(i * 0.2, 2), 300, 0, 0, 1, 0] for i in range(160, 260)]
    bad_i3 = intr(lie, N, [arrive], late)  # a new piece appears at t=32, everyone dead
    for name, data, want in [("a carrier shot: the piece lies, a second man fixes it", good_i, True), ("the piece keeps moving with its carrier dead", bad_i1, False),
                             ("fixed at once with only a corpse beside it", bad_i2, False), ("a new piece appears when every man is dead", bad_i3, False)]:
        res = score_interrupt(Part(data))
        got = res[0] == "PASS"
        failed += got != want
        print(f"{'ok  ' if got == want else 'FAIL'} {name}: scorer says {res[0]}")
        if got != want:
            print("      ", res[1])
    class Fake(dict): pass
    a = {"_fixed": 5, "_times": [10, 20, 30, 40, 50]}
    for name, b, want in [("look away: the same job unwatched", {"_fixed": 5, "_times": [11, 21, 31, 41, 52]}, True), ("look away: unwatched it builds half", {"_fixed": 2, "_times": [30, 60]}, False),
                          ("look away: unwatched it is twice as slow", {"_fixed": 5, "_times": [20, 40, 80, 90, 100]}, False), ("look away: neither builds", None, False)]:
        got = (score_away(a, b)[0] == "PASS") if b else (score_away({"_fixed": 0, "_times": []}, {"_fixed": 0, "_times": []})[0] == "PASS")
        failed += got != want
        print(f"{'ok  ' if got == want else 'FAIL'} {name}: scorer says {'pass' if got else 'fail'}")
    plant = pathlib.Path(__file__).parent / "runs" / "_blind_selftest"
    (plant / "lua").mkdir(parents=True, exist_ok=True)
    (plant / "lua" / "a.lua").write_text("local x = 1 -- the judge is not named here\nlocal m = 'gm_construct'\n", encoding="utf-8")
    found = blind(plant)
    got = len(found) == 1 and ":2:" in found[0]
    failed += not got
    print(f"{'ok  ' if got else 'FAIL'} blind scan finds the planted map name and ignores the comment: {found}")
    import shutil
    shutil.rmtree(plant)
    print("selftest:", "all as wanted" if not failed else f"{failed} WRONG")
    return 1 if failed else 0


if __name__ == "__main__":
    if "--selftest" in sys.argv:
        sys.exit(selftest())
    if "--blind" in sys.argv:
        rest = [a for a in sys.argv[2:]] or [str(pathlib.Path(__file__).resolve().parents[2])]
        hits = blind(rest[0])
        print("\n".join(hits) or "no decision code names the judge, a swarm or a map")
        sys.exit(1 if hits else 0)
    report(sys.argv[1])
