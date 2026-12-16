"""Minds slice 2 verdicts: situations 1, 4, 5 and B1a over seeds and maps (README.md "Minds, slice 2", "Scoring rule").

    python dev/judge/minds2.py --tag base --mind 0                  # today's code
    python dev/judge/minds2.py --tag m1 --mind 1                    # the squad under test (cvar tw_mind)
    python dev/judge/minds2.py --tag m1 --score                     # summarise what is recorded, no server

Rule: each scene runs 5 staged seeds per map, at 1x only (the timescale is invalid for combat), on slot 1. A test passes on a
map at 4 of 5; it passes overall when it passes on every map. The maps are gm_construct, gm_realisticlandscape and one map
drawn at run time from the installed maps nobody built on (the same map for its 5 seeds; another is drawn when a map cannot
stage the scenes). Medians are reported next to every verdict. A scene the map cannot stage does not count as a seed:
another seed is run, up to 8 per map, and fewer than 5 staged is INCONCLUSIVE, never PASS.

The opposites (a squad that only hides, never moves, charges, tracks the shooter at his second spot, or forgets him) are
proved against the scorer itself by situations_score_test.py, which must be green before a verdict here means anything.
"""
import argparse, json, os, pathlib, random, re, secrets, statistics, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run as R  # the judge's picker: maps nobody built on

ROOT = HERE.parent.parent
FIXED = ["gm_construct", "gm_realisticlandscape"]
TESTS = ["S1", "S1x", "S4", "S5", "S5x"]
SEEDS, NEED, CAP = 5, 4, 8
NUMBERS = {
    "S1": {"out of sight %": r"moved out of the gunner's sight \((\d+)%", "arrival spread s": r"first to last arrival ([\d.]+) s",
           "first flank shot s": r"from 45 deg or more off: ([\d.]+) s"},
    "S4": {"men stepped out bare": r"(\d+) of them with nothing done", "most exposed": r"most exposed at once (\d+)",
           "lost trying": r"lost trying (\d+)", "reached s": r"^reached at ([\d.]+) s"},
    "S5": {"first reaction s": r"first turn or move ([\d.]+) s", "rounds on A in 10 s": r"within 10 s: (\d+) rounds",
           "watching A at 15 s": r"at 15 s (\d+) of"},
    "B1a": {"sliding men": r"men sliding over 0.5 s (\d+)", "over 1.6x sequence": r"1\.6x their sequence's speed (\d+)",
            "on the spot": r"walking on the spot (\d+)", "feet over 8 u": r"feet over 8 u samples (\d+)",
            "99th pct gap u": r"99th percentile gap (\d+)"},
}


GROUPS = ["S1,S1x,S4", "S5,S5x"]  # two boots per seed: a server frozen in one group must not hide the other


def one(tag, m, seed, mind, env, trace=False):
    """Runs the scenes of one map and seed (one boot per group); returns their merged verdicts (test -> [verdict, lines]) or {}."""
    merged = {}
    for k, tests in enumerate(GROUPS):
        name = f"{tag}_{m}_{seed}_{k}"
        cmd = [sys.executable, str(HERE / "situations.py"), "--tag", name, "--tests", tests, "--scenes", "1",
               "--max-maps", "1", "--maps", m, "--seed", str(seed)]
        if mind is not None:
            cmd += ["--mind", str(mind)]
        if trace:
            cmd += ["--trace"]
        subprocess.run(cmd, cwd=ROOT, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3600)
        f = HERE / "runs" / name / "verdicts.json"
        got = json.loads(f.read_text()).get(m, {}) if f.exists() else {}
        for t, r in got.items():
            if t == "B1a" and t in merged:
                merged[t] = ["FAIL" if "FAIL" in (merged[t][0], r[0]) else r[0], merged[t][1] + r[1]]
            else:
                merged[t] = r
    return merged


def staged(v):
    return bool(v) and all(t in v and v[t][0] != "UNSTAGED" for t in TESTS)


def numbers(test, verdicts):
    out = {}
    for label, pat in NUMBERS.get(test, {}).items():
        vals = [float(x.group(1)) for v in verdicts for line in v[test][1] if (x := re.search(pat.lstrip(), line.strip()))]
        if vals:
            out[label] = (statistics.median(vals), len(vals))
    return out


def summary(runs, mind):
    """runs: map -> [verdicts of staged seeds]. Returns (text, overall)."""
    lines, overall = [], {}
    for m, vs in runs.items():
        n = len(vs[:SEEDS])
        lines.append(f"\n== {m}: {len(vs)} staged seeds (tw_mind {mind})")
        for t in TESTS + ["B1a"]:
            got = [v for v in vs[:SEEDS] if t in v]
            p = sum(v[t][0] == "PASS" for v in got)
            word = "INCONCLUSIVE" if n < SEEDS else ("PASS" if p >= NEED else "FAIL")
            overall.setdefault(t, []).append(word)
            nums = ", ".join(f"{k} {med:g} (n={c})" for k, (med, c) in numbers(t, got).items())
            lines.append(f"{t:4} {word:12} {p}/{len(got)} seeds pass; medians: {nums or 'none'}")
        bad = sum(1 for v in vs for t in v if v[t][0] == "FAIL" and any("invalid run" in x for x in v[t][1]))
        if bad:
            lines.append(f"     {bad} scenes failed as invalid runs (bullets did not spread)")
    lines.append("\nOverall (a test passes when it passes on every map):")
    for t, words in overall.items():
        lines.append(f"{t:4} " + ("PASS" if all(w == "PASS" for w in words) else "INCONCLUSIVE" if "INCONCLUSIVE" in words and "FAIL" not in words else "FAIL")
                     + f"   per map: {', '.join(words)}")
    return "\n".join(lines), overall


def run_map(a, env, state, m, give_up):
    """Runs seeds of one map until 5 are staged or CAP are tried. give_up: leave after two seeds when none staged."""
    done = state["maps"].setdefault(m, [])
    seed, tries, dead = a.first_seed + len(done), 0, 0
    while len(done) < SEEDS and tries < CAP:
        v = one(a.tag, m, seed, a.mind, env, a.trace)
        tries, seed = tries + 1, seed + 1
        why = HERE / "runs" / f"{a.tag}_{m}_{seed - 1}_0" / m / "why.txt"
        if not v and why.exists():  # the server never recorded a scene: its hang reason is kept
            state.setdefault("hangs", {}).setdefault(m, []).append(why.read_text().strip())
        dead = dead + 1 if not v else 0
        if dead >= 3:  # three boots in a row with nothing recorded is the machine or the build, not the seeds
            print(f"{m}: 3 boots in a row recorded nothing ({state['hangs'].get(m, [])[-3:]}): stopping, INCONCLUSIVE", flush=True)
            break
        print(f"[{a.tag}_{m}_{seed - 1}] " + (" ".join(f"{t}={r[0]}" for t, r in v.items()) or "no scene recorded"), flush=True)
        if staged(v):
            done.append(v)
        elif give_up and tries >= 2 and not done:
            break
        (HERE / "runs" / f"{a.tag}_minds2.json").write_text(json.dumps(state, indent=1))
    return done


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--mind", type=int, help="tw_mind value; left out: the cvar is not touched (today's behaviour)")
    ap.add_argument("--maps", default="", help="replaces the drawn third map (a map the builder knew is not a test of a blind squad)")
    ap.add_argument("--first-seed", type=int, default=1)
    ap.add_argument("--trace", action="store_true", help="set tw_mind_trace and keep every man's order log in the run folders")
    ap.add_argument("--score", action="store_true")
    a = ap.parse_args()
    env = dict(os.environ, TW_SCENE_SLOT="1", TW_BOOT_S="600")
    out = HERE / "runs" / f"{a.tag}_minds2.json"
    state = json.loads(out.read_text()) if out.exists() else {"maps": {}, "drawn": None}
    rng = random.Random(secrets.randbits(31))
    if not a.score:
        for m in FIXED:
            run_map(a, env, state, m, False)
        for _ in range(4):  # the third map: drawn now; another is drawn when this one cannot stage the scenes
            if not state["drawn"]:
                state["drawn"] = a.maps.split(",")[0] if a.maps else R.pick(rng, [], 1)[0]
            print("drawn map", state["drawn"], "tw_mind", a.mind, flush=True)
            if run_map(a, env, state, state["drawn"], not a.maps) or a.maps:
                break
            state["drawn"] = None
    runs = {m: state["maps"][m] for m in FIXED + [state["drawn"]] if state["drawn"] and state["maps"].get(m)}
    text, _ = summary(runs, a.mind)
    for m, reasons in state.get("hangs", {}).items():
        text += f"\n{m}: {len(reasons)} scenes recorded nothing: {'; '.join(reasons[-3:])}"
    print(text)
    (HERE / "runs" / f"{a.tag}_minds2.txt").write_text(text, encoding="utf-8")


if __name__ == "__main__":
    main()
