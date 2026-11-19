"""Headless PB self-test on the local GMod dedicated server.

Temporarily reconfigures the DS addon set for ACF-3 (the DS is normally set up for ACE), deploys
tools/pb_selftest_probe.lua, boots srcds minimized without stealing focus, waits for the probe's
sentinel, kills srcds, ALWAYS restores the original addon set, then prints a verdict.

    python tools/selftest.py --map gm_construct --duration 240 [--difficulty 3] [--units 3] [--nav auto]
"""
import argparse, ctypes, json, os, pathlib, re, shutil, subprocess, sys, time

DS = pathlib.Path(os.environ.get("GMODDS", r"C:\Users\owner\gmodds\server"))
GM = DS / "garrysmod"
ADDONS = GM / "addons"
ACF3 = pathlib.Path(os.environ.get("PB_ACF3", r"C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\addons\_disabled\ACF-3"))
REPO = pathlib.Path(__file__).resolve().parents[1]
# ACE-family addons that must not load alongside ACF-3.
CONFLICTS = ["ArmoredCombatExtended", "ACE-Weapons-Plus", "ACE-ACF-Profiling", "ACF-Extras", "ACF-Extra-ClockEFFX"]
AUTORUN = GM / "lua" / "autorun" / "server"
PROBE_DST = AUTORUN / "pb_selftest.lua"
STALE = [AUTORUN / "sftool_serve_bench.lua"]
OUT = GM / "data" / "pb_selftest"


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


class Staging:
    """Swaps ACE conflicts out and ACF-3 + PB in; restores everything on exit."""

    def __enter__(self):
        self.removed, self.added, self.moved = {}, [], []
        for name in CONFLICTS:
            p = ADDONS / name
            if p.exists():
                t = junction_target(p)
                if t is None:
                    raise RuntimeError(f"{p} is a real folder, refusing to touch it")
                remove_junction(p)
                self.removed[name] = t
        for name, target in (("ACF-3", ACF3), ("pb_npc_bases", REPO)):
            p = ADDONS / name
            if p.exists():
                if junction_target(p) is None:
                    raise RuntimeError(f"{p} exists and is not a junction")
                continue
            make_junction(p, target)
            self.added.append(p)
        for s in STALE:
            if s.exists():
                d = s.with_suffix(".lua.pbdisabled")
                s.rename(d)
                self.moved.append((d, s))
        shutil.copyfile(REPO / "tools" / "pb_selftest_probe.lua", PROBE_DST)
        return self

    def __exit__(self, *exc):
        errs = []
        for f in (PROBE_DST,):
            try:
                f.unlink()
            except FileNotFoundError:
                pass
        for d, s in self.moved:
            try:
                d.rename(s)
            except Exception as e:
                errs.append(str(e))
        for p in self.added:
            try:
                remove_junction(p)
            except Exception as e:
                errs.append(str(e))
        for name, t in self.removed.items():
            try:
                make_junction(ADDONS / name, t.replace("\\\\?\\", ""))
            except Exception as e:
                errs.append(f"restore {name}: {e}")
        if errs:
            print("RESTORE ERRORS:", errs)
        else:
            print("DS addon set restored.")


def launch(map_name):
    cmd = [str(DS / "srcds.exe"), "-console", "-condebug", "-game", "garrysmod", "+gamemode", "sandbox",
           "+map", map_name, "+sv_lan", "1", "-tickrate", "66", "+sv_hibernate_think", "1", "-nohltv", "+maxplayers", "8"]
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 7  # SW_SHOWMINNOACTIVE: own console (required), minimized, no focus steal
    return subprocess.Popen(cmd, cwd=str(DS), creationflags=subprocess.CREATE_NEW_CONSOLE, startupinfo=si)


def kill(p):
    subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--map", default="gm_construct")
    ap.add_argument("--duration", type=int, default=240)
    ap.add_argument("--difficulty", type=int, default=3)
    ap.add_argument("--units", type=int, default=3)
    ap.add_argument("--nav", default="auto")
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--tag", default="run")
    args = ap.parse_args()

    if subprocess.run(["tasklist", "/FI", "IMAGENAME eq srcds.exe"], capture_output=True, text=True).stdout.count("srcds.exe"):
        sys.exit("srcds.exe already running; refusing to start a second one")

    shutil.rmtree(GM / "data" / "pb_bases", ignore_errors=True)  # no persisted bases from older runs
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    job = {"duration": args.duration, "difficulty": args.difficulty, "units": args.units, "nav": args.nav}
    if args.only:
        job["only"] = args.only
    (OUT / "job.txt").write_text(json.dumps(job))
    log = GM / "console.log"
    try:
        log.unlink()
    except FileNotFoundError:
        pass

    t0 = time.time()
    with Staging():
        p = launch(args.map)
        try:
            deadline = t0 + args.duration + 240
            while time.time() < deadline and not (OUT / "done.txt").exists():
                if p.poll() is not None:
                    print("srcds exited early rc=", p.returncode)
                    break
                time.sleep(2)
        finally:
            kill(p)
            time.sleep(2)
    print(f"wall {time.time() - t0:.0f}s")

    archive = REPO / "tools" / "runs" / args.tag
    archive.mkdir(parents=True, exist_ok=True)
    if log.exists():
        shutil.copyfile(log, archive / "console.log")
    res_path = OUT / "result.txt"
    if res_path.exists():
        shutil.copyfile(res_path, archive / "result.json")
    con = log.read_text(errors="replace") if log.exists() else ""
    errs = [l for l in con.splitlines() if re.search(r"\[ERROR\]|lua/pb/|attempt to|stack traceback", l)]
    pb_errs = [l for l in errs if "pb" in l.lower()]
    print("console error lines:", len(errs), "pb-related:", len(pb_errs))
    for l in pb_errs[:40]:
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
