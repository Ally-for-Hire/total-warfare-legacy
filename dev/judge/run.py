"""The judge's scene picker and recorder (dev/docs/BUILD_PLAN.md step 0). Builders do not edit dev/judge.

    python dev/judge/run.py --tag baseline --duration 600 [--scenes 2] [--maps gm_marsh] [--seed N]

Scenes are drawn at run time: the seed is unpredictable unless given, --maps lists maps that must be in (a side by
side comparison), and every other scene is a map drawn from the installed ones that building has not used. Each scene
runs on its own server clone (the player's game is never touched) with SourceTV recording the whole war unbroken.
Results: dev/judge/runs/<tag>/<map>/ (summary.json, shots.txt, positions.txt, world.txt, war.dem, console.log).
"""
import argparse, json, os, random, secrets, shutil, subprocess, sys, time, pathlib

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tools"))
import swarm as W  # clones, addon snapshot, capacity cap, kill by our own PIDs only

SLOT = int(os.environ.get("TW_JUDGE_SLOT", "5"))  # the judge's clones: i20..i23, so builders' swarm runs (slot 0 upward) do not collide
BUILT_ON = {"gm_construct", "gm_flatgrass", "gm_marsh", "gm_bigcity_improved", "gm_bigcity_improved_lite", "awm_bigcity", "gm_city25"}


def pick(rng, fixed, count):
    index = json.loads(W.MAP_INDEX.read_text(encoding="utf-8")) if W.MAP_INDEX.exists() else {}
    unseen = sorted(m for m, e in index.items() if m not in BUILT_ON and e.get("mb", 0) <= 150)
    maps = list(fixed)
    while len(maps) < count and unseen:
        maps.append(unseen.pop(rng.randrange(len(unseen))))
    return maps[:count]


def launch(root, map_name, n, demo, timescale=1, preload=True):
    tv = ["+tv_enable", "1", "+tv_autorecord", "1", "+tv_delay", "0", "+tv_port", str(27300 + n)] if demo else ["-nohltv"]
    cmd = [str(root / "srcds.exe"), "-console", "-condebug", "-game", "garrysmod", "+gamemode", "sandbox", *tv,
           "+map", map_name, "+sv_lan", "1", "-tickrate", "66", "+sv_hibernate_think", "1",
           "+maxplayers", "8", "-port", str(W.BASE_PORT + n), "-clientport", str(W.BASE_PORT + 100 + n), "+ip", W.LOOPBACK_IP]
    if timescale != 1:  # the war runs faster than the clock; frame times from such a run mean nothing
        cmd += ["+sv_cheats", "1", "+host_timescale", str(timescale)]
    if not preload:  # skips the model preload at map load: quicker boot, mid-war model stalls, so never for P3
        cmd += ["+tw_preload", "0"]
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 7
    return subprocess.Popen(cmd, cwd=str(root), creationflags=subprocess.CREATE_NEW_CONSOLE, startupinfo=si)


def prepare(root, map_name, job):
    try:  # a running server holds its console.log: preparing over it would wipe that run's data
        (root / "garrysmod" / "console.log").unlink(missing_ok=True)
    except PermissionError:
        sys.exit(f"clone {root.name} is in use by another run")
    W.reset_instance(root, "{}", map_name)
    gm = root / "garrysmod"
    auto = gm / "lua" / "autorun" / "server"
    (auto / "tw_selftest.lua").unlink(missing_ok=True)  # the builders' probe stays out of the judge's war
    shutil.copyfile(HERE / "probe.lua", auto / "tw_judge.lua")
    shutil.copyfile(HERE / "stalls.lua", gm / "lua" / "autorun" / "!twprof.lua")  # names what a frame over 0.5 s spent its time on (stalls2.txt)
    (gm / "lua" / "autorun" / "gluatest.lua").unlink(missing_ok=True)  # test suites stall the server, and are not TW
    (gm / "data" / "tw_judge").mkdir(parents=True, exist_ok=True)
    (gm / "data" / "tw_judge" / "job.txt").write_text(json.dumps(job))
    for dem in gm.glob("*.dem"):
        dem.unlink()


def owner_playing():
    """True while a game client runs on this machine: its load is in every frame time."""
    out = subprocess.run(["tasklist", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout.lower()
    return any(f'"{image}"' in out for image in ("gmod.exe", "gmod_win64.exe"))


def hang_record(pid, stem):
    """Two dumps 5 s apart and the CPU seconds at each: climbing CPU is a loop, flat is a blocked call (dev/tools/hang_where.py)."""
    shell = r"C:\Windows\SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
    cpu = []
    for n in (1, 2):
        used = subprocess.run([shell, "-NoProfile", "-Command", f"(Get-Process -Id {pid}).CPU"], capture_output=True, text=True)
        cpu.append(used.stdout.strip())
        subprocess.run([shell, "-File", str(HERE.parent / "tools" / "hang_dump.ps1"), "-ProcId", str(pid), "-Out", f"{stem}.hang{n}.dmp"])
        time.sleep(5)
    pathlib.Path(f"{stem}.hang.txt").write_text(f"cpu seconds at each dump: {cpu}\n")


def collect(root, out):
    gm = root / "garrysmod"
    out.mkdir(parents=True, exist_ok=True)
    for f in (gm / "data" / "tw_judge").glob("*"):
        if f.name != "progress.txt":
            shutil.copyfile(f, out / f.name)
    if (gm / "console.log").exists():
        shutil.copyfile(gm / "console.log", out / "console.log")
    demos = sorted(gm.glob("*.dem"), key=lambda p: p.stat().st_size)
    if demos:
        shutil.copyfile(demos[-1], out / "war.dem")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--duration", type=int, default=600)
    ap.add_argument("--scenes", type=int, default=2)
    ap.add_argument("--maps", default="")
    ap.add_argument("--sides", type=int, default=2)
    ap.add_argument("--seed", type=int)
    ap.add_argument("--scene-seed", type=int, help="repeat one recorded scene: the seed in its job.txt")
    ap.add_argument("--timescale", type=float, default=1, help="host_timescale for behaviour and economy runs; stalls are scored only at 1")
    ap.add_argument("--no-preload", action="store_true", help="tw_preload 0: quicker boot for behaviour runs, not for stall runs")
    ap.add_argument("--demo", action="store_true", help="record war.dem with SourceTV; it freezes bullet spread, so such a run scores nothing")
    a = ap.parse_args()
    seed = a.seed if a.seed is not None else secrets.randbits(31)
    rng = random.Random(seed)
    maps = pick(rng, [m for m in a.maps.split(",") if m], min(a.scenes, W.MAX_PARALLEL))
    out = HERE / "runs" / a.tag
    shutil.rmtree(out, ignore_errors=True) # a tag holds one recording: nothing stale is scored
    out.mkdir(parents=True, exist_ok=True)
    commit = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=HERE, capture_output=True, text=True).stdout.strip()
    (out / "scene.json").write_text(json.dumps({"seed": seed, "maps": maps, "sides": a.sides, "duration": a.duration,
                                                "commit": commit, "owner_playing": owner_playing(), "timescale": a.timescale, "preload": not a.no_preload, "note": "working tree, may hold uncommitted changes"}, indent=1))
    print("seed", seed, "maps", maps, flush=True)
    W.wait_for_capacity(len(maps), SLOT)
    runs = []
    try:
        for i, m in enumerate(maps):
            n = SLOT * 4 + i
            root = W.ensure_instance(n)
            prepare(root, m, {"duration": a.duration, "sides": a.sides, "seed": a.scene_seed or rng.randrange(1, 2**30), "timescale": a.timescale})
            runs.append({"map": m, "root": root, "p": launch(root, m, n, a.demo, a.timescale, not a.no_preload), "t0": time.time(), "live": True})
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
                    if "hang" in why and beat.exists(): # froze mid-war
                        hang_record(r["p"].pid, out / r["map"])
                    W.S.kill(r["p"])
                    print(f"[{r['map']}] {why} after {time.time() - r['t0']:.0f} s", flush=True)
    finally:
        for r in runs:
            W.S.kill(r["p"])
        time.sleep(2)
        for r in runs:
            collect(r["root"], out / r["map"])
    print("collected in", out)


if __name__ == "__main__":
    sys.exit(main())
