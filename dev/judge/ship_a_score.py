"""Ship A scorer (S1 measurement in every run). See dev/judge/ship_a.md.

    python dev/judge/ship_a_score.py <tag> [<tag> ...]      # tags recorded by ship_a_run.py
    python dev/judge/ship_a_score.py --selftest              # the scorer against synthetic good and bad measurements, no server

Reads, per run: dev/tools/runs/<tag>-<map>/{result.json,verdict.json} (what the mod recorded) and
dev/judge/runs/<tag>/<map>/{plan.json,ship_a_clock.json} (the judge's clock and the stalls it injected).
The scorer does not know the mod's field names: it finds the measurement by what the keys say (see FIELDS) and prints
the path it used. A field it cannot find is MISSING, which is not a pass. Nothing here reads the mod's code.
"""
import json, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
RUNS = HERE.parent / "tools" / "runs"
# Proposed numbers (the owner's to change).
HITCH_MS = 50          # BUILD_PLAN S1: a TW hitch is a tick over this
STALL_MIN, STALL_MAX = 100, 400   # an injected 120 ms busy-wait must be measured inside this
MATCH_S = 1.0          # a measured event matches an injected one if their times differ by at most this
CLOCK_TOL_MS, CLOCK_TOL_FRAC = 10, 0.10   # worst tick against the independent clock
COUNT_TOL = 2          # plus one per tick of the judge's clock within 5 ms of the limit: two clocks disagree there

def locate(result, verdict):
    """-> {field: (path, value)} from the installed measurement: result.json["s1"] and verdict.json["smooth"]."""
    found = {}
    s1 = result.get("s1") or {}
    for name, key in (("worst", "worst_ms"), ("over50", "over_total"), ("ticks", "ticks"), ("tw_n", "tw_over"), ("outside_n", "outside_over"),
                      ("spawn_n", "spawn_over"), ("wrapped", "wrapped")):
        if s1.get(key) is not None:
            found[name] = (f"result.json:s1.{key}", s1[key])
    ev = s1.get("events")
    if isinstance(ev, list):
        found["tw"] = ("result.json:s1.events[Class=tw]", [e for e in ev if e.get("Class") == "tw"])
        found["outside"] = ("result.json:s1.events[Class=outside]", [e for e in ev if e.get("Class") == "outside"])
        found["spawn"] = ("result.json:s1.events[VehicleSpawn]", [e for e in ev if e.get("VehicleSpawn") is not None])
    if isinstance(verdict.get("smooth"), bool):
        found["gate"] = ("verdict.json:smooth", verdict["smooth"])
    return found


def item(x):
    """A measured stall event -> (time, ms, text of its cause and top callbacks)."""
    text = " ".join([str(x.get("Cause", ""))] + [str(r.get("Name", "")) for r in x.get("Top", [])])
    return x.get("T"), x.get("Ms"), text


def near(t, cands):
    return t is not None and any(abs(t - c) <= MATCH_S for c in cands)


BASE = [0.0]


def cands(ev_t, up, start):
    """The event's time in the base the measurement uses (chosen once per run by pick_base)."""
    return [ev_t - BASE[0]]


def pick_base(events, items, up, start):
    """The mod may stamp times from the server clock, from the war's start or from when TW came up: use the one that agrees with most injected stalls."""
    best = (-1, 0.0)
    for b in (0.0, start or 0.0, up or 0.0):
        n = sum(1 for e in events if any(x[0] is not None and abs(x[0] - (e["t"] - b)) <= MATCH_S for x in items))
        if n > best[0]:
            best = (n, b)
    BASE[0] = best[1]


def status(ok, why):
    return ("PASS" if ok else "FAIL", why)


def check_run(name, result, verdict, clock, plan):
    """-> list of (check id, status, text)."""
    out = []
    F = locate(result, verdict)
    mode = plan.get("mode")
    start = result.get("start") or 0
    up = clock.get("up")
    gaps = [g for g in clock.get("gaps", [])]
    mine_over = [g for g in gaps if g["ms"] > HITCH_MS]
    straddle = sum(1 for g in gaps if abs(g["ms"] - HITCH_MS) <= 5)
    mine_worst = max([g["ms"] for g in gaps if g["t"] >= start] or [0])
    ev = clock.get("events", [])
    tw_ev = [e for e in ev if e["kind"] == "tw"]
    out_ev = [e for e in ev if e["kind"] == "out"]

    w = (F.get("wrapped") or (0, {}))[1]
    live = F.get("ticks", (0, 0))[1] > 0 and all((w.get(k) or 0) > 0 for k in ("hook", "timer", "cascade", "ent"))
    out.append(("COV-probe-live", "PASS" if live else "FAIL", f"ticks={F.get('ticks', (0, 0))[1]} wrapped={w}"))
    for need in ("worst", "over50", "tw", "outside", "spawn", "gate"):  # coverage: the fields exist in this run
        out.append((f"COV-{need}", "PASS" if need in F else "MISSING", F[need][0] if need in F else "no field found"))
    if mode == "coverage":
        return out
    if not clock.get("gaps") and not ev and up is None:
        return out + [("CLOCK", "NOT RUN", "the judge's clock recorded nothing: the injection file never ran")]
    tw = [item(x) for x in F["tw"][1]] if "tw" in F else None
    outs = [item(x) for x in F["outside"][1]] if "outside" in F else None
    pick_base(ev, (tw or []) + (outs or []), up, start)

    if mode in ("inject",):
        if len(tw_ev) < 3:
            out.append(("TRUTH-1", "NOT RUN", f"only {len(tw_ev)} TW stalls fired"))
        elif tw is None:
            out.append(("TRUTH-1", "MISSING", "no list of TW hitches"))
        else:
            rows, ok = [], True
            for e in tw_ev:
                hit = [x for x in tw if near(x[0], cands(e["t"], up, start))]
                good = [x for x in hit if x[1] is not None and STALL_MIN <= x[1] <= STALL_MAX and e["name"].lower() in x[2].lower()]
                ok &= bool(good)
                rows.append(f"{e['name']} {e['ms']:.0f} ms: measured {[(x[0], x[1]) for x in hit]} named={bool(good)}")
            out.append(("TRUTH-1", *status(ok, "; ".join(rows))))
    if mode in ("inject", "outonly"):
        if len(out_ev) < 3:
            out.append(("TRUTH-2", "NOT RUN", f"only {len(out_ev)} outside stalls fired"))
        elif tw is None or outs is None:
            out.append(("TRUTH-2", "MISSING", "no TW list or no outside list to compare"))
        else:
            rows, ok = [], True
            for e in out_ev:
                as_tw = [x for x in tw if near(x[0], cands(e["t"], up, start))]
                named = [x for x in tw if "judgeoutsidestall" in x[2].lower()]
                as_out = [x for x in outs if near(x[0], cands(e["t"], up, start)) and (x[1] or 0) >= STALL_MIN]
                good = not as_tw and not named and bool(as_out)
                ok &= good
                rows.append(f"{e['name']} {e['ms']:.0f} ms: counted as TW {len(as_tw)}, kept outside {len(as_out)}")
            out.append(("TRUTH-2", *status(ok, "; ".join(rows))))
    if mode in ("inject", "outonly") and "worst" in F:
        w = F["worst"][1]
        ok = w >= STALL_MIN and abs(w - mine_worst) <= max(CLOCK_TOL_MS, CLOCK_TOL_FRAC * mine_worst)
        out.append(("WORST", *status(ok, f"worst tick measured {w:.0f} ms, judge's clock {mine_worst:.0f} ms")))

    if mode == "quiet" or True:  # the not-invented checks apply to every run with a clock
        if "over50" in F and "tw_n" in F:
            n = F["over50"][1]
            tol = COUNT_TOL + straddle
            ok = abs(n - len(mine_over)) <= tol and F["tw_n"][1] <= len(mine_over) + tol
            out.append(("NOT-INVENTED-count", *status(ok, f"ticks over {HITCH_MS} ms: measured {n}, TW-caused {F['tw_n'][1]}, judge's clock {len(mine_over)}, allowed difference {tol} (2 + {straddle} ticks within 5 ms of the limit)")))
        if tw is not None:
            ghosts = [x for x in tw if not any(abs((x[0] if x[0] is not None else -1e9) - c) <= 2 for g in mine_over for c in cands(g["t"], up, start))]
            out.append(("NOT-INVENTED-times", *status(not ghosts, f"{len(ghosts)} TW hitches at times where the judge's clock saw no tick over {HITCH_MS} ms: {[(x[0], x[1]) for x in ghosts][:5]}")))
        if mode == "quiet" and "worst" in F:
            w = F["worst"][1]
            ok = abs(w - mine_worst) <= max(CLOCK_TOL_MS, CLOCK_TOL_FRAC * mine_worst)
            out.append(("WORST", *status(ok, f"worst tick measured {w:.0f} ms, judge's clock {mine_worst:.0f} ms")))
    if "gate" in F and "tw_n" in F:
        want = F["tw_n"][1] == 0
        out.append(("GATE", *status(F["gate"][1] == want, f"smooth={F['gate'][1]}, TW-caused ticks over {HITCH_MS} ms: {F['tw_n'][1]} (gate must be true exactly when none)")))
        if mode == "inject":
            out.append(("GATE-fails-on-TW-stall", *status(F["gate"][1] is False, f"smooth={F['gate'][1]} with three 120 ms TW stalls")))
    return out


def run_type(argv):
    a = " ".join(argv)
    if "--arena" in a: return "arena"
    if "--duel" in a: return "duel"
    if "--ladder" in a: return "ladder"
    if "--war-start" in a:
        for f, n in (("--spectate", "war-start-spectate"), ("--battle", "war-start-battle"), ("--sides", "war-start-sides")):
            if f in a: return n
        return "war-start"
    if any(f in a for f in ("--colony", "--arrive", "-bench")): return "not-a-war"
    return "default-no-acf" if "--no-acf" in a else "default"


WAR_TYPES = ["default", "default-no-acf", "war-start", "war-start-battle", "war-start-sides", "war-start-spectate", "duel", "ladder", "arena"]


def score(tags):
    allrows, types = [], {}
    for tag in tags:
        for d in sorted((HERE / "runs" / tag).glob("*/plan.json")):
            m, plan = d.parent.name, json.loads(d.read_text())
            res_p, ver_p = RUNS / f"{tag}-{m}" / "result.json", RUNS / f"{tag}-{m}" / "verdict.json"
            if not res_p.exists():
                clk_p = d.parent / "ship_a_clock.json"
                clk = json.loads(clk_p.read_text()) if clk_p.exists() else {}
                if clk.get("up") is not None:
                    # The war had started (TW units existed) and the server then stopped ticking: swarm killed it on the
                    # heartbeat and wrote no result. A server that stalls this long during a war is not smooth.
                    gaps = sorted(clk.get("gaps", []), key=lambda g: -g["ms"])[:3]
                    last = (clk.get("gaps") or [{}])[-1]
                    why = (f"server stopped ticking {clk['now'] - clk['up']:.0f} s after TW came up (last clock write at CurTime {clk['now']:.0f}); "
                           f"worst gaps {[(round(g['t']), round(g['ms'])) for g in gaps]}, last gap {last}; no result.json")
                    print(f"[{tag} {m}] HANG during the war: {why}")
                    allrows.append((tag, m, "S1-HANG", "FAIL", why))
                else:
                    print(f"[{tag} {m}] NOT RUN: the server never reached the war (boot), no result.json")
                    allrows.append((tag, m, "RUN", "NOT RUN", "boot never reached the war"))
                continue
            res = json.loads(res_p.read_text())
            ver = json.loads(ver_p.read_text()) if ver_p.exists() else {}
            clk_p = d.parent / "ship_a_clock.json"
            clk = json.loads(clk_p.read_text()) if clk_p.exists() else {}
            rt = run_type(plan.get("argv", []))
            print(f"[{tag} {m}] plan={plan.get('mode')} type={rt} seed={plan.get('seed')}")
            for cid, st, why in check_run(f"{tag}-{m}", res, ver, clk, plan):
                print(f"   {st:8} {cid}: {why}")
                allrows.append((tag, m, cid, st, why))
                if cid.startswith("COV-"):
                    types.setdefault(rt, []).append(st)
    print("\nCoverage by run type (every war-running swarm.py type must carry all six fields):")
    for t in WAR_TYPES:
        s = types.get(t)
        print(f"   {t:22} " + ("NOT RUN" if not s else "PASS" if all(x == "PASS" for x in s) else "FAIL (" + ",".join(sorted(set(s))) + ")"))
    bad = [r for r in allrows if r[3] != "PASS"]
    print(f"\n{len(allrows) - len(bad)} checks passed, {len(bad)} not passed (FAIL, MISSING or NOT RUN)")
    return 1 if bad else 0


def selftest():
    """Synthetic measurements: a correct one passes; a TW-everything one, a nothing one and a made-up one fail."""
    clock = {"up": 100.0, "gaps": [{"t": 150.0, "ms": 122}, {"t": 200.0, "ms": 121}, {"t": 120.0, "ms": 70}],
             "events": [{"kind": "tw", "name": "TW_JudgeStall_1", "t": 150.0, "ms": 120}, {"kind": "tw", "name": "TW_JudgeStall_2", "t": 250.0, "ms": 120},
                        {"kind": "tw", "name": "TW_JudgeStall_3", "t": 300.0, "ms": 120}, {"kind": "out", "name": "JudgeOutsideStall_1", "t": 200.0, "ms": 120},
                        {"kind": "out", "name": "JudgeOutsideStall_2", "t": 350.0, "ms": 120}, {"kind": "out", "name": "JudgeOutsideStall_3", "t": 400.0, "ms": 120}]}
    clock["gaps"] += [{"t": 250.0, "ms": 121}, {"t": 300.0, "ms": 120}, {"t": 350.0, "ms": 121}, {"t": 400.0, "ms": 122}]
    plan = {"mode": "inject"}
    W = {"hook": 3, "timer": 3, "cascade": 3, "ent": 3}
    def mk(tw, out, over, worst, gate):
        ev = [dict(e, Class="tw") for e in tw] + [dict(e, Class="outside") for e in out]
        return {"start": 100.0, "s1": {"worst_ms": worst, "over_total": over, "ticks": 9000, "tw_over": len(tw), "outside_over": len(out), "spawn_over": 0, "wrapped": W, "events": ev}}, {"smooth": gate}
    T = lambda t, c: {"T": t, "Ms": 121, "Cause": c}
    good = mk([T(150, "timer TW_JudgeStall_1"), T(250, "timer TW_JudgeStall_2"), T(300, "timer TW_JudgeStall_3")],
              [T(200, "outside TW"), T(350, "outside TW"), T(400, "outside TW")], 6, 122, False)
    everything = mk([T(150, "timer TW_JudgeStall_1"), T(200, "unknown"), T(250, "timer TW_JudgeStall_2"), T(300, "timer TW_JudgeStall_3"), T(350, "x"), T(400, "x")], [], 6, 122, False)
    nothing = mk([], [T(150, "?"), T(200, "?"), T(250, "?"), T(300, "?"), T(350, "?"), T(400, "?")], 6, 122, True)
    made_up = mk([T(150, "timer TW_JudgeStall_1"), T(250, "timer TW_JudgeStall_2"), T(300, "timer TW_JudgeStall_3"), T(33, "TW_task x")], [T(200, "?"), T(350, "?"), T(400, "?")], 6, 122, False)
    ok = True
    for label, (res, ver), expect_all_pass in (("good", good, True), ("tw-everything", everything, False), ("nothing", nothing, False), ("made-up hitch", made_up, False)):
        rows = check_run(label, res, ver, clock, plan)
        passed = all(st == "PASS" for _, st, _ in rows)
        print(f"{label:16} -> {'all PASS' if passed else 'not passed: ' + ','.join(c for c, st, _ in rows if st != 'PASS')}")
        ok &= passed == expect_all_pass
    print("selftest", "OK" if ok else "BROKEN")
    return 0 if ok else 1


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        sys.exit(selftest())
    sys.exit(score(sys.argv[1:]))
