"""World A runner (WORLD-STOP, WORLD-OBJECT): collects engine truth on maps and asks the module (dev/judge/world_a.md).

    python dev/judge/world_a_run.py --tag wa1 [--maps gm_construct,gm_flatgrass] [--unseen 1] [--acf both|on|off] [--seed N]
    python dev/judge/world_a_run.py --tag wa1 --score          # score a recorded tag again, no server

One server at a time on slot 4 (TW_SCENE_SLOT, clones i16..i19; the first is used). Maps: --maps, then --unseen maps drawn
as run.py draws them (not ones building used). Each (map, acf mode) is one run; ACF off leaves ACF-3 out of the clone (a
bare install). Results: dev/judge/runs/<tag>/<map>-<acf|bare>/world_a.json and verdicts in world_a_score.py's report.
"""
import argparse, ctypes, json, os, pathlib, random, secrets, shutil, sys, time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run as R  # launch, collect, pick: the judge's recorder
W = R.W
SLOT = int(os.environ.get("TW_SCENE_SLOT", "4"))
STALL_S = int(os.environ.get("TW_STALL_S", "240"))
FILES = ["world_a_truth.lua", "world_a_adapter.lua"]


def prepare(root, map_name, job, acf):
    try:  # a running server holds its console.log: preparing over it would wipe that run's data
        (root / "garrysmod" / "console.log").unlink(missing_ok=True)
    except PermissionError:
        sys.exit(f"clone {root.name} is in use by another run")
    W.reset_instance(root, "{}", map_name, sweps=False, acf=acf)
    gm = root / "garrysmod"
    auto = gm / "lua" / "autorun" / "server"
    (auto / "tw_selftest.lua").unlink(missing_ok=True)  # the builders' probe stays out
    (auto / "tw_judge.lua").unlink(missing_ok=True)
    shutil.copyfile(HERE / "world_a_probe.lua", auto / "tw_judge_world_a.lua")
    (gm / "lua" / "tw_judge").mkdir(exist_ok=True)
    for f in FILES:
        shutil.copyfile(HERE / f, gm / "lua" / "tw_judge" / f)
    (gm / "lua" / "autorun" / "gluatest.lua").unlink(missing_ok=True)
    (gm / "data" / "tw_judge").mkdir(parents=True, exist_ok=True)
    (gm / "data" / "tw_judge" / "job.txt").write_text(json.dumps(job))
    for dem in gm.glob("*.dem"):
        dem.unlink()


def run_one(map_name, acf, job, out):
    W.wait_for_capacity(1, SLOT)
    n = SLOT * 4 + int(os.environ.get("TW_SCENE_OFFSET", "0"))
    root = W.ensure_instance(n)
    prepare(root, map_name, dict(job, acf=acf), acf)
    p = R.launch(root, map_name, n, False, 1, False)
    ctypes.windll.kernel32.SetPriorityClass(int(p._handle), 0x4000)  # below normal
    print(f"[{map_name} {'acf' if acf else 'bare'}] started on clone i{n}, pid {p.pid}", flush=True)
    t0, why = time.time(), None
    data = root / "garrysmod" / "data" / "tw_judge"
    try:
        while why is None:
            time.sleep(3)
            beat = data / "progress.txt"
            if (data / "done.txt").exists():
                why = (data / "done.txt").read_text()
            elif p.poll() is not None:
                why = f"server exited rc={p.returncode}"
            elif time.time() - (beat.stat().st_mtime if beat.exists() else t0) > (STALL_S if beat.exists() else 900):
                why = "no heartbeat (hang)"
            elif time.time() - t0 > 1500:
                why = "over 25 minutes"
    finally:
        W.S.kill(p)  # only the PID started here
        time.sleep(2)
        R.collect(root, out)
    print(f"[{map_name} {'acf' if acf else 'bare'}] {why} after {time.time() - t0:.0f} s", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--maps", default="")
    ap.add_argument("--unseen", type=int, default=0, help="maps drawn from the installed ones building has not used")
    ap.add_argument("--acf", default="both", choices=["both", "on", "off"])
    ap.add_argument("--seed", type=int)
    ap.add_argument("--lines", type=int, default=60)
    ap.add_argument("--scenes", type=int, default=24)
    ap.add_argument("--hinted", type=int, default=14)
    ap.add_argument("--random", type=int, default=18)
    ap.add_argument("--mapped", type=int, default=10)
    ap.add_argument("--phases", default="lso", help="l lines, s prop scenes, o objects")
    ap.add_argument("--score", action="store_true")
    a = ap.parse_args()
    out = HERE / "runs" / a.tag
    if a.score:
        import world_a_score
        return world_a_score.report(out)
    seed = a.seed if a.seed is not None else secrets.randbits(31)
    rng = random.Random(seed)
    fixed = [m for m in a.maps.split(",") if m]
    maps = fixed + [m for m in R.pick(rng, [], a.unseen) if m not in fixed]
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    print("seed", seed, "maps", maps, flush=True)
    (out / "scene.json").write_text(json.dumps({"seed": seed, "maps": maps, "acf": a.acf}, indent=1))
    job = {"seed": seed, "lines": a.lines, "scenes": a.scenes, "hinted": a.hinted, "random": a.random, "mapped": a.mapped, "phases": a.phases}
    for m in maps:
        for acf in ({"both": [False, True], "on": [True], "off": [False]})[a.acf]:
            run_one(m, acf, dict(job, seed=rng.randrange(1, 2**30)), out / f"{m}-{'acf' if acf else 'bare'}")
    import world_a_score
    return world_a_score.report(out)


if __name__ == "__main__":
    sys.exit(main())
