"""Run several TW scenarios at once, each on its own light clone of the dedicated server.

A clone shares the 7 GB server through links (hardlinks for files, junctions for folders) and owns only what a
run writes: addons/, data/, lua/, cfg/, settings/, console.log. The main server is never modified, so there is
nothing to restore if a run dies. Each instance gets its own port. Runs end early on the probe's fail-fast rules.

    python dev/tools/swarm.py --maps gm_construct,gm_flatgrass --duration 60 --tag x [--keep-going] [--units 3] ...

Several workers (git worktrees of this repo) may run at once: give each its own --slot; a machine-wide cap
(TW_MAX_SERVERS, default 6) makes later launches wait. The addon tested is the checkout this script lives in.

Results: dev/tools/runs/<tag>-<map>/ (console.log, result.json, verdict.json), same as selftest.py.
"""
import argparse, os, pathlib, shutil, subprocess, sys, time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import selftest as S  # shared: paths, junction helpers, job file, hang detection

SWARM = pathlib.Path(os.environ.get("TW_SWARM", r"C:\Users\owner\Dev\gmodds\swarm"))
BASE_PORT = 27115
MAX_PARALLEL = 4
MAX_SERVERS = int(os.environ.get("TW_MAX_SERVERS", "6"))  # whole machine, all agents together (RAM is the limit)
# Addons a clone loads besides ACF-3 and TW (ACE family and unrelated test addons are left out on purpose).
ADDONS = ["advdupe2", "cfw", "wire", "primitive", "prop2mesh", "proper_clipping", "sprops", "improved-weight",
          "makespherical", "starfallex", "tanktracks"]
# Maps that ship as Workshop archives: extracted once into MAPCACHE and junctioned into each clone's addons/.
WORKSHOP = pathlib.Path(os.environ.get("TW_WORKSHOP", "C:/Program Files (x86)/Steam/steamapps/workshop/content/4000"))
MAP_GMAS = {"gm_bigcity_improved": "815782148/temp.gma", "gm_bigcity_improved_lite": "1129969546/temp.gma",
            "awm_bigcity": "3782176462/gmpublisher.gma", "gm_city25": "523367894/GM_City25.gma"}
# Workshop item 3409406786 "Empires Map Collection" (installed, nothing downloaded) holds seven large open maps; one archive, one shared cache.
SHARED_GMAS = {"3409406786": "gmpublisher.gma"}
for _m in ("emp_alpinerush_b3", "emp_insurrection_rc4", "emp_plunge_ob2", "emp_silo_rc5", "emp_fuel_a3_2013", "emp_blackmountain", "emp_caverats_rv1a"):
    MAP_GMAS[_m] = "3409406786/gmpublisher.gma"
MAPCACHE = pathlib.Path(os.environ.get("TW_MAPCACHE", r"C:/Users/owner/Dev/gmodds/mapcache"))
# Every other installed Workshop map: dev/tools/map_index.py scans the packages' file lists once and writes
# MAPCACHE/map_index.json ({map: {"src": package path, "mb": size}}); each package is extracted once, by its item id.
MAP_INDEX = MAPCACHE / "map_index.json"


def indexed_map(map_name):
    """(package path, cache folder) of an installed Workshop map from the index, or None."""
    if not MAP_INDEX.exists():
        return None
    import json
    e = json.loads(MAP_INDEX.read_text(encoding="utf-8")).get(map_name)
    if not e:
        return None
    src = pathlib.Path(e["src"])
    return src, MAPCACHE / ("item_" + src.parent.name)
# Staged add-ons outside the main server (name -> folder): the required ACF SWEP pack (newest upstream, ACF-Team/ACF-3-SWEPs).
EXTRA = {"acf3_sweps": "C:/Users/owner/Dev/gmodds/addons_stage/acf3_sweps"}
# Optional Workshop add-ons from the main game's cache (--nadmod): extracted once into MAPCACHE like the maps.
# Nadmod Prop Protection broke every owner-less ACF part in the owner's playtest (2026-11-19).
GMCACHE = pathlib.Path(os.environ.get("TW_GMCACHE", "C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/cache/workshop"))
OPTIONAL_GMAS = {"nadmod": "159298542.gma"}
MAP_GMAS["gm_marsh"] = str(GMCACHE / "878761545.gma")  # absolute: it sits in the game's own workshop cache
TOP_SKIP = {"garrysmod", "logs", "steamapps"}
GM_COPY = {"lua", "cfg", "settings"}  # small; lua gets the probe
GM_SKIP = {"addons", "addons$1", "data", "console.log", "sv.db", "clientside_errors.txt", "GameState.txt",
           "stats.txt", "download", "downloadlists", "cache"}


def real_target(path):
    t = S.junction_target(path)
    return t.replace("\\\\?\\", "") if t else str(path)


def remove_tree(path):
    """rmtree that never follows a junction: a link is unlinked, only real folders are recursed."""
    path = pathlib.Path(path)
    if not path.exists() and not os.path.islink(path):
        return
    if S.junction_target(path) is not None:
        S.remove_junction(path)
        return
    for child in list(path.iterdir()):
        if child.is_dir() or S.junction_target(child) is not None:
            remove_tree(child)
        else:
            child.unlink()
    path.rmdir()


def link_entry(src, dst):
    if dst.exists():
        return
    if src.is_dir():
        S.make_junction(dst, src)
    else:
        os.link(src, dst)  # hardlink: no extra disk, same volume as the server


def ensure_instance(n):
    """Builds (once) the clone for instance n and returns its root."""
    root = SWARM / f"i{n}"
    gm = root / "garrysmod"
    gm.mkdir(parents=True, exist_ok=True)
    for e in S.DS.iterdir():
        if e.name not in TOP_SKIP and e.suffix not in (".mdmp", ".log", ".err"):
            link_entry(e, root / e.name)
    (root / "logs").mkdir(exist_ok=True)
    for e in S.GM.iterdir():
        if e.name in GM_SKIP:
            continue
        if e.name in GM_COPY:
            if not (gm / e.name).exists():
                shutil.copytree(e, gm / e.name)
        else:
            link_entry(e, gm / e.name)
    for name in ("addons", "data", "download", "downloadlists"):
        (gm / name).mkdir(exist_ok=True)
    return root


def snapshot(dst):
    """Copies the addon (lua, data, addon.json...) without git, tests, dev/tools/runs and other bulk."""
    # NUL, CON, PRN and AUX are Windows device names: a stray file by one of those names (a shell redirect meant for the
    # null device) cannot be copied and is never part of the addon.
    skip = shutil.ignore_patterns(".git", ".codegraph", "runs", "fixtures", "__pycache__", "docs", "tests", "NUL", "CON", "PRN", "AUX")
    shutil.copytree(S.REPO, dst, ignore=skip)


def reset_instance(root, job_text, map_name=None, sweps=True, optional=(), acf=True):
    """Fresh per-run state: addon set, probe, data, log."""
    gm = root / "garrysmod"
    remove_tree(gm / "addons")
    (gm / "addons").mkdir()
    for name in ADDONS:
        src = S.ADDONS / name
        if src.exists():
            S.make_junction(gm / "addons" / name, real_target(src))
    if acf:  # --no-acf runs the war on the soldier provider alone (Total Warfare phase 1 gate)
        S.make_junction(gm / "addons" / "ACF-3", S.ACF3)
    for name, folder in (EXTRA.items() if sweps else []):
        if pathlib.Path(folder).is_dir():
            S.make_junction(gm / "addons" / name, folder)
    if map_name in MAP_GMAS:  # Workshop map: extracted once into a cache, then junctioned in (GMod does not mount a loose .gma)
        src = WORKSHOP / MAP_GMAS[map_name]
        cache = MAPCACHE / (src.parent.name if src.parent.name in SHARED_GMAS else map_name)
        if not (cache / "maps").is_dir():
            if not src.exists():
                sys.exit(f"map {map_name}: {src} not found (subscribe to it on the Workshop)")
            import gma_extract
            gma_extract.extract(src, cache)
        S.make_junction(gm / "addons" / map_name, cache)
    elif indexed_map(map_name):
        src, cache = indexed_map(map_name)
        if not (cache / "maps").is_dir():
            if not src.exists():
                sys.exit(f"map {map_name}: {src} not found (re-run dev/tools/map_index.py)")
            import gma_extract
            gma_extract.extract(src, cache)
        S.make_junction(gm / "addons" / ("map_" + cache.name), cache)
    for name in optional:
        src, cache = GMCACHE / OPTIONAL_GMAS[name], MAPCACHE / ("addon_" + name)
        if not (cache / "lua").is_dir():
            if not src.exists():
                sys.exit(f"{name}: {src} not found (subscribe to it on the Workshop)")
            import gma_extract
            gma_extract.extract(src, cache)
        S.make_junction(gm / "addons" / name, cache)
    snapshot(gm / "addons" / S.REPO.name)  # a copy, so editing the repo while a run boots or plays cannot affect it
    remove_tree(gm / "data")
    (gm / "data" / "tw_selftest").mkdir(parents=True)
    (gm / "data" / "tw_selftest" / "job.txt").write_text(job_text)
    (gm / "data" / "tw_bases").mkdir(parents=True, exist_ok=True)
    (gm / "data" / "tw_bases" / "dev.txt").write_text("dev tools on (swarm run)")  # lua/tw/dev: live channel, AD2 harness
    pre = S.REPO / "dev" / "tools" / "runs" / "predecoded"  # prototype pre-decoded dupes (dev/tools/ad2_to_lua.py), if generated
    if pre.is_dir():
        for f in pre.glob("pre_*.txt"):
            shutil.copyfile(f, gm / "data" / "tw_selftest" / f.name)
    (gm / "console.log").unlink(missing_ok=True)
    auto = gm / "lua" / "autorun" / "server"
    auto.mkdir(parents=True, exist_ok=True)
    (auto / "sftool_serve_bench.lua").unlink(missing_ok=True)
    (auto / "pb_selftest.lua").unlink(missing_ok=True)  # the probe under its PB NPC Bases name: a reused clone would load both
    shutil.copyfile(S.REPO / "dev" / "tools" / "tw_selftest_probe.lua", auto / "tw_selftest.lua")
    S.s1_install(gm)  # S1: server tick stalls and their causes in every run


def servers_running():
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq srcds.exe", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout
    return sum(1 for l in out.splitlines() if l.lower().startswith('"srcds.exe"'))


def wait_for_capacity(need, slot):
    """Several agents share the machine: wait (staggered by slot) until `need` more servers fit under MAX_SERVERS."""
    time.sleep(slot * 1.5)
    waited = 0
    while servers_running() + need > MAX_SERVERS:
        if waited % 60 == 0:
            print(f"waiting for server capacity ({servers_running()} running, cap {MAX_SERVERS})", flush=True)
        time.sleep(5)
        waited += 5


# Loopback only: listening on the LAN raises a Windows Firewall prompt for every new srcds.exe path, and nothing joins a
# swarm clone. Not 127.0.0.1, which GMod never puts on the wire (gmod_server.py LOOPBACK_IP).
LOOPBACK_IP = "127.0.0.2"


def launch(root, map_name, n):
    cmd = [str(root / "srcds.exe"), "-console", "-condebug", "-game", "garrysmod", "+gamemode", "sandbox",
           "+map", map_name, "+sv_lan", "1", "-tickrate", "66", "+sv_hibernate_think", "1", "-nohltv",
           "+maxplayers", "8", "-port", str(BASE_PORT + n), "-clientport", str(BASE_PORT + 100 + n),
           "+ip", LOOPBACK_IP]
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 7  # minimized, no focus steal
    return subprocess.Popen(cmd, cwd=str(root), creationflags=subprocess.CREATE_NEW_CONSOLE, startupinfo=si)


def archive(root, run_tag):
    gm, out = root / "garrysmod", root / "garrysmod" / "data" / "tw_selftest"
    dst = S.REPO / "dev" / "tools" / "runs" / run_tag
    dst.mkdir(parents=True, exist_ok=True)
    if (gm / "console.log").exists():
        shutil.copyfile(gm / "console.log", dst / "console.log")
    if (out / "result.txt").exists():
        shutil.copyfile(out / "result.txt", dst / "result.json")
        S.s1_archive(out, dst)
        return True
    return False


def main():
    ap = argparse.ArgumentParser()
    S.add_job_args(ap)
    ap.add_argument("--maps", default="gm_construct,gm_flatgrass")
    ap.add_argument("--tag", default="swarm")
    ap.add_argument("--slot", type=int, default=0, help="parallel workers: each slot owns clones i(4*slot)..i(4*slot+3) and their ports")
    ap.add_argument("--no-acf", action="store_true", help="leave ACF-3 out entirely: the war must run on infantry alone")
    ap.add_argument("--no-sweps", action="store_true", help="leave the ACF SWEP pack out (tests the HL2-only fallback)")
    ap.add_argument("--nadmod", action="store_true", help="load Nadmod Prop Protection (Workshop 159298542) like the owner's game")
    args = ap.parse_args()
    maps = [m for m in args.maps.split(",") if m]
    if not 1 <= len(maps) <= MAX_PARALLEL:
        sys.exit(f"1-{MAX_PARALLEL} maps at a time")
    for what, ok in (("ACF-3 staged", (S.ACF3 / "lua" / "acf").is_dir()), ("main server", (S.DS / "srcds.exe").exists())):
        if not ok:
            sys.exit("preflight failed: " + what)

    S.prune_runs()
    job_text = __import__("json").dumps(S.job_from_args(args))
    wait_for_capacity(len(maps), args.slot)
    runs, t0, skipped = [], time.time(), 0
    try:
        for n, m in enumerate(maps, args.slot * 4):
            tag = f"{args.tag}-{m}" + (f"-{n % 4 + 1}" if maps.count(m) > 1 else "")
            root = ensure_instance(n)
            try:
                reset_instance(root, job_text, m, not args.no_sweps and not args.no_acf, ("nadmod",) if args.nadmod else (), not args.no_acf)
            except (ValueError, OSError) as e:  # one map that cannot be prepared (a package gma_extract cannot read) must not end a sweep
                print(f"[{tag}] SKIPPED: could not prepare the map ({e})")
                skipped += 1
                continue
            runs.append({"n": n, "map": m, "tag": tag, "root": root, "p": launch(root, m, n), "state": "running"})
            print(f"started {tag} on port {BASE_PORT + n}")
        while any(r["state"] == "running" for r in runs):
            now = time.time()
            for r in runs:
                if r["state"] != "running":
                    continue
                out = r["root"] / "garrysmod" / "data" / "tw_selftest"
                why = None
                if (out / "done.txt").exists():
                    r["state"] = "done"
                elif r["p"].poll() is not None:
                    why = f"srcds exited rc={r['p'].returncode}"
                else:
                    why = S.stalled(out, t0, now)
                if why:
                    r["state"], r["why"] = "killed", why
                    print(f"[{r['tag']}] early-out: {why}")
                if r["state"] != "running":
                    S.kill(r["p"])
            time.sleep(2)
    finally:
        for r in runs:
            S.kill(r["p"])  # only the PIDs we started; never by image name
    time.sleep(2)
    print(f"wall {time.time() - t0:.0f}s")

    worst = 2 if skipped else 0  # a run that never happened is not a pass
    for r in runs:
        if not archive(r["root"], r["tag"]):
            print(f"[{r['tag']}] NO RESULT ({r.get('why', 'probe never finished')})")
            worst = 2
            continue
        res = subprocess.run([sys.executable, str(S.REPO / "dev" / "tools" / "analyze.py"), r["tag"], "--json"], capture_output=True, text=True)
        lines = [l for l in res.stdout.splitlines() if l.startswith(("reason:", "verdict:", "FAILED", "all requested"))]
        run = S.REPO / "dev" / "tools" / "runs" / r["tag"]
        nums = S.s1_numbers(__import__("json").loads((run / "result.json").read_text()).get("s1"))
        lines.append(S.s1_verdict(run, nums))
        print(f"[{r['tag']}] " + "\n    ".join(lines))
        worst = max(worst, 1 if res.returncode or not nums.get("tw_ceiling") else 0)  # the tick ceiling is a hard gate
    return worst


if __name__ == "__main__":
    sys.exit(main())
