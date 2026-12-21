"""Headless TW self-test on the local GMod dedicated server.

Temporarily reconfigures the DS addon set for ACF-3 (the DS is normally set up for ACE), deploys
dev/tools/tw_selftest_probe.lua, boots srcds minimized without stealing focus, waits for the probe's
sentinel, kills srcds, ALWAYS restores the original addon set, then prints a verdict.

    python dev/tools/selftest.py --map gm_construct --duration 240 [--difficulty 3] [--units 3] [--nav auto]
"""
import argparse, ctypes, json, os, pathlib, re, shutil, subprocess, sys, time

DS = pathlib.Path(os.environ.get("GMODDS", r"C:\Users\owner\Dev\gmodds\server"))
GM = DS / "garrysmod"
ADDONS = GM / "addons"
ACF3 = pathlib.Path(os.environ.get("TW_ACF3", r"C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\addons\_disabled\ACF-3"))
REPO = pathlib.Path(__file__).resolve().parents[2]
# ACE-family addons that must not load alongside ACF-3.
CONFLICTS = ["ArmoredCombatExtended", "ACE-Weapons-Plus", "ACE-ACF-Profiling", "ACF-Extras", "ACF-Extra-ClockEFFX"]
AUTORUN = GM / "lua" / "autorun" / "server"
PROBE_DST = AUTORUN / "tw_selftest.lua"
# Set aside for a run, restored after: the base install's loose GLuaTest runs every test suite at boot (its deliberate
# failures land in the run's errors); gluatest_ds.py runs the suites on its own clone.
STALE = [AUTORUN / "sftool_serve_bench.lua", GM / "lua" / "autorun" / "gluatest.lua"]
# Folders set aside the same way, moved out of addons/ (any folder there mounts): the GLuaTest addon copy.
ASIDE = GM / "addons_set_aside"
STALE_DIRS = [ADDONS / "GLuaTest"]
OUT = GM / "data" / "tw_selftest"

# S1 (smooth): a server tick over this many ms that TW's own code caused fails the verdict gate `smooth`. One place:
# the probe (lua/tw/dev/sv_smooth.lua) reads it from the file s1_install writes.
SMOOTH_TICK_MS = 50
# Ceiling (gate `tw_ceiling`): no single tick TW caused may exceed this once play can have begun. 100 ms is the hitch
# line the live report already uses (dev/docs/LIVE.md, `hitches`: ticks over 100 ms); the first PLAY_FROM_S seconds are
# map load (no client can be in yet), the same window analyze.py leaves out of its tick peaks.
TW_CEILING_MS = 100
PLAY_FROM_S = 5
SMOOTH_PROBE = REPO / "lua" / "tw" / "dev" / "sv_smooth.lua"


def s1_install(gm):
    """Puts the smoothness probe in a server's lua/autorun (loads before TW) and its limit in data/tw_selftest. Returns the probe path."""
    dst = pathlib.Path(gm) / "lua" / "autorun" / "0_tw_smooth.lua"
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SMOOTH_PROBE, dst)
    out = pathlib.Path(gm) / "data" / "tw_selftest"
    out.mkdir(parents=True, exist_ok=True)
    (out / "smooth.txt").write_text(json.dumps({"limit_ms": SMOOTH_TICK_MS}))
    (out / "smooth.json").unlink(missing_ok=True)
    return dst


def s1_numbers(s1):
    """The S1 measures and the `smooth` gate from the probe's report (None or empty: not measured, so the gate fails)."""
    if not s1 or not s1.get("ticks"):
        return {"smooth": False, "measured": False}
    tw = [e for e in s1.get("events", []) if e.get("Class") == "tw"]
    spawn = [e for e in s1.get("events", []) if e.get("VehicleSpawn") is not None]
    causes = s1.get("causes") or []  # one row per (class, cause) for the whole run; the events are only the worst stalls
    play = [e.get("Ms") or 0 for e in tw if (e.get("T") or 0) >= PLAY_FROM_S]
    play += [c.get("worst_ms") or 0 for c in causes if c.get("class") == "tw" and (c.get("worst_t") or 0) >= PLAY_FROM_S]
    tw_worst = max(play, default=0)
    return {"smooth": s1.get("tw_over", 0) == 0, "measured": True, "limit_ms": s1.get("limit_ms"),
            "tw_ceiling": tw_worst <= TW_CEILING_MS, "tw_worst_play_ms": tw_worst, "ceiling_ms": TW_CEILING_MS,
            "worst_tick_ms": s1.get("worst_ms"), "ticks": s1.get("ticks"), "ticks_over": s1.get("over_total", 0),
            "tw_caused": s1.get("tw_over", 0), "outside_caused": s1.get("outside_over", 0), "harness_caused": s1.get("harness_over", 0),
            "vehicle_spawn_stalls": s1.get("spawn_over", 0), "vehicle_spawn_stalls_tw": s1.get("spawn_tw_over", 0),
            "tw_causes": sorted({c["cause"] for c in causes if c.get("class") == "tw"} or {e.get("Cause") for e in tw if e.get("Cause")}),
            "causes": causes,
            "vehicle_spawn_at": [e.get("T") for e in spawn][:10]}


def s1_archive(out, run):
    """Adds the probe's report to the archived result.json as "s1" (and keeps smooth.json beside it). Returns the S1 numbers."""
    out, run = pathlib.Path(out), pathlib.Path(run)
    raw = out / "smooth.json"
    s1 = json.loads(raw.read_text()) if raw.exists() else None
    if raw.exists():
        shutil.copyfile(raw, run / "smooth.json")
    nums = s1_numbers(s1)
    res = run / "result.json"
    if res.exists():
        data = json.loads(res.read_text())
        data["s1"] = dict(s1 or {}, **nums)
        res.write_text(json.dumps(data))
    return nums


def s1_verdict(run, nums):
    """Adds the `smooth` gate and the S1 numbers to the run's verdict.json (analyze.py writes it). Returns the printed line."""
    path = pathlib.Path(run) / "verdict.json"
    if path.exists():
        v = json.loads(path.read_text())
        v["smooth"] = nums["smooth"]
        v["tw_ceiling"] = nums.get("tw_ceiling", False)
        v.setdefault("numbers", {})["s1"] = nums
        path.write_text(json.dumps(v, indent=1))
    if not nums["measured"]:
        return "smooth: False (not measured: no tick report from the probe)"
    return (f"tw_ceiling: {nums['tw_ceiling']} (TW's worst tick in play {nums['tw_worst_play_ms']} ms, ceiling {nums['ceiling_ms']} ms) | "
            f"smooth: {nums['smooth']} | worst tick {nums['worst_tick_ms']} ms, {nums['ticks_over']} over {nums['limit_ms']} ms "
            f"(TW {nums['tw_caused']}, outside {nums['outside_caused']}, harness {nums['harness_caused']}), vehicle-spawn stalls "
            f"{nums['vehicle_spawn_stalls']} | TW causes: {nums['tw_causes'] or 'none'}")


def junction_target(p):
    try:
        return os.readlink(p)
    except OSError:
        return None


def make_junction(link, target):
    link, target = os.path.normpath(str(link)), os.path.normpath(str(target))
    subprocess.run(["cmd", "/c", "mklink", "/J", link, target], check=True, capture_output=True)
    if not os.path.isdir(link):
        raise RuntimeError("junction not created: " + link)


def remove_junction(link):
    subprocess.run(["cmd", "/c", "rmdir", os.path.normpath(str(link))], check=True, capture_output=True)


RUNS = REPO / "dev" / "tools" / "runs"
MANIFEST = RUNS / ".staging.json"


def prune_runs(days=3):
    """Deletes run folders with nothing newer than `days`. Keeps predecoded/, folders holding a KEEP file, and links."""
    cutoff = time.time() - days * 86400
    for run in list(RUNS.iterdir()) if RUNS.is_dir() else []:
        try:
            if run.name == "predecoded" or not run.is_dir() or junction_target(run) is not None or (run / "KEEP").exists():
                continue
            if max(p.stat().st_mtime for p in [run, *run.rglob("*")]) < cutoff:
                shutil.rmtree(run)
        except OSError:
            pass  # another harness is writing or removing it: leave it for a later run


def save_manifest(m):
    """Written BEFORE each change so a crash between change and save is still undoable."""
    MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    MANIFEST.write_text(json.dumps(m, indent=1))


def restore(m):
    """Undo everything the manifest lists. Idempotent: safe to run twice or after a partial run."""
    errs = []
    steps = [(lambda: pathlib.Path(m["probe"]).unlink(missing_ok=True), "probe")]
    for extra in m.get("extras", []):
        steps.append((lambda extra=extra: pathlib.Path(extra).unlink(missing_ok=True), "extra " + extra))
    for d, s in m["moved"]:
        steps.append((lambda d=d, s=s: pathlib.Path(d).rename(s) if os.path.exists(d) and not os.path.exists(s) else None, "rename " + s))
    for p in m["added"]:
        steps.append((lambda p=p: remove_junction(p) if junction_target(p) is not None else None, "unlink " + p))
    for name, t in m["removed"].items():
        steps.append((lambda name=name, t=t: None if os.path.exists(ADDONS / name) else make_junction(ADDONS / name, t.replace("\\\\?\\", "")), "relink " + name))
    for fn, what in steps:
        try:
            fn()
        except Exception as e:
            errs.append(f"{what}: {e}")
    return errs


class Staging:
    """Swaps ACE conflicts out and ACF-3 + TW in; restores everything on exit via the manifest."""

    def __enter__(self):
        self.m = {"probe": str(PROBE_DST), "removed": {}, "added": [], "moved": []}
        save_manifest(self.m)
        print("restore manifest:", MANIFEST)
        for name in CONFLICTS:
            p = ADDONS / name
            if p.exists():
                t = junction_target(p)
                if t is None:
                    raise RuntimeError(f"{p} is a real folder, refusing to touch it")
                self.m["removed"][name] = t
                save_manifest(self.m)
                remove_junction(p)
        for name, target in (("ACF-3", ACF3), (REPO.name, REPO)):
            p = ADDONS / name
            if p.exists():
                if junction_target(p) is None:
                    raise RuntimeError(f"{p} exists and is not a junction")
                continue
            self.m["added"].append(str(p))
            save_manifest(self.m)
            make_junction(p, target)
        for s in STALE:
            if s.exists():
                d = s.with_suffix(".lua.pbdisabled")
                self.m["moved"].append([str(d), str(s)])
                save_manifest(self.m)
                s.rename(d)
        for s in STALE_DIRS:
            if s.exists():
                ASIDE.mkdir(exist_ok=True)
                d = ASIDE / s.name
                self.m["moved"].append([str(d), str(s)])
                save_manifest(self.m)
                s.rename(d)
        (PROBE_DST.parent / "pb_selftest.lua").unlink(missing_ok=True)  # the probe under its PB NPC Bases name
        shutil.copyfile(REPO / "dev" / "tools" / "tw_selftest_probe.lua", PROBE_DST)
        self.m["extras"] = [str(GM / "lua" / "autorun" / "0_tw_smooth.lua")]
        save_manifest(self.m)
        s1_install(GM)
        return self

    def __exit__(self, *exc):
        errs = restore(self.m)
        if errs:
            print("RESTORE ERRORS (manifest kept at", MANIFEST, "):", errs)
        else:
            MANIFEST.unlink(missing_ok=True)
            print("DS addon set restored; manifest removed.")


def heal():
    """If a crashed run left a manifest, undo it first. Returns True when nothing is left to undo."""
    if not MANIFEST.exists():
        return True
    print("found leftover manifest, restoring:", MANIFEST)
    m = json.loads(MANIFEST.read_text())
    errs = restore(m)
    if errs:
        print("HEAL ERRORS (manifest kept):", errs)
        return False
    MANIFEST.unlink()
    print("healed: removed", list(m["removed"]), "added", len(m["added"]), "moved", len(m["moved"]))
    return True


def running(image):
    out = subprocess.run(["tasklist", "/FI", f"IMAGENAME eq {image}"], capture_output=True, text=True).stdout
    return image.lower() in out.lower()


def preflight():
    """Every precondition for a safe run. Returns [(name, ok, detail)]."""
    checks = [
        ("srcds.exe not running", not running("srcds.exe"), "a second server would collide"),
        ("gmod.exe not running", not running("gmod.exe"), "the game client must be closed"),
        ("srcds.exe present", (DS / "srcds.exe").exists(), str(DS / "srcds.exe")),
        ("ACF-3 staged", (ACF3 / "lua" / "acf").is_dir(), str(ACF3)),
        ("ACF-3 bundled dupes", (ACF3 / "data_static" / "acf_public_dupes").is_dir(), "vehicle library source"),
    ]
    for dep, marker in (("advdupe2", "lua/advdupe2"), ("cfw", "lua/cfw"), ("wire", "lua/wire")):
        checks.append((dep + " on server", (ADDONS / dep / marker).is_dir(), str(ADDONS / dep)))
    return checks


def silent_servers(now, quiet_s=120):
    """Running srcds whose console.log has not been written for quiet_s seconds, as "pid clone (silent N s)".
    One wedged server holds network start-up of every new srcds on the machine, so a boot hang names them."""
    try:
        rows = subprocess.run(["powershell", "-NoProfile", "-Command",
                               "Get-CimInstance Win32_Process -Filter \"Name='srcds.exe'\" | ForEach-Object { \"$($_.ProcessId)`t$($_.ExecutablePath)\" }"],
                              capture_output=True, text=True, timeout=30).stdout.splitlines()
    except (OSError, subprocess.SubprocessError):
        return ""
    found = []
    for row in rows:
        pid, _, exe = row.partition("\t")
        if not exe.strip():
            continue
        log = pathlib.Path(exe.strip()).parent / "garrysmod" / "console.log"
        try:
            quiet = now - log.stat().st_mtime
        except OSError:
            continue
        if quiet > quiet_s:
            found.append(f"{pid.strip()} {log.parent.parent.name} (silent {int(quiet)} s)")
    return ", ".join(found)


def stalled(out, t0, now):
    """Why a run must be killed although the probe reported nothing, or None."""
    prog = out / "progress.txt"
    if not prog.exists():
        log = out.parent.parent / "console.log"
        try:
            if log.exists() and "map load failed" in log.read_text(errors="replace"):
                return "map load failed (wrong map name, or the map is not installed)"
        except OSError:
            pass
        limit = int(os.environ.get("TW_BOOT_S", "200"))  # a heavy Workshop RP map can load for longer than the default
        if now - t0 <= limit:
            return None
        silent = silent_servers(now)
        return f"no heartbeat {limit} s after launch (boot hang)" + (f"; silent servers (a stuck one blocks new boots; a slow war is only quiet): {silent}" if silent else "")
    limit = int(os.environ.get("TW_HANG_S", "45"))  # a long synchronous load (first spawn of every model) can pass 45 s
    return f"heartbeat stopped for {limit} s (server hang)" if now - prog.stat().st_mtime > limit else None


def job_from_args(args):
    """The probe's job file. Flags that only matter for failing runs are included only when set."""
    job = {"duration": args.duration, "difficulty": args.difficulty, "units": args.units, "nav": args.nav}
    for key, val in (("only", args.only), ("keep_going", args.keep_going or None), ("grace", args.grace),
                     ("ready_by", args.ready_by), ("inject", args.inject), ("paste_bench", args.paste_bench or None), ("bare_bench", getattr(args, "bare_bench", False) or None), ("contain_bench", getattr(args, "contain_bench", False) or None), ("seed", args.seed), ("npc_bench", args.npc_bench or None), ("swep_bench", args.swep_bench or None), ("swep_shim", args.swep_shim or None), ("duel", args.duel), ("ladder", getattr(args, "ladder", None)), ("arena", getattr(args, "arena", None)), ("arena_n", getattr(args, "arena_n", None)), ("arena_gap", getattr(args, "arena_gap", None)), ("arena_time", getattr(args, "arena_time", None)), ("watchdog", getattr(args, "watchdog", False) or None), ("colony", getattr(args, "colony", False) or None), ("battle", getattr(args, "battle", False) or None), ("war_start", getattr(args, "war_start", False) or None), ("preset", getattr(args, "preset", None)), ("fall_after", getattr(args, "fall_after", None)), ("arrive", getattr(args, "arrive", False) or None), ("spectate", getattr(args, "spectate", False) or None), ("sides", getattr(args, "sides", None)), ("gc_ms", getattr(args, "gc_ms", None)), ("infantry_engine", getattr(args, "infantry_engine", None)), ("paste_sample", getattr(args, "paste_sample", False) or None), ("watch_all", getattr(args, "watch_all", False) or None), ("alloc", getattr(args, "alloc", False) or None), ("phys_ab", getattr(args, "phys_ab", False) or None), ("cvars", dict(c.split("=", 1) for c in (getattr(args, "cvar", None) or [])) or None)):
        if val or (key == "gc_ms" and val == 0):
            job[key] = val
    return job


def add_job_args(ap):
    ap.add_argument("--duration", type=int, default=240)
    ap.add_argument("--difficulty", type=int, default=3)
    ap.add_argument("--units", type=int, default=3)
    ap.add_argument("--nav", default="auto")
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--keep-going", action="store_true", help="record fatals but run the full duration (discovery runs)")
    ap.add_argument("--grace", type=int, help="seconds to keep running after the first fatal (default 6)")
    ap.add_argument("--ready-by", type=int, help="fatal if no vehicle is ready by this many seconds (default 90)")
    ap.add_argument("--paste-bench", action="store_true", help="no bases: time decode and paste of every library dupe")
    ap.add_argument("--contain-bench", action="store_true", help="no bases: paste every generated vehicle in the library and both Rival hunters; per vital part, the share of rays from 48 directions that reach it before any armour")
    ap.add_argument("--bare-bench", action="store_true", help="no bases: build and paste one generated tank, IFV, APC and Rival hunter (fixed seeds): parts, looks, flag, face armour")
    ap.add_argument("--npc-bench", action="store_true", help="no bases: time NPC spawns per infantry kind, cold and warm")
    ap.add_argument("--duel", choices=["LT", "IFV", "MBT", "SPG", "AA"], help="one Red infantry squad (1 AT) hunts one lone Blue vehicle of this role (dev/docs/MATCHUPS.md)")
    ap.add_argument("--ladder", choices=["Red", "Blue"], help="same faction both sides; this one plays the previous AI (dev/tools/ladder.py)")
    ap.add_argument("--swep-bench", action="store_true", help="probe whether an NPC can hold and fire the ACF SWEPs")
    ap.add_argument("--swep-shim", action="store_true", help="swep bench: give the NPC a Nick() method before the weapon")
    ap.add_argument("--seed", type=int, help="seed math.random in the probe (the seed used is always recorded in result.json)")
    ap.add_argument("--inject", help="test-only: tw_error = make a TW task throw at t=10; nav_inf = a path request to an inf goal at t=30 (dev/docs/HANG.md); flip = roll a vehicle onto its roof every 30 s from t=60, 4 in all (flip recovery); director = force each director entry in turn from t=20 (needs --duration 130); ground = at t=5 log the sky camera checks (Nav.SkyCam, Nav.InSkyRoom) and Nav.GridGround trace by trace at fixed columns (gm_construct, gm_genesis, else gm_flatgrass points); forts = at t=100 and t=170 log every fort piece (lean, frozen, wrecked, nearest piece of its wall) and why each one-piece wall stalls (needs --duration 180); works = at t=100 count the works registry by kind, check every fort piece is registered and flagged, set off TW.Blast at one cover piece and at t=105 log the ruin it left (needs --duration 120); garrison = log ladders joined, map places and men up them, and force one soldier up the gm_marsh bunker ladder at t=45 (needs --duration 150)")
    ap.add_argument("--cvar", action="append", metavar="tw_name=value", help="set a TW convar after the probe's defaults (repeatable; tw_* only)")
    ap.add_argument("--cpu", action="store_true", help="sample srcds CPU every second into runs/<tag>/cpu.json (no A/B)")
    ap.add_argument("--phys-ab", action="store_true", help="from 120 s, 10 s windows of live / frozen TW vehicle parts; srcds CPU per second in runs/<tag>/cpu.json")
    ap.add_argument("--alloc", action="store_true", help="60 s in, count TW's garbage per task for 60 s (tw_debug_alloc; report in console.log)")
    ap.add_argument("--watch-all", action="store_true", help="every TW soldier counts as watched (animated), so the anim census judges them with no human")
    ap.add_argument("--paste-sample", action="store_true", help="sample every factory call by source line (slow parts list their top lines in part_spikes)")
    ap.add_argument("--infantry-engine", type=int, choices=[0, 1], help="0 = HL2 engine NPCs, 1 = TW NextBot soldiers (tw_infantry_engine)")
    ap.add_argument("--gc-ms", type=float, help="TW idle-GC budget per tick in ms (0 = off; default 1)")
    ap.add_argument("--arrive", action="store_true", help="a bot joins, stands at a random spot and does nothing; the probe places and presses nothing (sv_arrive.lua; add --cvar tw_arrive=2 tw_reason=2 tw_debug_print=1)")
    ap.add_argument("--war-start", action="store_true", help="no probe bases: a bot player presses 'Start a war here' (TW.War.Start)")
    ap.add_argument("--arena", help="two infantry kinds fight each other in a small arena, e.g. zombies,combine (no bases elsewhere)")
    ap.add_argument("--arena-n", type=int, help="arena: members per squad (default 6)")
    ap.add_argument("--arena-gap", type=int, help="arena: units between the two bases (default 900)")
    ap.add_argument("--arena-time", type=int, help="arena: longest fight in seconds (default 40)")
    ap.add_argument("--spectate", action="store_true", help="with --war-start: the bot only watches (no side joined, none provoked) and every death and region change is logged (dev/tools/staleness.py)")
    ap.add_argument("--sides", type=int, choices=[2, 3, 4], help="with --war-start: how many sides (default 2; which ones: --cvar tw_factions=a,b)")
    ap.add_argument("--preset", help="with --war-start: start this war preset (sh_presets.lua id) the way the menu does (TW.Presets.Start)")
    ap.add_argument("--fall-after", type=int, help="with --war-start: after this many seconds the last base's hold drops to 0 (sv_siege.lua): it falls, withdraws, leaves, and the war is won")
    ap.add_argument("--battle", action="store_true", help="with --war-start: an event battle (tw_war_start battle)")
    ap.add_argument("--colony", action="store_true", help="one base, no army: tw_colony 1, MaxUnits 0, tw_squads_per_base 0, settler doctrine (dev/docs/COLONY.md)")
    ap.add_argument("--watchdog", action="store_true", help="hang hunt: recorder on, JIT off, 1 s beat file + Lua-loop watchdog (data/tw_selftest/beat.txt, hang_lua.txt)")


def launch(map_name):
    cmd = [str(DS / "srcds.exe"), "-console", "-condebug", "-game", "garrysmod", "+gamemode", "sandbox",
           "+map", map_name, "+sv_lan", "1", "-tickrate", "66", "+sv_hibernate_think", "1", "-nohltv", "+maxplayers", "8",
           "+ip", "127.0.0.2"]  # loopback: no firewall prompt for the server's path (swarm.py LOOPBACK_IP)
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 7  # SW_SHOWMINNOACTIVE: own console (required), minimized, no focus steal
    return subprocess.Popen(cmd, cwd=str(DS), creationflags=subprocess.CREATE_NEW_CONSOLE, startupinfo=si)


def kill(p):
    subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--map", default="gm_construct")
    add_job_args(ap)
    ap.add_argument("--tag", default="run")
    ap.add_argument("--heal-only", action="store_true")
    ap.add_argument("--preflight", action="store_true")
    args = ap.parse_args()

    if not heal():
        sys.exit("could not restore the server from a previous crash; fix by hand first")
    if args.heal_only:
        return 0
    checks = preflight()
    bad = [c for c in checks if not c[1]]
    if args.preflight or bad:
        for name, ok, detail in checks:
            print(f"{'OK     ' if ok else 'MISSING'} {name}  ({detail})")
        if bad:
            sys.exit("preflight failed: " + ", ".join(c[0] for c in bad))
        return 0

    prune_runs()
    shutil.rmtree(GM / "data" / "tw_bases", ignore_errors=True)  # no persisted bases from older runs
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    (OUT / "job.txt").write_text(json.dumps(job_from_args(args)))
    (OUT / "smooth.txt").write_text(json.dumps({"limit_ms": SMOOTH_TICK_MS}))
    log = GM / "console.log"
    try:
        log.unlink()
    except FileNotFoundError:
        pass

    t0 = time.time()
    with Staging():
        p = launch(args.map)
        cpu = []  # (wall s, srcds user+system CPU s) every second with --phys-ab or --cpu
        proc = None
        if args.phys_ab or getattr(args, "cpu", False):
            import psutil
            proc = psutil.Process(p.pid)
        try:
            deadline = t0 + args.duration + 240
            while time.time() < deadline and not (OUT / "done.txt").exists():
                if proc:
                    try:
                        ct = proc.cpu_times()
                        cpu.append((time.time(), ct.user + ct.system))
                    except Exception:
                        pass
                if p.poll() is not None:
                    print("srcds exited early rc=", p.returncode)
                    break
                why = stalled(OUT, t0, time.time())
                if why:
                    print("early-out:", why)
                    break
                time.sleep(1 if proc else 2)
        finally:
            kill(p)
            time.sleep(2)
    print(f"wall {time.time() - t0:.0f}s")

    archive = REPO / "dev" / "tools" / "runs" / args.tag
    archive.mkdir(parents=True, exist_ok=True)
    if log.exists():
        shutil.copyfile(log, archive / "console.log")
    res_path = OUT / "result.txt"
    if res_path.exists():
        shutil.copyfile(res_path, archive / "result.json")
    print(s1_verdict(archive, s1_archive(OUT, archive)))
    if args.phys_ab or getattr(args, "cpu", False):
        (archive / "cpu.json").write_text(json.dumps(cpu))
    con = log.read_text(errors="replace") if log.exists() else ""
    errs = [l for l in con.splitlines() if re.search(r"\[ERROR\]|lua/tw/|attempt to|stack traceback", l)]
    tw_errs = [l for l in errs if "[tw]" in l.lower() or "lua/tw/" in l.lower()]
    print("console error lines:", len(errs), "tw-related:", len(tw_errs))
    for l in tw_errs[:40]:
        print("  ", l)
    if not res_path.exists():
        print("NO RESULT (probe never finished)")
        for l in con.splitlines()[-60:]:
            print("  |", l)
        return 2
    print(f"archived to {archive}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
