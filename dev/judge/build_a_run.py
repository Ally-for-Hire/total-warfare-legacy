"""Runs the judge's fort-building scenes (dev/judge/build_a.md, F2). Builders do not edit dev/judge.

    TW_SCENE_SLOT=3 python dev/judge/build_a_run.py --tag f2a [--scenes 2] [--secs 240] [--maps m1,m2] [--seed N] [--timescale 1]
    python dev/judge/build_a_run.py --tag f2a --score        # score a recorded run again, no server

Maps are drawn as run.py draws them (never the ones building used) and at most two servers run at once, on the slot's clones
(slot 3 = i12..i15). A map that cannot stage the scenes is replaced by another until --scenes maps staged them. Each map runs
three parts one after another on one server: main (a bot player stands near), unwatched (no player) and interrupt (the judge shoots
the carrier, then every man of the side). The seed is printed; give it back with --seed to replay. Scoring: build_a_score.py.
"""
import argparse, ctypes, json, os, pathlib, random, secrets, shutil, sys, time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run as R
import build_a_score as S
W = R.W
STALL_S = int(os.environ.get("TW_STALL_S", "240"))


def run_maps(maps, slot, job, rng, out, scale):
    runs = []
    W.wait_for_capacity(len(maps), slot)
    try:
        taken = set()
        for m in maps:
            for k in range(4):  # the slot's four clones: another builder may hold one, so take the first whose log is free
                n = slot * 4 + k
                if n in taken:
                    continue
                root = W.ensure_instance(n)
                try:  # a running server holds its console.log: preparing over it would wipe that run's data
                    (root / "garrysmod" / "console.log").unlink(missing_ok=True)
                except PermissionError:
                    continue
                taken.add(n)
                break
            else:
                sys.exit(f"all four clones of slot {slot} are in use by other runs")
            R.prepare(root, m, {**job, "seed": rng.randrange(1, 2**30)})
            lua = root / "garrysmod" / "lua"
            shutil.copyfile(HERE / "build_a_scene.lua", lua / "autorun" / "server" / "tw_judge.lua")  # in place of probe.lua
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
                elif time.time() - r["t0"] > 3600:
                    why = "over 60 minutes"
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
    return "F2" not in res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--scenes", type=int, default=2, help="maps that must stage all three parts (the plan asks for 10)")
    ap.add_argument("--max-maps", type=int, default=12)
    ap.add_argument("--maps", default="", help="maps that must be in")
    ap.add_argument("--secs", type=int, default=240, help="game seconds per part *proposed*")
    ap.add_argument("--slot", type=int, default=int(os.environ.get("TW_SCENE_SLOT", "3")))
    ap.add_argument("--width", type=int, default=2, help="servers at once (the machine allows 6 in all)")
    ap.add_argument("--seed", type=int)
    ap.add_argument("--timescale", type=float, default=1)
    ap.add_argument("--parts", default="main,unwatched,interrupt")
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
    print("seed", seed, "secs", a.secs, "slot", a.slot, flush=True)
    done, used = 0, []
    job = {"secs": a.secs, "parts": a.parts.split(",")}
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
