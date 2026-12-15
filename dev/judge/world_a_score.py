"""World A scoring (WORLD-STOP, WORLD-OBJECT): reads what world_a_probe.lua recorded and writes verdicts. Numbers marked
*proposed* in dev/judge/world_a.md are the owner's. Builders do not edit dev/judge.

    python dev/judge/world_a_score.py dev/judge/runs/<tag>              # same as world_a_run.py --tag <tag> --score
    python dev/judge/world_a_score.py --blind lua/tw/sv_matter.lua      # text scan only
    python dev/judge/world_a_score.py --selftest                        # the scan finds planted text and ignores comments
"""
import json, math, pathlib, re, sys

# proposed numbers (the owner's to change)
BAND = 0.25          # |module - engine| for one line
BAND_SHARE = 0.80    # share of lines inside the band
SKILL = 0.20         # Brier at least this much better than the best of "solid = stops" and "the overall mean"
MIN_DISC = 15        # lines where "solid = stops" is wrong by 0.5 or more, needed before calibration can be judged
GONE_DROP = 0.30     # engine: the prop stops this much more than nothing
GONE_MOD = 0.10      # module must show at least this drop
SAME = 0.10          # engine: prop changes this little
SAME_MOD = 0.20      # module may move this much
THIN_RATIO = 2.0     # thick at least this many times thin, same surface
THIN_GAP = 0.05      # module: thin gets through at least this much more
THIN_ENGINE = 0.10   # the pair counts as 'must differ' when the engine itself lets the thin one through this much more
MIN_GROUP = 5
EXPL_RECALL, EXPL_FP, LOOK_FP = 0.90, 0.10, 0.20
RADIUS_LO, RADIUS_HI = 0.75, 1.25  # module radius within [lo * measured, hi * the next ring with no damage]
MASS_BAND, AGREE = 0.25, 0.90
MOVE_MPS = 1.0       # moves at least this fast (m/s) after the standard 300 kg m/s shove
U_PER_M = 39.37


def load(d):
    f = pathlib.Path(d) / "world_a.json"
    return json.loads(f.read_text(encoding="utf-8")) if f.exists() else None


def share(items, ok):
    return sum(1 for x in items if ok(x)) / len(items) if items else 0.0


# WORLD-STOP ------------------------------------------------------------------------------------------------------------------
def line_rows(d):
    rows = []
    for ln in d.get("lines", []):
        for r in ln.get("res", []):
            w = d["weapons"][r["w"] - 1]
            rows.append({"kind": w["kind"], "module": r.get("module"), "truth": r["truth"], "first": r["first"], "base": 0.0 if ln["solid"] else 1.0, "solid": ln["solid"]})
    return rows


def stop_calibrated(d, missing):
    out = {}
    rows = line_rows(d)
    for kind in ("bullet", "acf"):
        rs = [r for r in rows if r["kind"] == kind]
        if not rs:
            continue
        disc = sum(1 for r in rs if abs(r["truth"] - r["base"]) >= 0.5)
        info = f"{len(rs)} (line, weapon) pairs, {sum(1 for r in rs if r['solid'])} with a solid on the line, {disc} where solid=stops is wrong by 0.5+"
        if missing:
            out[f"STOP-calibrated/{kind}"] = ("MISSING", info)
            continue
        ans = [r for r in rs if r["module"] is not None]
        if len(ans) < 0.95 * len(rs):
            out[f"STOP-calibrated/{kind}"] = ("FAIL", f"module answered {len(ans)} of {len(rs)} lines; {info}")
            continue
        mean = sum(r["truth"] for r in ans) / len(ans)
        brier = lambda f: sum((f(r) - r["truth"]) ** 2 for r in ans) / len(ans)
        bm, bb, bn = brier(lambda r: r["module"]), brier(lambda r: r["base"]), brier(lambda r: mean)
        inside = share(ans, lambda r: abs(r["module"] - r["truth"]) <= BAND)
        skill = 1 - bm / max(min(bb, bn), 1e-9)
        text = f"{info}; inside the band {inside:.0%}; Brier module {bm:.3f}, solid=stops {bb:.3f}, mean {bn:.3f}, skill {skill:.0%}"
        if disc < MIN_DISC:
            out[f"STOP-calibrated/{kind}"] = ("INSUFFICIENT", f"only {disc} lines where solid=stops is wrong (need {MIN_DISC}); {text}")
        else:
            out[f"STOP-calibrated/{kind}"] = ("PASS" if inside >= BAND_SHARE and skill >= SKILL else "FAIL", text)
    return out


def scene_rows(d):
    rows = []
    for i, sc in enumerate(d.get("scenes", [])):
        for r in sc.get("res", []):
            rows.append(dict(r, scene=i, thick=sc["thick"], surf=(sc.get("front") or {}).get("surf"), model=sc["model"]))
    return rows


def stop_fact(d, missing):
    rows = scene_rows(d)
    drop = [r for r in rows if r["truth_without"] - r["truth_with"] >= GONE_DROP]
    same = [r for r in rows if abs(r["truth_without"] - r["truth_with"]) < SAME]
    info = f"{len(rows)} scene weapons, engine says the prop stops it in {len(drop)} and changes nothing in {len(same)}"
    if missing:
        return {"STOP-fact-away": ("MISSING", info)}
    if len(drop) < MIN_GROUP or len(same) < MIN_GROUP:
        return {"STOP-fact-away": ("INSUFFICIENT", info)}
    dv = lambda r: None if r.get("with") is None or r.get("without") is None else r["without"] - r["with"]
    a = share(drop, lambda r: dv(r) is not None and dv(r) >= GONE_MOD)
    b = share(same, lambda r: dv(r) is not None and abs(dv(r)) <= SAME_MOD)
    return {"STOP-fact-away": ("PASS" if a >= 0.9 and b >= 0.8 else "FAIL", f"{info}; module shows the drop {a:.0%} (need 90%), stays put {b:.0%} (need 80%)")}


def stop_thin_thick(d, missing):
    rows = [r for r in scene_rows(d) if r["surf"]]
    pairs = []
    for i, x in enumerate(rows):
        for y in rows[i + 1:]:
            if x["w"] == y["w"] and x["surf"] == y["surf"] and x["scene"] != y["scene"]:
                thin, thick = (x, y) if x["thick"] < y["thick"] else (y, x)
                if thin["thick"] > 0 and thick["thick"] / thin["thick"] >= THIN_RATIO:
                    pairs.append((thin, thick))
    differ = [p for p in pairs if p[0]["truth_with"] - p[1]["truth_with"] >= THIN_ENGINE]
    info = f"{len(pairs)} pairs of one weapon through the same surface, one at least {THIN_RATIO:g}x thicker; the engine lets the thin one through {THIN_ENGINE:g}+ more in {len(differ)}"
    if missing:
        return {"STOP-thin-thick": ("MISSING", info)}
    if len(differ) < MIN_GROUP:
        return {"STOP-thin-thick": ("INSUFFICIENT", info)}
    got = [(a.get("with"), b.get("with")) for a, b in differ if a.get("with") is not None and b.get("with") is not None]
    every = [(a.get("with"), b.get("with")) for a, b in pairs if a.get("with") is not None and b.get("with") is not None]
    good = share(got, lambda p: p[0] - p[1] >= THIN_GAP)
    rev = share(every, lambda p: p[0] - p[1] < -0.02)
    return {"STOP-thin-thick": ("PASS" if good >= 0.7 and rev <= 0.1 else "FAIL", f"{info}; module has thin ahead by {THIN_GAP:g}+ in {good:.0%} of those (need 70%), reversed in {rev:.0%} of all pairs (max 10%)")}


# WORLD-OBJECT ----------------------------------------------------------------------------------------------------------------
def blast_truth(o):
    b = o.get("blast") or {}
    ws = [w for w in b.get("w", []) if w.get("los")]
    hit = [w for w in ws if w["blast"] > 0]
    if not b.get("destroyed") or not hit:
        return False, 0, 0
    lo = max(w["r"] for w in hit)
    miss = [w["r"] for w in ws if w["blast"] == 0 and w["r"] > lo]
    return True, lo, (min(miss) if miss else lo * 1.25)


def objects(d, missing):
    objs = d.get("objects", [])
    out = {}
    pos = [(o, blast_truth(o)) for o in objs]
    expl = [(o, t) for o, t in pos if t[0]]
    nonx = [(o, t) for o, t in pos if not t[0] and o.get("blast")]
    look = [(o, t) for o, t in nonx if o.get("hint")]
    info = f"{len(objs)} objects, {len(expl)} really exploded (engine), {len(nonx)} did not, {len(look)} of those are barrel/tank look-alikes"
    mv = lambda o: bool(o.get("motion") and o.get("moveable") and o.get("speed", 0) >= MOVE_MPS * U_PER_M)
    movers = sum(1 for o in objs if mv(o))
    still = len(objs) - movers
    fire = [o for o in objs if "fire_late" in o]
    if missing:
        for k in ("explosive", "radius", "mass", "movable"):
            out[f"OBJ-{k}"] = ("MISSING", info if k in ("explosive", "radius") else f"{len(objs)} objects, {movers} movable and {still} not by the standard shove")
        out["OBJ-burns"] = ("MISSING", f"{len(fire)} objects ignited, {sum(1 for o in fire if o['fire_late'] or o['fire_destroyed'])} still burning or burnt up after 3 s")
        return out
    ask = [(o, t) for o, t in pos if o.get("module")]
    if len(expl) < 3 or len(nonx) < 10:
        out["OBJ-explosive"] = ("INSUFFICIENT", info)
        out["OBJ-radius"] = ("INSUFFICIENT", info)
    else:
        rec = share([x for x in expl], lambda x: bool((x[0].get("module") or {}).get("Explosive")))
        fp = share(nonx, lambda x: bool((x[0].get("module") or {}).get("Explosive")))
        lfp = share(look, lambda x: bool((x[0].get("module") or {}).get("Explosive"))) if look else 0.0
        ok = rec >= EXPL_RECALL and fp <= EXPL_FP and lfp <= LOOK_FP
        out["OBJ-explosive"] = ("PASS" if ok else "FAIL", f"{info}; recall {rec:.0%} (need {EXPL_RECALL:.0%}), false rate {fp:.0%} (max {EXPL_FP:.0%}), look-alikes rated explosive {lfp:.0%} (max {LOOK_FP:.0%})")
        inside = share(expl, lambda x: isinstance((x[0].get("module") or {}).get("Radius"), (int, float)) and RADIUS_LO * x[1][1] <= x[0]["module"]["Radius"] <= RADIUS_HI * x[1][2])
        out["OBJ-radius"] = ("PASS" if inside >= 0.8 else "FAIL", f"{len(expl)} exploders, radius inside [{RADIUS_LO:g} x last hit, {RADIUS_HI:g} x first miss] for {inside:.0%} (need 80%)")
    withm = [o for o in objs if o.get("mass")]
    mass = share(withm, lambda o: isinstance((o.get("module") or {}).get("Mass"), (int, float)) and abs(o["module"]["Mass"] - o["mass"]) <= MASS_BAND * o["mass"])
    out["OBJ-mass"] = ("PASS" if mass >= 0.8 else "FAIL", f"{len(withm)} objects, mass within {MASS_BAND:.0%} for {mass:.0%} (need 80%)")
    if movers < 3 or still < 3:
        out["OBJ-movable"] = ("INSUFFICIENT", f"{movers} movable and {still} not by the standard shove (need 3 each)")
    else:
        agree = share(objs, lambda o: (o.get("module") or {}).get("Movable") is mv(o))
        out["OBJ-movable"] = ("PASS" if agree >= AGREE else "FAIL", f"{movers} movable, {still} not; agreement {agree:.0%} (need {AGREE:.0%})")
    if fire:
        burns = lambda o: bool(o["fire_late"] or o["fire_destroyed"])
        agree = share(fire, lambda o: (o.get("module") or {}).get("Burns") is burns(o))
        every = all(burns(o) for o in fire)
        out["OBJ-burns"] = ("INFO", f"{len(fire)} ignited, {sum(1 for o in fire if burns(o))} kept burning or burnt up" + (" (the engine burns every prop it is told to: this cannot separate them)" if every else "") + f"; module agrees on {agree:.0%} (not a gate)")
    return out


# Blind to the test -------------------------------------------------------------------------------------------------------------
def strip_comments(src):
    """Lua source with comments removed, strings kept."""
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            out.append(src[i:j + 1])
            i = j + 1
        elif src.startswith("--", i):
            m = re.match(r"--\[(=*)\[", src[i:])
            if m:
                end = src.find("]" + m.group(1) + "]", i)
                i = n if end < 0 else end + len(m.group(1)) + 2
            else:
                j = src.find("\n", i)
                i = n if j < 0 else j
        elif src.startswith("[[", i) or re.match(r"\[=+\[", src[i:i + 8] or ""):
            m = re.match(r"\[(=*)\[", src[i:])
            end = src.find("]" + m.group(1) + "]", i)
            end = n if end < 0 else end + len(m.group(1)) + 2
            out.append(src[i:end])
            i = end
        else:
            out.append(c)
            i += 1
    return "".join(out)


def map_names():
    names = {"gm_construct", "gm_flatgrass", "gm_marsh", "gm_bigcity", "gm_city25", "rp_downtown_v4c", "rp_downtown_tits_v2", "rp_evocity_v2d", "ttt_minecraft_b5"}
    try:
        names |= set(json.loads(pathlib.Path(r"C:/Users/owner/Dev/gmodds/mapcache/map_index.json").read_text(encoding="utf-8")))
    except (OSError, ValueError):
        pass
    return names


BLIND = [
    ("map name", re.compile(r"\b(?:gm|rp|ttt|cs|de|dm|zs|zm|ph|bhop|surf|mg|awm|emp|cmdr|freespace|d[123])_[a-z0-9][a-z0-9_]*", re.I)),
    ("model path", re.compile(r"models/|\.mdl\b", re.I)),
    ("test flag", re.compile(r"judge|swarm|selftest|TW_SCENE|TW_JUDGE|GLuaTest|world_a|IsTest|TestMode|dev/judge", re.I)),
    ("map read", re.compile(r"game\.GetMap\s*\(")),
]
WARN = re.compile(r"[\"'][^\"'\n]*(oildrum|gascan|propane|barrel|jerrycan|explosive_|fuel_?drum)[^\"'\n]*[\"']", re.I)


def blind_scan(src, names=None):
    """(failures, warnings): each (what, line number, text). Comments are ignored; strings and identifiers are not."""
    code = strip_comments(src)
    names = names or map_names()
    bad, warn = [], []
    for ln, line in enumerate(code.splitlines(), 1):
        for what, rx in BLIND:
            m = rx.search(line)
            if m:
                bad.append((what, ln, m.group(0)))
        for w in re.findall(r"[A-Za-z0-9_]+", line):
            if w in names:
                bad.append(("map name", ln, w))
        m = WARN.search(line)
        if m:
            warn.append(("name-list smell", ln, m.group(0)))
    return bad, warn


def selftest():
    planted = {"map name": 'local m = "gm_construct"', "model path": 'local p = "models/props_c17/oildrum001.mdl"', "test flag": "if TW.JudgeMode then end -- x\nlocal j = judge_on",
               "map read": "local n = game.GetMap()"}
    ok = True
    for what, text in planted.items():
        bad, _ = blind_scan(text, {"gm_construct"})
        found = any(b[0] == what for b in bad)
        print(("PASS" if found else "FAIL"), "scan finds planted", what)
        ok &= found
    bad, warn = blind_scan("-- gm_construct models/x.mdl judge game.GetMap()\n--[[ swarm\nrp_downtown ]]\nlocal x = 1", {"gm_construct"})
    print("PASS" if not bad and not warn else "FAIL", "scan ignores the same words in comments")
    ok &= not bad and not warn
    _, warn = blind_scan('local k = "oildrum"')
    print("PASS" if warn else "FAIL", "scan warns on a model-name hint in a string")
    ok &= bool(warn)
    return 0 if ok else 1


def blind(path):
    p = pathlib.Path(path)
    if not p.exists():
        return {"BLIND": ("MISSING", f"{p} does not exist")}
    bad, warn = blind_scan(p.read_text(encoding="utf-8", errors="replace"))
    text = "; ".join(f"{w} line {ln}: {t}" for w, ln, t in bad[:6]) or "clean"
    if warn:
        text += f" | WARN {len(warn)}: " + "; ".join(f"line {ln}: {t}" for _, ln, t in warn[:3])
    return {"BLIND": ("FAIL" if bad else "PASS", text)}


# Report ------------------------------------------------------------------------------------------------------------------------
def score_run(d):
    data = load(d)
    if not data:
        return {"run": ("UNSTAGED", f"no world_a.json in {d}")}
    missing = str(data.get("adapter", "")).startswith("MISSING")
    out = {"adapter": ("MISSING" if missing else "OK", str(data.get("adapter")))}
    if not data.get("final"):
        out["run"] = ("UNFINISHED", "the probe did not finish; scored on what it wrote")
    out.update(stop_calibrated(data, missing))
    out.update(stop_fact(data, missing))
    out.update(stop_thin_thick(data, missing))
    out.update(objects(data, missing))
    if data.get("errors"):
        out["probe-errors"] = ("INFO", f"{len(data['errors'])} distinct Lua errors: " + " | ".join(list(data["errors"])[:3])[:400])
    return out


def report(root):
    root = pathlib.Path(root)
    runs = sorted(p for p in root.iterdir() if p.is_dir() and (p / "world_a.json").exists()) if root.exists() else []
    allv = {}
    for r in runs:
        data = load(r)
        print(f"== {r.name}: map {data.get('map')}, seed {data.get('seed')}, ACF {'on' if data.get('acf') else 'off'}, pool {data.get('pool')}, "
              f"lines {len(data.get('lines', []))}, scenes {len(data.get('scenes', []))}, objects {len(data.get('objects', []))}")
        for w in data.get("weapons", []):
            print("   weapon", {k: (round(v, 2) if isinstance(v, float) else v) for k, v in w.items()})
        for n in data.get("notes", []):
            print("   note:", n)
        v = score_run(r)
        allv[r.name] = v
        for k, (s, t) in v.items():
            print(f"  {s:12} {k}: {t}")
    (root / "verdicts.json").write_text(json.dumps(allv, indent=1)) if root.exists() else None
    if not runs:
        print("no recorded runs in", root)
    return 0


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["--selftest"]:
        sys.exit(selftest())
    if args[:1] == ["--blind"]:
        for k, (s, t) in blind(args[1]).items():
            print(f"{s:12} {k}: {t}")
        sys.exit(0)
    sys.exit(report(args[0]))
