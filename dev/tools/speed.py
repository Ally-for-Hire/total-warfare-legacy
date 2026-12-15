"""Twin wars: the same map, seed and sides at several game speeds, compared in game time (dev/tools/speed_probe.lua).

    python dev/tools/speed.py --tag x --maps gm_construct,gm_flatgrass,gm_marsh --seeds 1,2,3,4,5 --speeds 1,2,3 [--duration 600]
    python dev/tools/speed.py --tag x --report

Each war runs on its own server clone (dev/tools/swarm.py slot --slot and up); finished wars are kept and skipped, so a
stopped batch resumes (on the same frozen copy of the addon, gmodds/speed_frozen/<tag>). Results: dev/tools/runs/speed-<tag>/<map>-s<seed>-x<speed>.json, with the server's CPU time.
"""
import argparse, ctypes, ctypes.wintypes, json, math, pathlib, shutil, statistics, subprocess, sys, time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import swarm as W  # clones, addon snapshot, capacity cap, kill by our own PIDs only


FROZEN = W.SWARM.parent / "speed_frozen"


def cpu_seconds(pid):
    """User + kernel CPU time of a process, from Windows."""
    k = ctypes.windll.kernel32
    handle = k.OpenProcess(0x1000, False, pid)
    if not handle:
        return 0.0
    times = [ctypes.wintypes.FILETIME() for _ in range(4)]
    ok = k.GetProcessTimes(handle, *[ctypes.byref(t) for t in times])
    k.CloseHandle(handle)
    if not ok:
        return 0.0
    return sum(((t.dwHighDateTime << 32) | t.dwLowDateTime) / 1e7 for t in times[2:])


def launch(root, map_name, n):
    cmd = [str(root / "srcds.exe"), "-console", "-condebug", "-game", "garrysmod", "+gamemode", "sandbox", "+map", map_name,
           "+sv_lan", "1", "-tickrate", "66", "+sv_hibernate_think", "1", "-nohltv", "+maxplayers", "8",
           "-port", str(W.BASE_PORT + n), "-clientport", str(W.BASE_PORT + 100 + n), "+ip", W.LOOPBACK_IP]
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 7
    return subprocess.Popen(cmd, cwd=str(root), creationflags=subprocess.CREATE_NEW_CONSOLE, startupinfo=si)


def start(job, n, out):
    root = W.ensure_instance(n)
    gm = root / "garrysmod"
    W.reset_instance(root, "{}", job["map"])
    auto = gm / "lua" / "autorun" / "server"
    (auto / "tw_selftest.lua").unlink(missing_ok=True)
    (auto / "tw_judge.lua").unlink(missing_ok=True)
    (gm / "lua" / "autorun" / "gluatest.lua").unlink(missing_ok=True)
    shutil.copyfile(HERE / "speed_probe.lua", auto / "tw_speed_probe.lua")
    (gm / "data" / "tw_speed").mkdir(parents=True, exist_ok=True)
    (gm / "data" / "tw_speed" / "job.txt").write_text(json.dumps(job))
    return {"job": job, "n": n, "root": root, "p": launch(root, job["map"], n), "t0": time.time(), "cpu0": None, "out": out}


def step(run):
    """True when the war is over (collected and killed)."""
    d = run["root"] / "garrysmod" / "data" / "tw_speed"
    if run["cpu0"] is None and (d / "started.txt").exists():
        run["cpu0"] = cpu_seconds(run["p"].pid)
    beat = d / "progress.txt"
    last = beat.stat().st_mtime if beat.exists() else run["t0"]
    why = None
    if (d / "done.txt").exists():
        why = "done"
    elif run["p"].poll() is not None:
        why = f"server exited rc={run['p'].returncode}"
    elif time.time() - last > (600 if not beat.exists() else 400):
        why = "no heartbeat"
    if not why:
        return False
    cpu1 = cpu_seconds(run["p"].pid)
    W.S.kill(run["p"])
    res = d / "result.json"
    data = json.loads(res.read_text(encoding="utf-8", errors="replace")) if res.exists() else {"why": why}
    if run["cpu0"] is not None and data.get("ticks"):
        data["cpu_ms_per_tick"] = (cpu1 - run["cpu0"]) * 1000 / data["ticks"]
    data["job"] = run["job"]
    console = run["root"] / "garrysmod" / "console.log"
    if why != "done" and console.exists():
        shutil.copyfile(console, run["out"].with_suffix(".log"))
    run["out"].write_text(json.dumps(data, indent=1))
    print(f"[{run['out'].stem}] {why}: {data.get('seconds', 0):.0f} game s at {data.get('game_per_real', 0):.2f}x, "
          f"cpu {data.get('cpu_ms_per_tick', 0):.1f} ms/tick, winner {data.get('winner') or data.get('leader')}, "
          f"wall {time.time() - run['t0']:.0f} s", flush=True)
    return True


def freeze(tag):
    """One copy of the addon for the whole batch: the tree is shared, and twin wars must run the same code."""
    dst = FROZEN / tag / W.S.REPO.name
    if not dst.exists():
        W.snapshot(dst)
    W.S.REPO = dst  # what every clone of this batch is copied from
    return dst


def batch(a, out):
    freeze(a.tag)
    jobs = []
    for seed in (int(s) for s in a.seeds.split(",")):
        for m in a.maps.split(","):
            for speed in (float(s) for s in a.speeds.split(",")):
                path = out / f"{m}-s{seed}-x{speed:g}.json"
                if not path.exists():
                    jobs.append(({"map": m, "seed": seed, "speed": speed, "duration": a.duration}, path))
    print(len(jobs), "wars to run", flush=True)
    free = list(range(a.slot * 4, a.slot * 4 + a.parallel))
    running = []
    try:
        while jobs or running:
            while jobs and free and W.servers_running() < W.MAX_SERVERS:
                job, path = jobs.pop(0)
                n = free.pop(0)
                running.append(start(job, n, path))
                time.sleep(3)
            time.sleep(2)
            for run in list(running):
                if step(run):
                    running.remove(run)
                    free.append(run["n"])
    finally:
        for run in running:
            W.S.kill(run["p"])


def total(v):
    return sum(v.values()) if isinstance(v, dict) else 0


METRICS = [
    ("first hit s", lambda d: d["firsts"].get("hit") if isinstance(d["firsts"], dict) else None),
    ("first kill s", lambda d: d["firsts"].get("kill") if isinstance(d["firsts"], dict) else None),
    ("first capture s", lambda d: d["firsts"].get("capture") if isinstance(d["firsts"], dict) else None),
    ("first vehicle s", lambda d: d["firsts"].get("vehicle") if isinstance(d["firsts"], dict) else None),
    ("supply earned", lambda d: total(d["supply"])),
    ("vehicles built", lambda d: total(d["vehicles"])),
    ("squads raised", lambda d: total(d["squads"])),
    ("men lost", lambda d: total(d["dead"])),
    ("vehicles lost", lambda d: total(d["wrecks"])),
    ("leader share", lambda d: max(d["shares"].values()) if isinstance(d.get("shares"), dict) and d["shares"] else None),
]
COSTS = [("achieved x", "game_per_real"), ("cpu ms/tick", "cpu_ms_per_tick"), ("tick gap p99 ms", "gap_p99"),
         ("tick gap peak ms", "gap_peak"), ("stalls >100 ms", "stalls"), ("lua heap MB", "heap_mb")]


def mean(xs):
    xs = [x for x in xs if x is not None]
    return statistics.fmean(xs) if xs else None


def fmt(x):
    return "-" if x is None else f"{x:.2f}" if abs(x) < 10 else f"{x:.0f}"


def report(out):
    runs = [json.loads(p.read_text()) for p in sorted(out.glob("*.json"))]
    good = [d for d in runs if d.get("seconds", 0) > 0]
    bad = [f"{d['job']['map']} s{d['job']['seed']} x{d['job']['speed']:g}: {d.get('why')}" for d in runs if d.get("why") != "duration"]
    for m in sorted({d["job"]["map"] for d in good}):
        rows = [d for d in good if d["job"]["map"] == m]
        speeds = sorted({d["job"]["speed"] for d in rows})
        base = [d for d in rows if d["job"]["speed"] == 1]
        print(f"\n{m}  (mean over seeds; 'd' = difference from 1x; 1x spread = seed-to-seed standard deviation at 1x)")
        print(f"{'':18}" + "".join(f"{'x%g (n=%d)' % (s, sum(1 for d in rows if d['job']['speed'] == s)):>18}" for s in speeds) + f"{'1x spread':>12}")
        for name, get in METRICS:
            b = [get(d) for d in base]
            bm = mean(b)
            line = f"{name:18}"
            for s in speeds:
                v = mean([get(d) for d in rows if d["job"]["speed"] == s])
                diff = f" d{(v - bm) / bm * 100:+.0f}%" if s != 1 and v is not None and bm else ""
                line += f"{fmt(v) + diff:>18}"
            have = [x for x in b if x is not None]
            line += f"{fmt(statistics.stdev(have)) if len(have) > 1 else '-':>12}"
            print(line)
        for name, key in COSTS:
            print(f"{name:18}" + "".join(f"{fmt(mean([d.get(key) for d in rows if d['job']['speed'] == s])):>18}" for s in speeds))
        for seed in sorted({d["job"]["seed"] for d in rows}):
            who = {d["job"]["speed"]: d.get("winner") or d.get("leader") for d in rows if d["job"]["seed"] == seed}
            print(f"winner/leader s{seed}: " + "  ".join(f"x{s:g}={who.get(s, '-')}" for s in speeds))
    errors = {}
    for d in runs:
        for k, n in (d.get("errors") or {}).items() if isinstance(d.get("errors"), dict) else []:
            key = (d["job"]["speed"], k)
            errors[key] = errors.get(key, 0) + n
    print("\nincomplete wars:", bad or "none")
    print("Lua errors by speed:", "none" if not errors else "")
    for (speed, k), n in sorted(errors.items()):
        print(f"  x{speed:g} {n}x {k}")


# The pass rule, fixed before the numbers were read: a metric of a speed differs from 1x when the means are more than 2
# standard errors apart (each speed's own seed-to-seed spread) AND more than 10% apart. Chance alone gives about 5% of cells
# beyond 2 standard errors, so a speed passes when no more than 3 of its metric cells (10 metrics x 3 maps) differ.
Z_LIMIT, REL_LIMIT, CELLS_ALLOWED = 2.0, 0.10, 3


def verdict(out):
    good = [d for d in (json.loads(p.read_text()) for p in sorted(out.glob("*.json"))) if d.get("seconds", 0) > 0]
    print(f"\nverdict: a cell differs when |z| > {Z_LIMIT:g} and |d| > {REL_LIMIT:.0%}; a speed passes with at most {CELLS_ALLOWED} differing cells")
    for s in sorted({d["job"]["speed"] for d in good} - {1}):
        differing, cells, notes = 0, 0, []
        for m in sorted({d["job"]["map"] for d in good}):
            rows = [d for d in good if d["job"]["map"] == m]
            for name, get in METRICS:
                a = [get(d) for d in rows if d["job"]["speed"] == 1 and get(d) is not None]
                b = [get(d) for d in rows if d["job"]["speed"] == s and get(d) is not None]
                if len(a) < 2 or len(b) < 2:
                    continue
                cells += 1
                se = math.sqrt(statistics.variance(a) / len(a) + statistics.variance(b) / len(b))
                diff = statistics.fmean(b) - statistics.fmean(a)
                z = diff / se if se else (0 if diff == 0 else math.inf)
                rel = abs(diff) / abs(statistics.fmean(a)) if statistics.fmean(a) else math.inf
                if abs(z) > Z_LIMIT and rel > REL_LIMIT:
                    differing += 1
                    notes.append(f"{m} {name} {diff:+.2f} from {statistics.fmean(a):.2f} (z {z:+.1f})")
        got = [d["game_per_real"] for d in good if d["job"]["speed"] == s]
        print(f"x{s:g}: {differing} of {cells} cells differ -> {'PASS' if differing <= CELLS_ALLOWED else 'FAIL'}; delivered {statistics.fmean(got):.2f}x (worst {min(got):.2f}x)")
        for n in notes:
            print("    " + n)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--maps", default="gm_construct,gm_flatgrass,gm_marsh")
    ap.add_argument("--seeds", default="1,2,3,4,5")
    ap.add_argument("--speeds", default="1,2,3,4,5")
    ap.add_argument("--duration", type=int, default=600, help="game seconds of war")
    ap.add_argument("--slot", type=int, default=20, help="swarm slot: clones i(4*slot).. and their ports")
    ap.add_argument("--parallel", type=int, default=3)
    ap.add_argument("--report", action="store_true")
    a = ap.parse_args()
    out = HERE / "runs" / f"speed-{a.tag}"
    out.mkdir(parents=True, exist_ok=True)
    (out / "KEEP").touch()
    if not a.report:
        batch(a, out)
    report(out)
    verdict(out)


if __name__ == "__main__":
    sys.exit(main())
