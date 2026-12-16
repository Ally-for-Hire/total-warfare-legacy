"""Runs the judge's works recording (dev/judge/build_b.md, F3). Builders do not edit dev/judge.

    TW_SCENE_SLOT=7 TW_BOOT_S=600 python dev/judge/build_b_run.py --tag f3 [--scenes 2] [--secs 900] [--maps m1,m2] [--seed N] [--timescale 1]
    python dev/judge/build_b_run.py --tag f3 --score        # score a recorded run again, no server

Maps are drawn as run.py draws them (never the ones building used). Each runs a real war on its own clone of the slot (at most two
servers at once) while build_b_probe.lua records; scoring is build_b_score.py. A map whose war cannot start or whose probe never
finishes is replaced by another until --scenes maps staged. The seed is printed; give it back with --seed to replay.
"""
import argparse, json, os, pathlib, random, secrets, shutil, sys, time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run as R
import build_b_score as S
W = R.W
STALL_S = int(os.environ.get("TW_STALL_S", "240"))
BOOT_S = int(os.environ.get("TW_BOOT_S", "900"))


def prepare(root, map_name, job):
    try:  # a running server holds its console.log: preparing over it would wipe that run's data
        (root / "garrysmod" / "console.log").unlink(missing_ok=True)
    except PermissionError:
        sys.exit(f"clone {root.name} is in use by another run")
    W.reset_instance(root, "{}", map_name)
    gm = root / "garrysmod"
    auto = gm / "lua" / "autorun" / "server"
    (auto / "tw_selftest.lua").unlink(missing_ok=True)
    shutil.copyfile(HERE / "build_b_probe.lua", auto / "tw_judge.lua")
    (gm / "lua" / "tw_judge").mkdir(exist_ok=True)
    shutil.copyfile(HERE / "situations_ground.lua", gm / "lua" / "tw_judge" / "situations_ground.lua")
    (gm / "lua" / "autorun" / "gluatest.lua").unlink(missing_ok=True)
    (gm / "data" / "tw_judge").mkdir(parents=True, exist_ok=True)
    for f in (gm / "data" / "tw_judge").glob("*"):
        f.unlink()
    (gm / "data" / "tw_judge" / "job.txt").write_text(json.dumps(job))
    for dem in gm.glob("*.dem"):
        dem.unlink()


def run_maps(maps, slot, job, rng, out, scale):
    runs = []
    W.wait_for_capacity(len(maps), slot)
    try:
        taken = set()
        for m in maps:
            for k in range(4):  # the slot's four clones
                n = slot * 4 + k
                if n in taken:
                    continue
                root = W.ensure_instance(n)
                try:
                    (root / "garrysmod" / "console.log").unlink(missing_ok=True)
                except PermissionError:
                    continue
                taken.add(n)
                break
            else:
                sys.exit(f"all four clones of slot {slot} are in use by other runs")
            prepare(root, m, {**job, "seed": rng.randrange(1, 2**30)})
            p = R.launch(root, m, n, False, scale, False)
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
                elif time.time() - (beat.stat().st_mtime if beat.exists() else r["t0"]) > (STALL_S if beat.exists() else BOOT_S):
                    why = "no heartbeat (hang)"
                if why:
                    r["live"] = False
                    W.S.kill(r["p"])  # only the PIDs started here
                    print(f"[{r['map']}] {why} after {time.time() - r['t0']:.0f} s", flush=True)
    finally:
        for r in runs:
            W.S.kill(r["p"])
        time.sleep(2)
        for r in runs:
            R.collect(r["root"], out / r["map"])


def staged(path):
    res, _ = S.score_map(path)
    return "F3" not in res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--scenes", type=int, default=2, help="maps that must stage (the plan asks for 10)")
    ap.add_argument("--max-maps", type=int, default=8)
    ap.add_argument("--maps", default="", help="maps that must be in")
    ap.add_argument("--secs", type=int, default=900, help="game seconds of war *proposed*")
    ap.add_argument("--slot", type=int, default=int(os.environ.get("TW_SCENE_SLOT", "7")))
    ap.add_argument("--width", type=int, default=2, help="servers at once (at most 2)")
    ap.add_argument("--sides", type=int, default=2)
    ap.add_argument("--seed", type=int)
    ap.add_argument("--timescale", type=float, default=1)
    ap.add_argument("--repro", action="store_true", help="door reproduction instead of the F3 measurement")
    ap.add_argument("--score", action="store_true")
    a = ap.parse_args()
    out = HERE / "runs" / a.tag
    if a.score:
        return S.report(out)
    seed = a.seed if a.seed is not None else secrets.randbits(31)
    rng = random.Random(seed)
    fixed = [m for m in a.maps.split(",") if m]
    order = R.pick(rng, fixed, max(a.max_maps, len(fixed)))
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    print("seed", seed, "secs", a.secs, "slot", a.slot, "maps", order, flush=True)
    done, used = 0, []
    job = {"duration": a.secs, "sides": a.sides, "repro": a.repro}
    while done < a.scenes and order:
        width = 1 if R.owner_playing() else min(a.width, 2, a.scenes - done)
        batch, order = order[:width], order[width:]
        run_maps(batch, a.slot, job, rng, out, a.timescale)
        used += batch
        done += sum(staged(out / m) for m in batch)
        (out / "scene.json").write_text(json.dumps({"seed": seed, "maps": used, "secs": a.secs, "slot": a.slot, "timescale": a.timescale, "owner_playing": R.owner_playing()}, indent=1))
    S.report(out)


if __name__ == "__main__":
    sys.exit(main())
