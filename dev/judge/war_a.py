"""War A: runs the judge's recorder (war_a_probe.lua) on scenes drawn at run time. Builders do not edit dev/judge.

    python dev/judge/war_a.py run --tag w2a --scenes 2 [--duration 420] [--timescale 3] [--no-acf] [--sides 2]
                                  [--noplace] [--maps m1,m2] [--seed N] [--scene-seed N]
    python dev/judge/war_a_score.py dev/judge/runs/w2a [dev/judge/runs/other ...]

Maps are drawn as run.py draws them (never the ones building used) and printed with the seeds, so a failure replays with
--maps, --seed and --scene-seed. Each scene runs on its own clone of the slot named by TW_SCENE_SLOT (default 2); the
player's game is never touched. --no-acf leaves ACF-3 out (a bare install). --noplace makes the probe refuse every
TW.Place.Write, the arm that shows what the old orders do alone. 3x suits economy only (README "Short runs first").
"""
import argparse, json, os, pathlib, random, secrets, shutil, sys, time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run as R  # launch, collect, pick: the judge's recorder
W = R.W
SLOT = int(os.environ.get("TW_SCENE_SLOT", "2"))


def prepare(root, map_name, job, acf):
    try:  # a running server holds its console.log: preparing over it would wipe that run's data
        (root / "garrysmod" / "console.log").unlink(missing_ok=True)
    except PermissionError:
        sys.exit(f"clone {root.name} is in use by another run")
    W.reset_instance(root, "{}", map_name, True, (), acf)
    gm = root / "garrysmod"
    auto = gm / "lua" / "autorun" / "server"
    (auto / "tw_selftest.lua").unlink(missing_ok=True)
    shutil.copyfile(HERE / "war_a_probe.lua", auto / "tw_judge.lua")
    (gm / "lua" / "autorun" / "gluatest.lua").unlink(missing_ok=True)  # test suites stall the server, and are not TW
    (gm / "data" / "tw_judge").mkdir(parents=True, exist_ok=True)
    (gm / "data" / "tw_judge" / "job.txt").write_text(json.dumps(job))
    for dem in gm.glob("*.dem"):
        dem.unlink()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["run"])
    ap.add_argument("--tag", required=True)
    ap.add_argument("--duration", type=int, default=420)
    ap.add_argument("--scenes", type=int, default=2)
    ap.add_argument("--maps", default="")
    ap.add_argument("--sides", type=int, default=2)
    ap.add_argument("--seed", type=int)
    ap.add_argument("--scene-seed", type=int, help="repeat one recorded scene: the seed in its job.txt")
    ap.add_argument("--timescale", type=float, default=1)
    ap.add_argument("--no-acf", action="store_true")
    ap.add_argument("--noplace", action="store_true")
    a = ap.parse_args()
    if a.scenes > 2:
        sys.exit("at most 2 servers at once (War A brief)")
    seed = a.seed if a.seed is not None else secrets.randbits(31)
    rng = random.Random(seed)
    maps = R.pick(rng, [m for m in a.maps.split(",") if m], a.scenes)
    out = HERE / "runs" / a.tag
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True, exist_ok=True)
    scene_seeds = [a.scene_seed or rng.randrange(1, 2**30) for _ in maps]
    (out / "scene.json").write_text(json.dumps({"seed": seed, "maps": maps, "scene_seeds": scene_seeds, "sides": a.sides, "duration": a.duration,
                                                "timescale": a.timescale, "acf": not a.no_acf, "noplace": a.noplace, "owner_playing": R.owner_playing()}, indent=1))
    print("seed", seed, "maps", maps, "scene seeds", scene_seeds, "acf", not a.no_acf, "noplace", a.noplace, flush=True)
    W.wait_for_capacity(len(maps), SLOT)
    runs = []
    try:
        for i, m in enumerate(maps):
            n = SLOT * 4 + i + int(os.environ.get("TW_SCENE_OFFSET", "0"))
            root = W.ensure_instance(n)
            prepare(root, m, {"duration": a.duration, "sides": a.sides, "seed": scene_seeds[i], "timescale": a.timescale, "noplace": a.noplace}, not a.no_acf)
            runs.append({"map": m, "root": root, "p": R.launch(root, m, n, False, a.timescale, False), "t0": time.time(), "live": True})
        while any(r["live"] for r in runs):
            time.sleep(3)
            for r in runs:
                if not r["live"]:
                    continue
                d = r["root"] / "garrysmod" / "data" / "tw_judge"
                beat = d / "progress.txt"
                last = beat.stat().st_mtime if beat.exists() else r["t0"]
                why = None
                if (d / "done.txt").exists():
                    why = "done"
                elif r["p"].poll() is not None:
                    why = f"server exited rc={r['p'].returncode}"
                elif time.time() - last > (int(os.environ.get("TW_STALL_S", "240")) if beat.exists() else int(os.environ.get("TW_BOOT_S", "900"))):
                    why = "no heartbeat (hang)"
                if why:
                    r["live"] = False
                    W.S.kill(r["p"])
                    print(f"[{r['map']}] {why} after {time.time() - r['t0']:.0f} s", flush=True)
    finally:
        for r in runs:
            W.S.kill(r["p"])
        time.sleep(2)
        for r in runs:
            R.collect(r["root"], out / r["map"])
    print("collected in", out)


if __name__ == "__main__":
    sys.exit(main())
