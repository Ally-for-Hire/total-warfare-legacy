"""Scores War A recordings (war_a.py run): WAR-PLACE, WAR-PRUNE and W2. Reads only what the probe recorded.

    python dev/judge/war_a_score.py dev/judge/runs/<tag> [more run dirs] [--noplace-arm dev/judge/runs/<tag> --place-arm dev/judge/runs/<tag> ...] [--json out.json]

Every number marked P is *proposed* (the owner's to change). A check prints PASS, FAIL or NOT RUN (the run never
exercised it: that is not a pass). Exit status 1 when any check FAILs; NOT RUN alone leaves it 0 but the verdict says so.
"""
import json, math, pathlib, sys
from collections import defaultdict

# P: all proposed
START_BANK_MAX = 0.3        # share of the supply cap a side may start with
START_VEH_BEFORE = 60       # s: no vehicle fielded before this, a small start
EPISODE_MIN = 10            # s of saving that counts as an episode
EPISODE_MAX = 300           # s: saving longer than this without a purchase is a stall (SAVE_WITHIN 240 + 60)
SIT_FULL = 0.9              # share of cap that is a full bank
SIT_MAX = 30                # s a side may sit on a full bank while short
LAG_TOL = 4                 # s: tolerance between a row's window start and W.Lag (probe samples every 2 s, squads move)
SPEED, MAX_LAG = 200, 40    # the mod's W.SPEED, W.MAX_LAG (the contract of W.Lag, restated here so the test is independent)
UNEXPLAINED_MAX = 0.25      # share of active row-time on a cell no plan, home or second target explains
STALE_AFTER = 30            # s past To a held row counts as stale
STALE_MAX_SHARE, STALE_MAX_ROWS = 0.05, 5
HELD_MAX_SHARE = 0.25       # of MAX_ROWS
IDLE_BANK, IDLE_MAX = 100, 60  # points (about six squads) a side may hold, and s it may hold them while below its standing army
CLAMP_MAX = 0.10           # share of row samples that may sit at TW.Place.MAX_VALUE (a clamped value no longer says how much is wanted)


def jl(path):
    out = []
    if path.exists():
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            try:
                out.append(json.loads(line))
            except ValueError:
                pass
    return out


class Res:
    def __init__(self):
        self.lines = []
        self.fails = 0

    def add(self, ident, name, state, detail):
        self.lines.append((ident, name, state, detail))
        if state == "FAIL":
            self.fails += 1
        print(f"{state:7} {ident:11} {name}: {detail}", flush=True)


def lag(dist, far):
    return min(MAX_LAG, max(0, far - dist) / SPEED)


def bases(econ):
    by = defaultdict(list)
    for r in econ:
        by[r["b"]].append(r)
    for rows in by.values():
        rows.sort(key=lambda r: r["t"])
    return by


def purchases(rows):
    """Paid purchases of one base from the recording: vehicles by their first sight, spending by file from the purse book."""
    seen, out, last = set(), [], defaultdict(float)
    for r in rows:
        for u in r.get("units") or []:
            if u["id"] not in seen:
                seen.add(u["id"])
                out.append({"t": r["t"], "kind": "veh", "role": u["role"], "ent": u["ent"], "price": u["price"]})
        for f, v in (r.get("purse") or {}).items():
            if isinstance(v, (int, float)):
                d = v - last[f]
                last[f] = v
                if d < -0.5 and f in ("sv_infantry", "sv_commander"):
                    out.append({"t": r["t"], "kind": "spend", "file": f, "price": -d})
    out.sort(key=lambda e: e["t"])
    return out


def w2(run, res, acf):
    tag = run.name
    allseq = []
    for mdir in sorted(p for p in run.iterdir() if p.is_dir()):
        econ = jl(mdir / "war_a.txt")
        sm = json.loads((mdir / "summary.json").read_text()) if (mdir / "summary.json").exists() else {}
        scene = f"{tag}/{mdir.name} seed {sm.get('seed')}"
        if not econ:
            res.add("W2", "recording", "FAIL", f"{scene}: no economy rows ({sm.get('why')})")
            continue
        errs = sm.get("errors") or {}
        mine = {k: v for k, v in errs.items() if "total_warfare" in k or "tw/" in k}
        if mine:
            res.add("W2", "no TW error", "FAIL", f"{scene}: {sum(mine.values())} TW errors, first: {next(iter(mine))[:160]}")
        for b, rows in bases(econ).items():
            name = f"{rows[0]['faction']}@{b}"
            cap = rows[0]["cap"] or 500
            first = rows[0]
            early = {}
            for r in rows:
                if r["t"] < START_VEH_BEFORE:
                    for u in r.get("units") or []:
                        early.setdefault(u["id"], u)
            veh_early = list(early.values())
            small = first["pts"] <= START_BANK_MAX * cap and len(veh_early) <= 1 and all(u["price"] <= START_BANK_MAX * cap for u in veh_early)
            res.add("W2-small", "starts small", "PASS" if small else "FAIL",
                    f"{scene} {name}: bank {first['pts']:.0f} of cap {cap:.0f} at t={first['t']:.0f}, vehicles before {START_VEH_BEFORE}s: {len(veh_early)} (at most 1, priced at most {START_BANK_MAX * cap:.0f})")
            # a bank that sits full while short
            sit, worst = 0, 0
            for a, c in zip(rows, rows[1:]):
                inf = a.get("inf") or {}
                short = (inf.get("rifle", 0) + inf.get("at", 0) < (inf.get("cap") or 0)) or (not a["none"] and len(a.get("units") or []) + (a.get("pending") or 0) < (a.get("capNow") or 0))
                if a["pts"] >= SIT_FULL * cap and short and a["active"]:
                    sit += c["t"] - a["t"]
                    worst = max(worst, sit)
                else:
                    sit = 0
            idle, worst_idle = 0, 0
            for a, c in zip(rows, rows[1:]):
                if a["pts"] >= IDLE_BANK and (a.get("inf") or {}).get("short") and a["active"]:
                    idle += c["t"] - a["t"]
                    worst_idle = max(worst_idle, idle)
                else:
                    idle = 0
            res.add("W2-idle", "no idle bank while below the standing army", "PASS" if worst_idle <= IDLE_MAX else "FAIL",
                    f"{scene} {name}: longest {worst_idle:.0f}s holding >= {IDLE_BANK} points while short of its standing army (max {IDLE_MAX}s); final bank {rows[-1]['pts']:.0f}, squads {(rows[-1].get('inf') or {}).get('rifle')}")
            res.add("W2-sit", "never full bank while short", "PASS" if worst <= SIT_MAX else "FAIL", f"{scene} {name}: longest {worst:.0f}s on >= {SIT_FULL * cap:.0f} points while short (max {SIT_MAX}s)")
            ev = purchases(rows)
            seq = [e.get("role") or e.get("file") for e in ev][:5]
            allseq.append((scene, name, seq))
            # saving episodes (ACF only: a bare install has no vehicle to save for)
            eps, cur = [], None
            for r in rows:
                if (r.get("saving") or 0) > 0 and r["active"]:
                    if cur is None:
                        cur = {"t0": r["t"], "p0": r["pts"], "S": r["saving"], "t1": r["t"], "p1": r["pts"]}
                    cur["t1"], cur["p1"], cur["S"] = r["t"], r["pts"], max(cur["S"], r["saving"])
                elif cur:
                    eps.append(cur)
                    cur = None
            if cur:
                eps.append(cur)
            eps = [e for e in eps if e["t1"] - e["t0"] >= EPISODE_MIN]
            vehs = [e for e in ev if e["kind"] == "veh"]
            ok_eps, stalled = [], []
            for e in eps:
                got = [v for v in vehs if e["t1"] - 2 <= v["t"] <= e["t1"] + 90 and v["price"] > e["p0"]]
                grew = e["p1"] - e["p0"]
                if got and grew >= 0.5 * (e["S"] - e["p0"]):
                    ok_eps.append((e, got[0]))
                if e["t1"] - e["t0"] > EPISODE_MAX and not got:
                    stalled.append(e)
            if acf:
                if eps:
                    res.add("W2-save", "saves, then buys what it could not afford", "PASS" if ok_eps else "FAIL",
                            f"{scene} {name}: {len(eps)} episodes; {len(ok_eps)} ended in a vehicle priced above the bank at the start" + (
                                "; e.g. bank %.0f -> %.0f, saving for %.0f, bought %s %.0f" % (ok_eps[0][0]["p0"], ok_eps[0][0]["p1"], ok_eps[0][0]["S"], ok_eps[0][1]["ent"], ok_eps[0][1]["price"]) if ok_eps else ""))
                else:
                    res.add("W2-save", "saves, then buys what it could not afford", "NOT RUN", f"{scene} {name}: never saved in {rows[-1]['t']:.0f}s")
                res.add("W2-stall", "saving is not endless", "PASS" if not stalled else "FAIL", f"{scene} {name}: {len(stalled)} episodes over {EPISODE_MAX}s with no purchase")
            # AT only against armour: ground truth is the other sides' vehicles
        # what a side buys against what the other side fields
        by = bases(econ)
        for b, rows in by.items():
            foes = [o for ob, o in by.items() if ob != b and o[0]["side"] != rows[0]["side"]]
            armor_any = any(len(r.get("units") or []) > 0 for o in foes for r in o)
            at_end = (rows[-1].get("inf") or {}).get("at", 0)
            known_ever = any((r.get("inf") or {}).get("armor") for r in rows)
            if acf:
                state = "PASS" if (at_end == 0 or armor_any) else "FAIL"
                res.add("W2-answer", "no anti-tank team where the enemy fielded no vehicle", state, f"{scene} {rows[0]['faction']}@{b}: AT squads {at_end}, enemy ever fielded a vehicle: {armor_any}, armour known: {known_ever}")
            else:
                res.add("W2-bare", "bare install buys no vehicle and no AT team", "PASS" if at_end == 0 and not any(r.get("units") for r in rows) else "FAIL",
                        f"{scene} {rows[0]['faction']}@{b}: AT squads {at_end}, vehicles {sum(len(r.get('units') or []) for r in rows[-1:])}")
    if allseq:
        distinct = {tuple(s) for _, _, s in allseq if s}
        n = len([1 for _, _, s in allseq if s])
        state = "PASS" if (n >= 4 and len(distinct) > 1) else "NOT RUN" if n < 4 else "FAIL"
        res.add("W2-order", "no fixed order of purchases", state, f"{n} sides, {len(distinct)} distinct first-5 sequences: " + "; ".join(f"{nm}:{','.join(map(str, s))}" for _, nm, s in allseq[:6]))


def place(run, res, noplace_arm):
    tag = run.name
    anyplan = False
    for mdir in sorted(p for p in run.iterdir() if p.is_dir()):
        dumps = jl(mdir / "place.txt")
        sm = json.loads((mdir / "summary.json").read_text()) if (mdir / "summary.json").exists() else {}
        scene = f"{tag}/{mdir.name} seed {sm.get('seed')} sides {sm.get('sides')}"
        if not dumps:
            res.add("WAR-PLACE", "recording", "FAIL", f"{scene}: no place dumps")
            continue
        plans = {}
        for d in dumps:
            for p in d["plans"]:
                plans.setdefault((p["key"], p["start"]), []).append((d, p))
        nplans, nrows = len(plans), max(d["nrows"] for d in dumps)
        anyplan = anyplan or nplans > 0
        one_side = (sm.get("sides") or 2) == 1
        if one_side:
            res.add("WAR-PLACE", "a side with nothing to want writes nothing", "PASS" if nrows == 0 else "FAIL", f"{scene}: {nplans} plans, most rows held {nrows}")
            continue
        if nplans == 0:
            res.add("WAR-PLACE", "war plans seen", "NOT RUN", f"{scene}: the war made no plan in {dumps[-1]['t']:.0f}s")
            continue
        if not dumps[-1]["has"] or not dumps[-1]["writer"]:
            res.add("WAR-PLACE", "TW.Place loaded", "FAIL", f"{scene}: TW.Place or TW.Place.Write missing")
            continue
        res.add("WAR-PLACE", "rows exist for a side with a plan", "PASS" if nrows > 0 else "FAIL", f"{scene}: {nplans} war plans, most rows ever held {nrows}")
        if nrows == 0:
            continue
        has_cell = any(p["cell"] for ps in plans.values() for _, p in ps)
        if not has_cell:
            res.add("WAR-PLACE", "target cell resolvable", "FAIL", f"{scene}: the probe could not turn a plan target into a cell (needs TW.Place.CellAt(x,y,z) or TW.Know.CellAt)")
            continue
        cover_ok = cover_n = arr_ok = arr_n = 0
        opens = []
        for (key, start), ps in sorted(plans.items(), key=lambda kv: kv[0][1] or 0):
            d0, p0 = ps[0]
            until, cell = p0["untilT"], p0["cell"]
            want = start + p0["far"] / SPEED  # the common arrival: the farthest squad leaves at once, nearer ones wait (W.Lag) and land with it
            for side in p0["sides"]:
                rows = [r for d in ps for r in d[0]["rows"] if r[0] == side and r[1] == cell]
                uniq = {(r[2], r[3], r[4]) for r in rows}
                cover_n += 1
                if any(f < until and t > start and v > 0 for v, f, t in uniq):
                    cover_ok += 1
                if uniq:
                    arr_n += 1
                    plan_rows = [u for u in uniq if abs(u[2] - until) <= 2]  # the plan's own row ends with the plan
                    f = min((u[1] for u in plan_rows), default=min(u[1] for u in uniq))
                    opens.append((p0["far"], f - start))
                    if abs(f - want) <= LAG_TOL:
                        arr_ok += 1
        res.add("WAR-PLACE", "the plan's target cell carries value over the plan", "PASS" if cover_n and cover_ok == cover_n else "FAIL", f"{scene}: {cover_ok}/{cover_n} (plan,side) with value > 0 inside [start, until)")
        if arr_n:
            far_vary = len({round(o[0] / 200) for o in opens}) > 1
            res.add("WAR-PLACE", "the window opens at the common arrival, start + Far/SPEED", "PASS" if arr_ok / arr_n >= 0.8 else "FAIL", f"{scene}: {arr_ok}/{arr_n} rows open within {LAG_TOL}s of start + Far/{SPEED}; (Far, open-start) pairs {[(round(a), round(b, 1)) for a, b in opens[:6]]}; Far varied across plans: {far_vary}")
        # value in points
        vals = [r[2] for d in dumps for r in d["rows"]]
        clamp = 1000  # TW.Place.MAX_VALUE: a row is clamped here
        atclamp = sum(1 for v in vals if abs(v) >= clamp)
        ok = vals and all(0 < abs(v) <= clamp for v in vals) and len({round(v, 1) for v in vals}) > 1 and atclamp <= CLAMP_MAX * len(vals)
        res.add("WAR-PLACE", "value is in requisition points, varies, and does not sit at the clamp", "PASS" if ok else "FAIL",
                f"{scene}: {len(vals)} row samples, min {min(vals):.1f} max {max(vals):.1f}, {len({round(v, 1) for v in vals})} distinct, {atclamp} at the clamp {clamp} (max {CLAMP_MAX:.0%}); supply cap {500} for scale")
        # take the fact away: after a plan ends its cell's value goes (unless another plan wants it)
        gone = gone_n = 0
        ended = {}
        for i, d in enumerate(dumps):
            live = {(p["key"], p["start"]) for p in d["plans"]}
            for k in list(plans):
                if k not in live and any(k == (q["key"], q["start"]) for dd in dumps[:i] for q in dd["plans"]):
                    ended.setdefault(k, d["now"])
        for k, t_end in ended.items():
            d0, p0 = plans[k][0]
            for side in p0["sides"]:
                for d in dumps:
                    if d["now"] >= t_end + 10:
                        wish = d.get("wish") if isinstance(d.get("wish"), dict) else {}
                        writers = wish.get(side) if isinstance(wish.get(side), dict) else {}
                        other = any(q["cell"] == p0["cell"] and side in q["sides"] for q in d["plans"])
                        active = sum(r[2] for r in d["rows"] if r[0] == side and r[1] == p0["cell"] and r[3] <= d["now"] < r[4])
                        gone_n += 1
                        # the plan's own writer must be gone; value on the cell may stay when the general (another writer) or a new plan wants it too
                        if ("warplan:" + p0["key"]) not in writers and (other or active == 0 or any(not w.startswith("warplan:") for w in writers)):
                            gone += 1
                        break
        res.add("WAR-PLACE", "value goes when the plan ends (take the fact away)", "PASS" if gone_n and gone == gone_n else ("NOT RUN" if not gone_n else "FAIL"), f"{scene}: {gone}/{gone_n} ended (plan, side) have no war-plan writer 10s on (value may stay where the general or a new plan wants the cell)")
        # every row has a writer, and the war plan's rows lie on its plan's cells
        orphan = tot = badplan = planrows = 0
        for d in dumps:
            wish = d.get("wish")
            if wish is None:
                continue
            if not isinstance(wish, dict):
                wish = {}  # an empty Lua table is written as []
            wish = {k: (v if isinstance(v, dict) else {}) for k, v in wish.items()}
            for r in d["rows"]:
                if r[3] <= d["now"] < r[4]:
                    tot += 1
                    cells = {c for who, cl in (wish.get(r[0]) or {}).items() for c in cl}
                    if r[1] not in cells:
                        orphan += 1
            for side, writers in wish.items():
                for who, cl in writers.items():
                    if who.startswith("warplan:"):
                        pcells = {c for p in d["plans"] for c in (p.get("cell"), p.get("second")) if side in p["sides"]}
                        planrows += len(cl)
                        badplan += sum(1 for c in cl if c not in pcells)
        res.add("WAR-PLACE", "every active row has a writer; plan rows lie on the plan's cells", "PASS" if tot and orphan == 0 and badplan == 0 else ("NOT RUN" if not tot else "FAIL"), f"{scene}: {orphan}/{tot} active rows with no writer; {badplan}/{planrows} plan-writer rows off the plan's target or second target")
        # prune
        stale = [0, 0]
        for d in dumps:
            for r in d["rows"]:
                stale[1] += 1
                if r[4] <= d["now"] - STALE_AFTER:
                    stale[0] += 1
        maxheld = max(d["nrows"] for d in dumps)
        mx = dumps[-1].get("max") or 20000
        stale_share = stale[0] / max(stale[1], 1)
        res.add("WAR-PRUNE", "stale rows are pruned", "PASS" if stale[0] <= STALE_MAX_ROWS or stale_share <= STALE_MAX_SHARE else "FAIL", f"{scene}: {stale[0]}/{stale[1]} sampled rows ended over {STALE_AFTER}s earlier (max {STALE_MAX_SHARE:.0%} or {STALE_MAX_ROWS})")
        res.add("WAR-PRUNE", "held rows stay far under MAX_ROWS", "PASS" if maxheld <= HELD_MAX_SHARE * mx else "FAIL", f"{scene}: most held {maxheld} of {mx} (max {HELD_MAX_SHARE:.0%})")
        bad = 0
        for a, c in zip(dumps, dumps[1:]):
            if a["nrows"] > 400 or c["nrows"] > 400:
                continue
            have = {(r[0], r[1]) for r in c["rows"]}
            live_plans = {(p["key"], p["start"]) for p in c["plans"]}
            for r in a["rows"]:
                if r[4] > c["now"] + 4 and (r[0], r[1]) not in have:
                    # a row may go only because its plan ended; a row of a plan still alive must stay
                    owners = [p for p in a["plans"] if r[0] in p["sides"] and r[1] in (p.get("cell"), p.get("second"))]
                    if owners and all((p["key"], p["start"]) in live_plans for p in owners):
                        bad += 1
        res.add("WAR-PRUNE", "prune never drops a row still wanted", "PASS" if bad == 0 else "FAIL", f"{scene}: {bad} rows of a living plan vanished before their end")
        tot_ok = all(sum((d["counts"] if isinstance(d["counts"], dict) else {}).values()) == d["nrows"] for d in dumps)
        res.add("WAR-PRUNE", "the row count matches the rows held", "PASS" if tot_ok else "FAIL", f"{scene}: counts {dumps[-1]['counts']} against {dumps[-1]['nrows']} rows listed")


MIN_PLACE_RUNS = 3          # same-arm place runs needed to say what the war's own spread is


def scene_seed_of(run, mapname):
    f = run / "scene.json"
    if not f.exists():
        return None
    sc = json.loads(f.read_text())
    return dict(zip(sc.get("maps", []), sc.get("scene_seeds", []))).get(mapname)


def orders(place_runs, arm, res):
    """The old orders are unchanged when each kind's count in the noplace arm lies within the min to max of at least
    MIN_PLACE_RUNS place runs of the same map and scene seed (kinds with under 20 events in every run are not compared)."""
    maps = sorted({p.name for r in place_runs for p in r.iterdir() if p.is_dir()})
    for name in maps:
        b_file = arm / name / "orders.json"
        want = scene_seed_of(arm, name)
        runs = [r for r in place_runs if (r / name / "orders.json").exists() and scene_seed_of(r, name) == want]
        if not b_file.exists() or len(runs) < MIN_PLACE_RUNS:
            res.add("WAR-PLACE", "old orders unchanged", "NOT RUN", f"{name}: {len(runs)} place runs with the noplace arm's scene seed {want} (need {MIN_PLACE_RUNS}), noplace recording {'present' if b_file.exists() else 'missing'}")
            continue
        b = json.loads(b_file.read_text())
        a = [json.loads((r / name / "orders.json").read_text()) for r in runs]
        notes, bad = [], []
        for k in sorted(set(b).union(*a)):
            xs = [d.get(k, 0) for d in a]
            y = b.get(k, 0)
            if max(xs + [y]) < 20:
                continue
            lo, hi = min(xs), max(xs)
            notes.append(f"{k}: noplace {y}, place {sorted(xs)}")
            if not lo <= y <= hi:
                bad.append(k)
        res.add("WAR-PLACE", "old orders unchanged (noplace within min-max of the place runs)", "PASS" if not bad else "FAIL",
                f"{name}: {len(runs)} place runs; outside the range: {', '.join(bad) or 'none'}; " + "; ".join(notes))


def main():
    args = [a for a in sys.argv[1:]]
    arm = None
    out = None
    if "--noplace-arm" in args:
        i = args.index("--noplace-arm")
        arm = pathlib.Path(args[i + 1])
        del args[i:i + 2]
    if "--json" in args:
        i = args.index("--json")
        out = pathlib.Path(args[i + 1])
        del args[i:i + 2]
    place_arms = []
    while "--place-arm" in args:
        i = args.index("--place-arm")
        place_arms.append(pathlib.Path(args[i + 1]))
        del args[i:i + 2]
    res = Res()
    for r in args:
        run = pathlib.Path(r)
        scene = json.loads((run / "scene.json").read_text()) if (run / "scene.json").exists() else {}
        print(f"== {run.name}: {scene}", flush=True)
        w2(run, res, scene.get("acf", True))
        place(run, res, None)
    if arm:
        orders(list({pathlib.Path(r).resolve(): pathlib.Path(r) for r in args + [str(x) for x in place_arms]}.values()), arm, res)
    if out:
        out.write_text(json.dumps(res.lines, indent=1))
    print(f"\n{sum(1 for l in res.lines if l[2] == 'PASS')} PASS, {res.fails} FAIL, {sum(1 for l in res.lines if l[2] == 'NOT RUN')} NOT RUN")
    return 1 if res.fails else 0


if __name__ == "__main__":
    sys.exit(main())
