"""Summarize a selftest run: python dev/tools/analyze.py <tag> [--units]"""
import json, pathlib, re, sys
import analyze_colony  # dev/tools/analyze_colony.py: the --colony job's section and gates

run = pathlib.Path(__file__).resolve().parent / "runs" / sys.argv[1]
r = json.loads((run / "result.json").read_text())
rows = r["rows"]
print("reason:", r["reason"], "| samples:", len(rows), "| counters:", r["counters"])
print("errors captured:", len(r["errors"]))
for e in r["errors"][:15]:
    print("  ERR", e[:300])
print("notes:")
for n in r["notes"][:60]:
    print("  ", n)
bad = [l for l in r["library"] if l.get("err")]
print("library entries with errors:", len(bad))
for l in bad:
    print("  ", l["name"], "->", l["err"])
COLONY = bool(r["job"].get("colony"))
if COLONY and "--json" not in sys.argv:
    analyze_colony.report(rows)
# Causes that are a decision, not a fault (Unit:Classify in lua/tw/sv_unit_stall.lua names every cause).
DELIBERATE = {"hold", "hulldown", "halt", "arrived", "yield", "recover", "noorder", "idle", "spawn", "moving", "selftest"}
HELD = DELIBERATE - {"moving", "recover"}  # deliberately not travelling: these seconds do not count toward the travel gates
# A sample is "under way" when the unit is meant to be driving: it has an order and is not holding it (garrison, staging,
# reserve, defending, arrived) or still self-testing its drive. Only that time is judged by the travel gate.
NOT_UNDER_WAY = {"hold", "arrived", "halt", "noorder", "selftest", "spawn"}


def under_way(rows):
    """Per non-SPG unit: (seconds under way, u covered while under way, reached an objective)."""
    out, last = {}, {}
    for x in rows:
        for u in x["units"]:
            if not u.get("pos") or u.get("type") == "SPG":
                continue
            o = out.setdefault(u["id"], [0, 0.0, False])
            if u.get("hold") or u.get("why") in ("arrived", "hold"):
                o[2] = o[2] or o[0] > 0  # reached what it was sent to after driving there
            active = u.get("order") not in (None, "none") and not u.get("hold") and u.get("why") not in NOT_UNDER_WAY
            p, q = u["pos"], last.get(u["id"])
            if active:
                o[0] += 1
                if q:
                    o[1] += ((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2) ** 0.5
            last[u["id"]] = p if active else None
    return out


def explained(why):
    """Whether a stationary stretch ([(why, samples)...]) was meant: real holds (HELD) fill at least half of its samples.
    Recovering and trying to move are what a stuck vehicle does, so a stretch made mostly of them is a stall."""
    total = sum(k for _, k in why)
    return total > 0 and sum(k for w, k in why if w in HELD) * 2 >= total


def stationary(rows, min_s, skip_spg=True):
    """Stretches of min_s seconds or more within 100 u of where they began: (unit, seconds, [(why, samples)...], name, type)."""
    track, info = {}, {}
    for x in rows:
        for u in x["units"]:
            if u.get("pos"):
                track.setdefault(u["id"], []).append((x["t"], u["pos"], u.get("why") or "?"))
                info[u["id"]] = (u["name"], u["type"])
    out = []
    for i, pts in track.items():
        if skip_spg and info[i][1] == "SPG":
            continue
        best, bs, be, start = 0, 0, 0, 0
        for j, (t, p, _) in enumerate(pts):
            f = pts[start][1]
            while ((p[0]-f[0])**2 + (p[1]-f[1])**2) ** 0.5 > 100 and start < j:
                start += 1
                f = pts[start][1]
            if t - pts[start][0] > best:
                best, bs, be = t - pts[start][0], start, j
        if best > min_s:
            cnt = {}
            for _, _, w in pts[bs:be + 1]:
                cnt[w] = cnt.get(w, 0) + 1
            out.append((i, best, sorted(cnt.items(), key=lambda kv: -kv[1]), info[i][0], info[i][1]))
    return out


def stall_report(run):
    """Tallies the [TW-stall] lines the server printed: unstick-ladder events by named cause, and recycles."""
    con = run / "console.log"
    if not con.exists():
        return
    ev, rec = {}, {}
    for l in con.read_text(errors="replace").splitlines():
        m = re.search(r"\[TW-stall\] RECYCLE unit \d+ .*? why=(\w+)", l)
        if m:
            rec[m.group(1)] = rec.get(m.group(1), 0) + 1
            continue
        m = re.search(r"\[TW-stall\] unit \d+ .*? rung (\d+) why=(\w+)", l)
        if m:
            ev[m.group(2)] = ev.get(m.group(2), 0) + 1
    print("unstick events by cause:", ev or "none", "| stall recycles by cause:", rec or "none")


if rows:
    def series(k):
        return [x.get(k) or 0 for x in rows]
    pb = series("tw_avg"); p99 = series("tw_p99"); tick = series("tick_avg"); tmax = series("tick_max")
    print(f"TW avg ms: mean {sum(pb)/len(pb):.3f} max {max(pb):.3f} | TW p99 max {max(p99):.3f} | TW peak {max(series('tw_peak')):.2f}")
    print(f"server tick interval: mean {sum(tick)/len(tick):.2f} ms, worst {max(tmax):.1f} ms (15.15 = on time)")
    last = rows[-1]
    seen = {(e["At"], e["Ms"]) for e in r.get("sched_slow") or []}
    for e in [x for x in r.get("sched_slow_first") or [] if (x["At"], x["Ms"]) not in seen] + (r.get("sched_slow") or []):
        print(f"  slow TW tick at t={e['At'] - (r.get('start') or 0):.1f}: {e['Ms']:.0f} ms = task {e.get('Task')} {e.get('TaskMs',0):.0f} ms, units {e.get('UnitsMs',0):.0f} ms, job {e.get('Job')} {e.get('JobMs',0):.0f} ms, GC freed {e.get('GcFreedKb', '?')} KB, spans { {k: round(v) for k, v in (e.get('Spans') or {}).items()} }")
    for b in r.get("paste_bench") or []:
        print(f"  paste {b['name']:<22} {b['type']:<9} read {b.get('read_ms', 0):5.1f} | decompress {b.get('decompress_ms', 0):6.1f} | AD2 decode {b['decode_ms']:6.1f} | TW codec {b.get('codec_ms', 0):6.1f} | pre-decoded load {b.get('pre_ms', 0):6.1f} ms (ok {b.get('pre_ok')}, {b.get('pre_bytes', 0)} B) | paste {b['paste_ms']:7.1f} ms | ents {b['ents']:>3} {b.get('err') or ''}")
    for b in r.get("paste_bench") or []:  # task P1: AdvDupe2 one-tick paste vs TW's incremental paster
        if "tw_max_ms" in b:
            print(f"  P1 {b['name']:<22} AD2 one tick {b['paste_ms']:6.1f} ms ({b['ents']:>3} ents) | TW worst tick {b['tw_max_ms'] or 0:5.1f}, final {b['tw_final_ms'] or 0:5.1f}, wall {b['tw_wall_ms'] or 0:6.1f} ms over {b['tw_ticks']} ticks ({b['tw_ents']:>3} ents) {b.get('tw_err') or ''}")
            sp = b.get("tw_split") or {}
            if sp or b.get("tw_worst_ent"):
                print(f"     final tick: chips {sp.get('Chips', 0):.1f} + PostEntityPaste {sp.get('Post', 0):.1f} + FinishPasting {sp.get('Finish', 0):.1f} ms | slowest part {b.get('tw_worst_ent')} {b.get('tw_worst_ent_ms') or 0:.1f} ms | PostEntityPaste by class: { {k: round(v, 1) for k, v in sorted((sp.get('PostBy') or {}).items(), key=lambda kv: -kv[1])[:4]} } | FinishPasting by listener: { {k: round(v, 1) for k, v in sorted((sp.get('FinishBy') or {}).items(), key=lambda kv: -kv[1])[:4]} }")
            if b.get("got") != b.get("got_pb"):
                print(f"     class counts differ: AD2 {b.get('got')} TW {b.get('got_pb')}")
    for b in r.get("npc_bench") or []:
        print(f"  npc {b['kind']:<8} weapon {b['weapon'] or '(none)':<14} spawn ms (1st..4th): {b['ms']}")
    pb = r.get("paste_bench") or []
    if pb:
        want, got = {}, {}
        for b in pb:
            for k, v in b.get("want", {}).items():
                want[k] = want.get(k, 0) + v
            for k, v in b.get("got", {}).items():
                got[k] = got.get(k, 0) + v
        print("  entities in files vs created, by class (missing first):")
        for k in sorted(want, key=lambda c: got.get(c, 0) - want[c]):
            print(f"    {k:<28} want {want[k]:>4}  got {got.get(k, 0):>4}  missing {want[k] - got.get(k, 0):>4}")
        print("  outside errors:", {k[:70]: v for k, v in sorted((r.get("outside") or {}).items(), key=lambda kv: -kv[1])[:6]})
    over = [(x["t"], round(x["tick_max"])) for x in rows if x["tick_max"] > 100]
    print("server ticks over 100 ms (t, ms):", over)
    cf, cl = r.get("census_first") or {}, r.get("census_last") or {}
    grown = sorted(((cl[k] - cf.get(k, 0), k, cf.get(k, 0), cl[k]) for k in cl), reverse=True)
    pbg = [g for g in grown if not g[1].startswith(("G.", "_", "E.", "N.", "R."))][:5]
    eg = [g for g in grown if g[1].startswith(("E.", "R."))][:8]
    if cf and eg:  # task P5: entity Lua tables by class (E.) with live counts (N.), and the registry (R.)
        print("entity table growth (entries, t=20s -> end): " + ", ".join(
            f"{k} {a}->{b} (n {cf.get('N.' + k[2:], '-')}->{cl.get('N.' + k[2:], '-')})" for _, k, a, b in eg))
    if cf and pbg and pbg[0][0] > 0:
        print("TW table growth (entries, t=20s -> end): " + ", ".join(f"{k} {a}->{b}" for _, k, a, b in pbg))
    og = [g for g in grown if g[1].startswith("G.")][:6]
    if og:  # task P5: other addons' globals, to name a non-TW owner
        print(f"global table growth (census {cf.get('_census_ms')}/{cl.get('_census_ms')} ms): " + ", ".join(f"{k} {a}->{b}" for _, k, a, b in og))
    kb = [x["lua_kb"] for x in rows if x.get("lua_kb")]
    if kb:  # Lua heap: a steady climb over a long run is a leak; a sawtooth is normal GC
        print(f"lua heap: first {kb[0]} KB, min {min(kb)}, max {max(kb)}, last {kb[-1]}")
        n = len(kb) // 5
        if n:  # task P5: the floor (per-fifth minimum) rising is retained memory, not GC sawtooth
            print("lua heap floor per fifth (MB):", [round(min(kb[i * n:(i + 1) * n]) / 1024, 1) for i in range(5)])
    if last.get("gc_idle_ms") is not None:  # scheduler idle GC: total ms spent and cycles it finished
        print(f"idle GC: {last['gc_idle_ms']} ms over the run, {last['gc_idle_cycles']} cycles finished by TW steps, "
              f"{last.get('gc_long', '?')} single steps over 5 ms (worst {last.get('gc_long_max', '?')} ms)")
    if r.get("gc_long_last"):  # the last long idle-GC steps: ms and heap freed in that step (0: mark or atomic phase)
        print("long idle-GC steps (ms, freed KB):", [(e["Ms"], e["FreedKb"]) for e in r["gc_long_last"]])
    tm = [x.get("tick_max") or 0 for x in rows if x["t"] >= 5]
    if tm:  # per-second server tick peaks after start-up: the hitches a player feels
        print(f"server tick peaks per second (t>=5): over 50 ms {sum(v > 50 for v in tm)}, over 100 ms {sum(v > 100 for v in tm)}, max {max(tm):.0f}")
    if rows[0].get("leak"):
        for k in rows[0]["leak"]:
            print(f"leak {k}: first {rows[0]['leak'][k]} last {last['leak'][k]}")
    for e in r.get("part_spikes") or []:  # play-time parts over 20 ms: factory vs modifiers, heap delta (<0 = GC ran inside)
        print(f"  slow part at t={e['At'] - (r.get('start') or 0):.1f}: {e['Ms']:.0f} ms {e['Class']} {e['Model']} (factory {e['CreateMs']:.0f} ms, heap {e['GcKb']:+d} KB)")
    iw = r.get("inf_warm")
    if iw:  # infantry warm-up cost per (kind, weapon), cold
        print("infantry warm-up ms:", "no spawn point" if isinstance(iw, dict) else [(e["Kind"], e["Weapon"], round(e["Ms"])) for e in iw])
    vw = r.get("veh_warm")
    if vw:  # part-class warm-up: cold build cost per class at map start
        print("part warm-up ms:", sorted(((k, round(e["Ms"]), e["Ok"], e.get("N", 1)) for k, e in vw.items()), key=lambda x: -x[1]), "(class, worst ms, built, models)")
        if r.get("veh_warm_done"):
            print(f"part warm-up finished at t={r['veh_warm_done'] - (r.get('start') or 0):.1f}")
        bad = {k: e.get("Why") for k, e in vw.items() if not e["Ok"]}
        if bad:
            print("part warm-up not built:", bad)
    w = (last.get("paste") or {}).get("Worst")
    if w:  # task P1: breakdown of the worst play-time TW paste
        print("worst play paste:", w)
    print("paste:", last.get("paste"), "| queue:", last.get("queue"), "| ents:", last.get("ents"), "| npcs:", last.get("npcs"))
    print("bases:", last["bases"])
    print("zones:", last["zones"])
    print("squads:", last.get("squads"))
    print("bot hostile over time:", [(x["t"], x.get("bot_hostile")) for x in rows[::15]])
    if "--units" in sys.argv:
        for x in rows[::10]:
            print(f"t={x['t']}")
            for u in x["units"]:
                print("   ", u)
    # Movement per unit
    first, moved = {}, {}
    for x in rows:
        for u in x["units"]:
            if u.get("pos"):
                first.setdefault(u["id"], (u["pos"], u["name"], u["type"]))
                f = first[u["id"]][0]
                d = ((u["pos"][0]-f[0])**2 + (u["pos"][1]-f[1])**2) ** 0.5
                moved[u["id"]] = max(moved.get(u["id"], 0), d)
    for i, d in moved.items():
        print(f"  unit {i} {first[i][1]} ({first[i][2]}) max displacement {d:.0f}u")
    # Longest stretch each unit stayed within 100 u of where the stretch began (Phase 3 gate: none over 20 s, except
    # units holding a zone or artillery). Each stretch is named by the dominant `why` the unit reported during it.
    for i, dur, why, name, kind in stationary(rows, 20):
        tag = "deliberate" if why[0][0] in DELIBERATE else "FAULT"
        print(f"  stationary {dur:.0f}s: unit {i} {name} ({kind}) why={', '.join(f'{w}:{n}' for w, n in why[:3])} [{tag}]")
    stall_report(run)
    ns = r.get("nav_stats")
    if ns:
        print(f"nav search: {ns['Searches']} searches ({ns['Fails']} failed), {ns['Iter']} node expansions (max {ns['MaxIter']} in one), "
              f"worst slice {ns['WorstSliceMs']:.2f} ms, total {ns['TotalMs']:.0f} ms incl. waiting; bad-node memory {r.get('bad_nodes')}")
    for k in ("route", "spot"):
        if r.get(k):
            print(f"learned {k}: " + "; ".join(f"{c}: " + ",".join(f"{o}={w:.1f}/{l:.1f}" for o, (w, l) in list(v.items())[:4]) for c, v in list(r[k].items())[:6]))


# ---- verdict: python dev/tools/analyze.py <tag> --json [--gates a,b,c] -------------------------------
ORIGINAL_LINKS = {"ACE-Weapons-Plus", "ACF-Extra-ClockEFFX", "ACF-Extras", "ArmoredCombatExtended"} # ACE-ACF-Profiling was a dangling link, gone since archive row 698
DS_ADDONS = pathlib.Path(r"C:\Users\owner\Dev\gmodds\server\garrysmod\addons")
GATES = ["no_pb_errors", "all_spawned", "moved", "fired", "hit", "killed", "captured", "restored"]  # "completed" is informational


def verdict(r):
    c, rows = r["counters"], r["rows"]
    tw_errs = [e for e in r["errors"] if re.search(r"pb_npc_bases|total warfare|total_warfare|lua/tw/|\bpb_|\[pb\] ", e.lower())]
    con = run / "console.log"  # the probe's list misses errors raised outside its hook; scan the server log too
    if con.exists():
        tw_errs += [l.strip() for l in con.read_text(errors="replace").splitlines()
                    if re.search(r"\[(pb_npc_bases|total warfare|total_warfare)\]|addons/(pb_npc_bases|total warfare|total_warfare)/lua", l, re.I) and re.search(r"attempt to|error", l, re.I)]
    want = r["job"].get("units", 0)
    # The global cap (tw_max_units, shared fairly) can hold a base below its own MaxUnits: expect its fair share then.
    if r.get("cap") is not None and rows and rows[-1]["bases"]:
        want = min(want, r["cap"] // len(rows[-1]["bases"]))
    most = {}
    last_bases = rows[-1]["bases"] if rows else []
    for x in rows:
        for b in x["bases"]:
            most[b["n"]] = max(most.get(b["n"], 0), b.get("units", 0))
    first, far, seen, kind = {}, {}, {}, {}
    for x in rows:
        for u in x["units"]:
            if u.get("pos"):
                kind[u["id"]] = u.get("type")
                if u.get("why") not in HELD: seen[u["id"]] = seen.get(u["id"], 0) + 1  # one sample per second
                f = first.setdefault(u["id"], u["pos"])
                far[u["id"]] = max(far.get(u["id"], 0), ((u["pos"][0] - f[0]) ** 2 + (u["pos"][1] - f[1]) ** 2) ** 0.5)
    # Fair gate: artillery (SPG) holds position by design, and late spawns or units holding most of their life have had
    # no time, so only mobile units with 40 s or more outside deliberate holds count; each must have covered 1500 u.
    far = {i: d for i, d in far.items() if kind.get(i) != "SPG" and seen.get(i, 0) >= 40}
    traveled = sum(1 for d in far.values() if d > 1500)
    # Redefined travel gate (task mobility-2): deliberate holds are excluded; a unit under way for 40 s or more must cover
    # 1500 u while under way or reach its objective; so must every stall-recycled unit. The old metric stays as moved_old.
    # Units the server recycled for stalling are always judged, however short their life.
    stalled = {int(m) for m in re.findall(r"\[TW-stall\] RECYCLE unit (\d+)", con.read_text(errors="replace"))} if con.exists() else set()
    uw = {i: o for i, o in under_way(rows).items() if o[0] >= 40 or i in stalled}
    went = sum(1 for o in uw.values() if o[1] > 1500 or o[2])
    benched = len(re.findall(r"\[TW-stall\] BENCH", con.read_text(errors="replace"))) if con.exists() else 0
    faults = [(i, round(dur), w[0][0], n) for i, dur, w, n, _ in stationary(rows, 30) if not explained(w)]
    recycled_stall = len(re.findall(r"\[TW-stall\] RECYCLE", con.read_text(errors="replace"))) if con.exists() else 0
    now = {p.name for p in DS_ADDONS.iterdir() if re.search(r"ACF|ACE|Armored|tw_npc", p.name)}
    v = {
        "no_pb_errors": not tw_errs,
        "all_spawned": bool(last_bases) and all(not b.get("err") and most.get(b["n"], 0) >= want for b in last_bases),
        "moved": not uw or went / len(uw) >= 0.8,
        "moved_old": bool(far) and traveled / len(far) >= 0.8,
        "moved_1500": bool(far) and traveled / len(far) >= 0.9,  # mobility task: >= 90 % of non-SPG units travel over 1500 u
        "no_unexplained_stall": not faults,                       # no unit stationary over 30 s without a deliberate cause
        "fired": c.get("shots", 0) > 0,
        "hit": c.get("hits", 0) > 0,
        "killed": c.get("kills", 0) > 0,
        "captured": c.get("caps", 0) > 0,
        "completed": not str(r["reason"]).startswith("early"),
        "restored": now == ORIGINAL_LINKS and not (pathlib.Path(__file__).resolve().parent / "runs" / ".staging.json").exists(),
    }
    v["numbers"] = {"tw_errors": tw_errs[:5], "units_wanted_per_base": want, "max_units_per_base": most,
                    "base_errors": [b.get("err") for b in last_bases if b.get("err")], "outside_errors": r.get("outside", {}), "units_tracked": len(far),
                    "units_over_1500u": traveled, "under_way_units": len(uw), "under_way_went": went,
                    "under_way_stuck": sorted((i, o[0], round(o[1])) for i, o in uw.items() if not (o[1] > 1500 or o[2])), "selftest_benched": benched, "unexplained_stalls": faults, "stall_recycles": recycled_stall, "counters": c, "ds_addons_now": sorted(now), "reason": r["reason"]}
    if COLONY: v.update(analyze_colony.gates(rows))
    return v


if "--json" in sys.argv:
    v = verdict(r)
    (run / "verdict.json").write_text(json.dumps(v, indent=1))
    wanted = analyze_colony.GATES if COLONY else GATES
    if "--gates" in sys.argv:
        wanted = sys.argv[sys.argv.index("--gates") + 1].split(",")
    failed = [g for g in wanted if not v[g]]
    n = v["numbers"]
    if COLONY: print("colony:", v["colony_numbers"])
    print("verdict:", {g: v[g] for g in (analyze_colony.GATES if COLONY else GATES)}, "| mobility:", {g: v[g] for g in ("moved_old", "moved_1500", "no_unexplained_stall")}, "| stall recycles:", n["stall_recycles"], "| self-test benched:", n["selftest_benched"])
    print(f"travel: under way {n['under_way_went']}/{n['under_way_units']} went (gate 80 %, deliberate holds excluded; stuck: {n['under_way_stuck']}) | old: {n['units_over_1500u']}/{n['units_tracked']} over 1500 u")
    print("FAILED gates:" if failed else "all requested gates pass", failed or wanted)
    sys.exit(1 if failed else 0)
