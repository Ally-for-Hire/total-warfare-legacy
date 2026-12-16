"""Runs and scores the judge's staged scenes (README.md "Minds, slice 2"). Builders do not edit dev/judge.

    python dev/judge/situations.py --tag s1 [--scenes 10] [--maps gm_marsh] [--tests S1,S1x,S4,S5,S5x] [--seed N]
    python dev/judge/situations.py --tag s1 --score          # score a recorded run again, no server

Maps are drawn as run.py draws them; each runs situations.lua on its own slot 5 clone (i20..i23, one at a time while a
game client is open). A map that cannot stage a test is replaced by another until --scenes maps staged everything.
Scoring is in situations_score.py. Results: dev/judge/runs/<tag>/<map>/<test>.json and dev/judge/runs/<tag>/verdicts.json. B1a is scored from S1, S4, S5.
"""
import argparse, ctypes, json, os, pathlib, random, secrets, shutil, sys, time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run as R  # launch, prepare, collect, pick: the judge's recorder
from situations_score import report, score_map
W = R.W
SLOT = int(os.environ.get("TW_SCENE_SLOT", "5"))  # these scenes' clones (README "Server slots"), whatever slot run.py is set to
STALL_S = int(os.environ.get("TW_STALL_S", "240"))  # single frames of 89 s happen (mid-war model loads)

TESTS = ["S1", "S1x", "S4", "S5", "S5x"]

def run_maps(maps, tests, rng, out, scale, mind=None, trace=False):
    runs = []
    W.wait_for_capacity(len(maps), SLOT)
    try:
        for i, m in enumerate(maps):
            n = SLOT * 4 + i
            root = W.ensure_instance(n)
            try:  # a running server holds its console.log: preparing over it would wipe that run's data
                (root / "garrysmod" / "console.log").unlink(missing_ok=True)
            except PermissionError:
                sys.exit(f"clone i{n} is in use by another run")
            R.prepare(root, m, {"tests": tests, "seed": rng.randrange(1, 2**30), "mind": mind, "trace": trace})
            lua = root / "garrysmod" / "lua"
            shutil.copyfile(HERE / "situations.lua", lua / "autorun" / "server" / "tw_judge.lua")  # in place of probe.lua
            (lua / "tw_judge").mkdir(exist_ok=True)
            shutil.copyfile(HERE / "situations_ground.lua", lua / "tw_judge" / "situations_ground.lua")
            p = R.launch(root, m, n, False, scale, False)
            ctypes.windll.kernel32.SetPriorityClass(int(p._handle), 0x4000)  # below normal: the owner's game comes first
            print(f"[{m}] started on clone i{n}, pid {p.pid}", flush=True)
            runs.append({"map": m, "root": root, "p": p, "t0": time.time(), "live": True})
        while any(r["live"] for r in runs):
            time.sleep(3)
            for r in (r for r in runs if r["live"]):
                data = r["root"] / "garrysmod" / "data" / "tw_judge"
                beat = data / "progress.txt"
                why = None
                if (data / "done.txt").exists():
                    why = (data / "done.txt").read_text()
                elif r["p"].poll() is not None:
                    why = f"server exited rc={r['p'].returncode}"
                elif time.time() - (beat.stat().st_mtime if beat.exists() else r["t0"]) > (STALL_S if beat.exists() else 900):
                    why = "no heartbeat (hang)"
                elif time.time() - r["t0"] > 1800:
                    why = "over 30 minutes"
                if why:
                    r["live"] = False
                    r["why"] = why
                    W.S.kill(r["p"])
                    print(f"[{r['map']}] {why} after {time.time() - r['t0']:.0f} s", flush=True)
    finally:
        for r in runs:
            W.S.kill(r["p"])  # only the PIDs started here
        time.sleep(2)
        for r in runs:
            R.collect(r["root"], out / r["map"])
            (out / r["map"] / "why.txt").write_text(f"{r.get('why', 'scene did not finish')} after {time.time() - r['t0']:.0f} s\n", encoding="utf-8")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--scenes", type=int, default=10, help="maps that must stage every test asked for")
    ap.add_argument("--max-maps", type=int, default=30)
    ap.add_argument("--maps", default="", help="maps that must be in")
    ap.add_argument("--tests", default=",".join(TESTS))
    ap.add_argument("--seed", type=int)
    ap.add_argument("--timescale", type=float, default=1, help="host_timescale: scenes run faster than the clock")
    ap.add_argument("--mind", type=int, help="value for the cvar tw_mind (squads on the algorithm); left out: the cvar is not touched")
    ap.add_argument("--trace", action="store_true", help="set the cvar tw_mind_trace and save every man's movement-order log")
    ap.add_argument("--score", action="store_true", help="only score the recorded run")
    a = ap.parse_args()
    out = HERE / "runs" / a.tag
    if a.score:
        return report(out)
    tests = [t for t in a.tests.split(",") if t in TESTS]
    seed = a.seed if a.seed is not None else secrets.randbits(31)
    rng = random.Random(seed)
    fixed = [m for m in a.maps.split(",") if m]
    order = R.pick(rng, fixed, max(a.max_maps, len(fixed)))
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    print("seed", seed, "tests", tests, flush=True)
    staged, used = 0, []
    while staged < a.scenes and order:
        width = 1 if R.owner_playing() else min(W.MAX_PARALLEL, a.scenes - staged)
        batch, order = order[:width], order[width:]
        run_maps(batch, tests, rng, out, a.timescale, a.mind, a.trace)
        used += batch
        for m in batch:
            result, _ = score_map(out / m)
            staged += all(t in result and result[t][0] != "UNSTAGED" for t in tests)
        (out / "scene.json").write_text(json.dumps({"seed": seed, "maps": used, "tests": tests, "timescale": a.timescale, "mind": a.mind, "owner_playing": R.owner_playing()}, indent=1))
    report(out)


if __name__ == "__main__":
    sys.exit(main())
