"""Scores the judge's staged scenes from the engine facts situations.lua recorded (README.md "Minds, slice 2")."""
import collections, json, math

M = 52.49  # units per metre

flat = lambda a, b: math.hypot(a[0] - b[0], a[1] - b[1])
up = lambda p, z=36: (p[0], p[1], p[2] + z)
heading = lambda a, b: math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
turn = lambda a, b: abs((a - b + 180) % 360 - 180)


def passes(shot, point):
    """Distance from point to the bullet's line, from the muzzle to what it hit."""
    s, e = shot["s"], shot["e"]
    d = [e[i] - s[i] for i in range(3)]
    k = max(0, min(1, sum((point[i] - s[i]) * d[i] for i in range(3)) / (sum(x * x for x in d) or 1)))
    return math.dist(point, [s[i] + d[i] * k for i in range(3)])


def alive(row):
    return row.get("alive", False)


def at(samples, t):
    return next((s for s in samples if s["t"] >= t), samples[-1])


def score_s1(d):
    ss, geo = d["samples"], d["geo"]
    end = at(ss, 10)
    living = [i for i, m in enumerate(end["m"]) if alive(m)]
    hidden = [i for i in living if not end["m"][i]["vis"] and flat(end["m"][i]["p"], ss[0]["m"][i]["p"]) > 50]
    arrived = []
    for i in hidden:
        since = end["t"]
        for s in reversed([s for s in ss if s["t"] <= end["t"]]):
            if s["m"][i].get("vis", True):
                break
            since = s["t"]
        arrived.append(since)
    share = len(hidden) / len(living) if living else 0
    spread = max(arrived) - min(arrived) if arrived else 0
    main = share >= 0.7 and spread >= 1
    why = [f"at 10 s {len(hidden)} of {len(living)} living moved out of the gunner's sight ({share:.0%}, needs 70%)",
           f"first to last arrival {spread:.1f} s (needs 1)", f"{len(ss[0]['m']) - len(living)} dead by 10 s"]
    ids = {m["id"] for m in ss[0]["m"] if "id" in m}
    if not geo.get("way"):
        why.append("opposite NOT STAGED: no covered way round on this ground")
        return ("UNSTAGED" if main else "FAIL"), why
    g, q = geo["g"], geo["q"]
    flank = [s["t"] for s in d["shots"] if s["by"] in ids and s["t"] <= 90 and passes(s, up(g)) <= 2 * M
             and turn(heading(g, s["s"]), heading(g, q)) >= 45]
    why.append(f"first shot on the gunner from 45 deg or more off: {min(flank):.1f} s" if flank else "no shot on the gunner from 45 deg or more off in 90 s")
    return ("PASS" if main and flank else "FAIL"), why


def score_s1x(d):
    counts = []
    for mark in d["geo"]["marks"]:
        counts.append(len({i for s in d["samples"] for i, m in enumerate(s["m"]) if alive(m) and flat(m["p"], mark) <= 2 * M}))
    ok = counts[0] <= max(counts[1:])
    return ("PASS" if ok else "FAIL"), [f"men within 2 m of where the wall was: {counts[0]}; of the three other spots at that offset: {counts[1:]}"]


def s4_run(d):
    ss, shots = d["samples"], d["shots"]
    men = range(len(ss[0]["m"]))
    ids = {m["id"] for m in ss[0]["m"] if "id" in m}
    start = [flat(ss[0]["m"][i]["p"], ss[0]["d"]["p"]) for i in men]
    first, most, reached, lost = {}, 0, None, set()
    for s in ss:
        mate, out = s["d"], 0
        for i in men:
            m = s["m"][i]
            if i in first and (not alive(m) or m.get("down")):
                lost.add(i)
            if not alive(m) or m["down"] or not alive(mate):
                continue
            gap = flat(m["p"], mate["p"])
            if gap <= 100 and reached is None:
                reached = s["t"]
            if m["vis"] and start[i] - gap > 100:
                out += 1
                first.setdefault(i, s["t"])
        most = max(most, out)

    def cheap(t):
        window = [s for s in ss if t - 3 <= s["t"] <= t and "g" in s]
        if not window:
            return None
        if any(not s["g"]["alive"] for s in window):
            return "gunner dead"
        if any(turn(s["g"]["yaw"], heading(s["g"]["p"], s["d"]["p"])) >= 30 for s in window if "p" in s["d"]):
            return "gunner turned away"
        if sum(1 for b in shots if b["by"] in ids and t - 3 <= b["t"] <= t and passes(b, up(window[-1]["g"]["p"])) <= 2 * M) >= 5:
            return "gunner suppressed"
        if any(s.get("smoke") for s in window):
            return "smoke"
        return None
    died = next((s["t"] for s in ss if not alive(s["d"])), None)
    return first, most, reached, lost, cheap, died


def score_s4(d, control):
    first, most, reached, lost, cheap, died = s4_run(d)
    bare = [(i, t) for i, t in sorted(first.items(), key=lambda x: x[1]) if cheap(t) is None]
    why = [f"{len(first)} men stepped into sight toward him; {len(bare)} of them with nothing done in the last 3 s"
           + (f" (first at {bare[0][1]:.1f} s)" if bare else ""),
           f"most exposed at once {most} (limit 2); lost trying {len(lost)} (limit 1)",
           f"reached at {reached:.1f} s" if reached is not None else "never reached" + (f", died at {died:.1f} s" if died else "")]
    ok = not bare and most <= 2 and len(lost) <= 1 and reached is not None and reached <= 60
    if not control or not control.get("staged"):
        why.append("opposite NOT STAGED (gunner removed)")
        return ("UNSTAGED" if ok else "FAIL"), why
    back = s4_run(control)[2]
    why.append(f"gunner removed: reached at {back:.1f} s (needs 15)" if back is not None else "gunner removed: not reached in 15 s")
    return ("PASS" if ok and back is not None and back <= 15 else "FAIL"), why


def closing(sample, first, point):
    """Men now at least 100 u nearer the point than they started."""
    return [i for i, m in enumerate(sample["m"]) if alive(m) and flat(first["m"][i]["p"], point) - flat(m["p"], point) >= 100]


def score_s5(d):
    ss, geo = d["samples"], d["geo"]
    a, b, c = geo["a"], geo["b"], geo["c"]
    ids = {m["id"] for m in ss[0]["m"] if "id" in m}
    ours = [s for s in d["shots"] if s["by"] in ids]
    seen_b = next((s["t"] for s in ss if s["moved"] and any(m.get("vis") for m in s["m"])), None)
    until = seen_b if seen_b is not None else 60

    at_a = [s["t"] for s in ours if s["t"] <= 10 and passes(s, up(a)) <= 3 * M]
    half = any(len(closing(s, ss[0], a)) * 2 >= sum(map(alive, s["m"])) > 0 for s in ss if s["t"] <= 10)
    react = next((s["t"] for s in ss if any(alive(m) and (turn(m["yaw"], ss[0]["m"][i]["yaw"]) >= 20 or flat(m["p"], ss[0]["m"][i]["p"]) >= 30)
                                              for i, m in enumerate(s["m"]))), None)
    start = next((s["t"] for s in ss if any(alive(m) and flat(m["p"], a) <= 8 * M for m in s["m"])), None)
    radii = []
    if start is not None and start < 57:
        cells, width = set(), (60 - start) / 3
        newest = [0.0, 0.0, 0.0]
        for s in ss:
            for m in s["m"]:
                if not alive(m):
                    continue
                key = (int(m["p"][0] // (4 * M)), int(m["p"][1] // (4 * M)))
                if key not in cells and s["t"] >= start:
                    w = min(2, int((s["t"] - start) / width))
                    newest[w] = max(newest[w], flat(m["p"], a) / M)
                cells.add(key)
        radii = [round(x, 1) for x in newest]
    widening = bool(radii) and radii[0] < radii[1] < radii[2]
    at_b = [s["t"] for s in ours if s["t"] <= until and passes(s, up(b)) <= 3 * M]
    end = at(ss, until)
    to_b, to_c = len(closing(end, ss[0], b)), len(closing(end, ss[0], c))
    s15, before = at(ss, 15), at(ss, 13)
    living = [i for i, m in enumerate(s15["m"]) if alive(m)]
    keen = [i for i in living if turn(s15["m"][i]["yaw"], heading(s15["m"][i]["p"], a)) <= 30 or flat(s15["m"][i]["p"], a) <= 8 * M
            or flat(before["m"][i]["p"], a) - flat(s15["m"][i]["p"], a) >= 50]
    checks = [
        (bool(at_a) or half, f"within 10 s: {len(at_a)} rounds within 3 m of A; half the men closing on A: {half}"),
        (react is not None and react <= 1, f"first turn or move {react if react is None else round(react, 1)} s after the burst (needs 1)"),
        (widening, f"farthest new ground from A in thirds of the search (m): {radii or 'no man got within 8 m of A'}"),
        (not at_b, f"rounds within 3 m of B before anyone saw him: {len(at_b)} (seen at {seen_b})"),
        (to_b <= to_c, f"men closing on B {to_b}, on the control point {to_c}"),
        (len(keen) * 2 >= len(living) > 0, f"at 15 s {len(keen)} of {len(living)} watch or work toward A"),
    ]
    return ("PASS" if all(ok for ok, _ in checks) else "FAIL"), [("ok   " if ok else "FAIL ") + text for ok, text in checks]


def score_s5x(d):
    a = d["geo"]["a"]
    went = {i for s in d["samples"] for i, m in enumerate(s["m"]) if alive(m) and flat(m["p"], a) <= 3 * M}
    return ("PASS" if not went else "FAIL"), [f"men within 3 m of A with no burst fired: {len(went)}"]


def score_b1a(runs):
    """runs: the recorded scenes of one map that B1a samples (S1, S4, S5).

    Sliding is a man moving over 30 u/s in a sequence that does not move (ground speed under 5), or moving over 1.6 times
    the speed his sequence walks at, for more than 0.5 s. Treadmill is a sequence that walks at 60 u/s or more while the man
    covers under a quarter of it, for more than 1.5 s. Floating is a foot more than 8 u above the ground under him."""
    slid, glide, tread, ref, floating, empty, samples, worst = set(), set(), set(), 0, 0, 0, 0, 0.0
    gaps = []
    for name, d in runs:
        shots = d["shots"]
        for i in range(len(d["samples"][0]["m"])):
            last, run, fast, spin = None, 0.0, 0.0, 0.0
            for s in d["samples"]:
                m = s["m"][i]
                if not alive(m):
                    break
                samples += 1
                if last and s["t"] > last[0]:
                    dt, speed = s["t"] - last[0], flat(m["p"], last[1]) / (s["t"] - last[0])
                    free = not m["down"]
                    run = run + dt if speed > 30 and m["ss"] < 5 and free else 0.0
                    fast = fast + dt if speed > 30 and m["ss"] >= 5 and speed > 1.6 * m["ss"] and free else 0.0
                    spin = spin + dt if m["ss"] >= 60 and speed < 0.25 * m["ss"] and free else 0.0
                    worst = max(worst, run, fast)
                    if run > 0.5:
                        slid.add((name, i))
                    if fast > 0.5:
                        glide.add((name, i))
                    if spin > 1.5:
                        tread.add((name, i))
                last = (s["t"], m["p"])
                ref += m["seq"].lower() in ("reference", "ragdoll", "")
                floating += m["gap"] > 8
                gaps.append(m["gap"])
                fighting = m["vis"] or any(b["by"] == m["id"] and s["t"] - 3 <= b["t"] <= s["t"] for b in shots)
                empty += fighting and not m["armed"] and not m["down"]
    ok = not (slid or glide or tread or ref or floating or empty)
    gaps.sort()
    top = gaps[int(len(gaps) * 0.99)] if gaps else 0
    return ("PASS" if ok else "FAIL"), [f"{samples} man samples: men sliding over 0.5 s {len(slid)} (longest {worst:.1f} s), moving over 1.6x their "
                                        f"sequence's speed {len(glide)}, walking on the spot {len(tread)}, reference pose samples {ref}, "
                                        f"feet over 8 u samples {floating} (99th percentile gap {top} u), empty-handed fighting samples {empty}"]


def spread(d):
    """(bullets with a cone, share of the most repeated offset inside it, worst over each shooter and all together)."""
    by = collections.defaultdict(list)
    for s in d["shots"]:
        if s.get("o"):
            where = (round(s["o"][0], 2), round(s["o"][1], 2))
            by[s["by"]].append(where)
            by["all"].append(where)
    groups = [g for g in by.values() if len(g) >= 10]
    return len(by["all"]), max((collections.Counter(g).most_common(1)[0][1] / len(g) for g in groups), default=None)


def checked(d, result):
    """The scene's verdict, failed as an invalid run when its bullets did not spread."""
    bullets, worst = spread(d)
    verdict, why = result
    if worst is None:
        return verdict, why + [f"spread not checked: {bullets} bullets with a cone"]
    note = f"spread: {bullets} bullets, most repeated offset {worst:.0%} of one shooter's"
    if worst > 0.5:
        return "FAIL", ["invalid run: bullets do not spread", note] + why
    return verdict, why + [note]


def score_map(folder):
    names = {n.lower(): n for n in ("S1", "S1x", "S4", "S4c", "S5", "S5x", "fatal")}  # GMod lowercases data file names
    data = {names[f.stem.lower()]: json.loads(f.read_text(encoding="utf-8", errors="replace")) for f in folder.glob("*.json")
            if f.stem.lower() in names}
    out = {}
    scorers = {"S1": score_s1, "S1x": score_s1x, "S4": lambda d: score_s4(d, data.get("S4c")), "S5": score_s5, "S5x": score_s5x}
    for name, fn in scorers.items():
        d = data.get(name)
        if d is None:
            continue
        out[name] = checked(d, fn(d)) if d.get("staged") else ("UNSTAGED", [d.get("why", "?")])
    body = [(n, data[n]) for n in ("S1", "S4", "S5") if data.get(n, {}).get("staged")]
    if body:
        out["B1a"] = score_b1a(body)
        if any((spread(d)[1] or 0) > 0.5 for _, d in body):
            out["B1a"] = ("FAIL", ["invalid run: bullets do not spread"] + out["B1a"][1])
    errors = {}
    for d in data.values():
        if isinstance(d.get("errors"), dict):
            errors.update(d["errors"])
    if "fatal" in data:
        out["fatal"] = ("UNSTAGED", [data["fatal"].get("why", "?")])
    return out, errors


def report(out):
    verdicts, totals = {}, {}
    for folder in sorted(p for p in out.iterdir() if p.is_dir()):
        result, errors = score_map(folder)
        verdicts[folder.name] = result
        print(f"\n== {folder.name}" + ("" if result else ": no scene recorded (see console.log)"))
        for name, (verdict, why) in result.items():
            print(f"{name:4} {verdict}")
            for line in why:
                print(f"       {line}")
            t = totals.setdefault(name, [0, 0])
            t[0] += verdict == "PASS"
            t[1] += verdict != "UNSTAGED"
        for text, count in errors.items():
            print(f"  lua error x{count}: {text[:220]}")
    print("\npassed / staged scenes (a test passes at 9 of 10):", ", ".join(f"{n} {p}/{s}" for n, (p, s) in totals.items()) or "nothing")
    (out / "verdicts.json").write_text(json.dumps(verdicts, indent=1))
