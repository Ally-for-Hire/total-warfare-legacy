"""Ship A runner (S1 measurement in every run): swarm.py with the judge's clock and known stalls added to the clone.

    python dev/judge/ship_a_run.py --tag sa1 --plan inject --draw-maps 1 -- --duration 260 --keep-going
    python dev/judge/ship_a_run.py --tag sa2 --plan quiet  --draw-maps 1 -- --duration 260 --keep-going
    python dev/judge/ship_a_run.py --tag sa3 --plan outonly --draw-maps 1 -- --duration 260 --keep-going   # outside stalls only
    python dev/judge/ship_a_run.py --tag sc1 --plan coverage --maps gm_construct -- --duration 60 --war-start

Everything after `--` goes to dev/tools/swarm.py unchanged (its flags choose the run type). The engine slot is
TW_SHIP_SLOT (default 4). Maps: --maps, or --draw-maps N drawn from the installed maps building has not used (the
seed is printed so a failure replays). The runner only adds files to the judge's own clone and removes them after the
run; the mod and swarm.py are not edited. Output: dev/judge/runs/<tag>/<map>/{plan.json,ship_a_clock.json}; swarm's own
dev/tools/runs/<tag>-<map>/{result.json,verdict.json,console.log} hold what the mod recorded.
Score with: python dev/judge/ship_a_score.py <tag> [<tag> ...]
"""
import argparse, json, os, pathlib, random, secrets, shutil, sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tools"))
os.environ.setdefault("TW_BOOT_S", "600")  # a cold boot can take minutes
os.environ.setdefault("TW_HANG_S", "150")  # a big map's first spawn can hold the server longer than the default 45 s
import swarm as W
import run as R

SLOT = int(os.environ.get("TW_SHIP_SLOT", "4"))
INJECT = "tw_judge_ship_a.lua"
STALL = "zz_judge_ship_a_stall.lua"


def draw_plan(rng, mode):
    """Six stalls, one per 25 s window from 30 s after TW is up, types shuffled, jittered inside the window."""
    plan = {"mode": mode, "tw": [], "out": [], "ms": 120}
    if mode not in ("inject", "outonly"):
        return plan
    kinds = ["tw", "tw", "tw", "out", "out", "out"] if mode == "inject" else ["out"] * 6
    rng.shuffle(kinds)
    for i, k in enumerate(kinds):
        plan[k].append(round(30 + 25 * i + rng.uniform(3, 20), 1))
    return plan


def main():
    argv = sys.argv[1:]
    mine, rest = (argv[:argv.index("--")], argv[argv.index("--") + 1:]) if "--" in argv else (argv, [])
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--plan", choices=["inject", "outonly", "quiet", "coverage"], default="quiet")
    ap.add_argument("--maps", default="")
    ap.add_argument("--draw-maps", type=int, default=0)
    ap.add_argument("--seed", type=int)
    a = ap.parse_args(mine)
    seed = a.seed if a.seed is not None else secrets.randbits(31)
    rng = random.Random(seed)
    maps = [m for m in a.maps.split(",") if m]
    maps += [m for m in R.pick(rng, [], a.draw_maps) if m not in maps][: max(0, a.draw_maps - len(maps))]
    if not maps:
        sys.exit("no map: give --maps or --draw-maps")
    plan = draw_plan(rng, a.plan)
    print("seed", seed, "maps", maps, "plan", json.dumps(plan), flush=True)
    roots = []
    orig = W.reset_instance

    def reset(root, job_text, map_name=None, *args, **kw):
        orig(root, job_text, map_name, *args, **kw)
        gm = root / "garrysmod"
        shutil.copyfile(HERE / "ship_a_inject.lua", gm / "lua" / "autorun" / "server" / INJECT)
        (gm / "lua" / "tw").mkdir(exist_ok=True)
        shutil.copyfile(HERE / "ship_a_tw_stall.lua", gm / "lua" / "tw" / STALL)
        (gm / "data" / "tw_judge").mkdir(parents=True, exist_ok=True)
        (gm / "data" / "tw_judge" / "ship_a.json").write_text(json.dumps(plan))
        roots.append((root, map_name))

    W.reset_instance = reset
    sys.argv = ["swarm.py", "--maps", ",".join(maps), "--tag", a.tag, "--slot", str(SLOT)] + rest
    code = 2
    try:
        code = W.main()
    finally:
        for root, m in roots:
            gm = root / "garrysmod"
            out = HERE / "runs" / a.tag / m
            out.mkdir(parents=True, exist_ok=True)
            (out / "plan.json").write_text(json.dumps(dict(plan, seed=seed, argv=rest)))
            clock = gm / "data" / "tw_judge" / "ship_a_clock.json"
            if clock.exists():
                shutil.copyfile(clock, out / "ship_a_clock.json")
            (gm / "lua" / "tw" / STALL).unlink(missing_ok=True)
            (gm / "lua" / "autorun" / "server" / INJECT).unlink(missing_ok=True)  # the next user of this clone must not load it
    return code


if __name__ == "__main__":
    sys.exit(main())
