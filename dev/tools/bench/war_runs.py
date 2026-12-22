"""Fights whole wars offline with one or more builds of TW, several seeds each at once, then scores them (spread.py).

python dev/tools/bench/war_runs.py --mapdir <folder> --out <folder> [--minutes 40] [--seeds 7] [--first 1] [--from 480]
    [--jobs <cores less 3>] [--html <page.html>] name=<addon folder> [name=<addon folder> ...]

The first build is the one the others are compared with. An older build: git worktree add <folder> <commit>.
"""
import concurrent.futures, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def main(args):
    opts = {"map": "gm_marsh", "minutes": "40", "seeds": "7", "first": "1", "from": "480", "jobs": str(max(1, (os.cpu_count() or 4) - 3))}
    builds = []
    while args:
        a = args.pop(0)
        if a.startswith("--"):
            opts[a[2:]] = args.pop(0)
        else:
            builds.append(a.partition("=")[::2])
    if not (builds and "mapdir" in opts and "out" in opts):
        sys.exit(__doc__)
    os.makedirs(opts["out"], exist_ok=True)

    def war(job):
        name, root, seed = job
        out = os.path.join(opts["out"], "%s_%d.json" % (name, seed))
        run = subprocess.run(["luajit", os.path.join(HERE, "war.lua").replace("\\", "/"), "--mapdir", opts["mapdir"], "--map", opts["map"], "--minutes", opts["minutes"],
                              "--seed", str(seed), "--root", root.replace("\\", "/").rstrip("/") + "/", "--out", out], capture_output=True, text=True,
                             creationflags=getattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0))
        return "%s seed %d: %s" % (name, seed, (run.stdout + run.stderr).strip()), run.returncode

    first = int(opts["first"])
    jobs = [(name, root, seed) for name, root in builds for seed in range(first, first + int(opts["seeds"]))]
    failed = 0
    with concurrent.futures.ThreadPoolExecutor(int(opts["jobs"])) as pool:
        for line, code in pool.map(war, jobs):
            print(line, flush=True)
            failed += code != 0
    if failed:
        sys.exit("%d wars did not finish" % failed)
    score = [sys.executable, os.path.join(HERE, "spread.py"), "--from", opts["from"]]
    if "html" in opts:
        score += ["--ground", os.path.join(opts["mapdir"], opts["map"] + ".txt"), "--html", opts["html"]]
    sys.exit(subprocess.run(score + ["%s=%s" % (name, os.path.join(opts["out"], name + "_[0-9]*.json")) for name, _ in builds]).returncode)


if __name__ == "__main__":
    main(sys.argv[1:])
