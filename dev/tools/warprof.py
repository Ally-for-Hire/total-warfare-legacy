"""swarm.py with the war profiler (warprof.lua) added to each clone. Takes swarm.py's own options, plus:

    --prof-mode light|full|vprof   what to measure (default light)
    --warm S --window S            measure from S seconds for S seconds (default 90, 150)
    --war-sides 2..4               sides of the one-click war (the probe alone asks for 2)
    --late tw_name=value           set a convar after the Performance preset has re-applied itself (repeatable)
    --repo DIR                     test this copy of the addon instead of the checkout (before/after comparisons)

    --ways-cache                   give each clone the game's cached route graphs for --maps (a player's second visit;
                                   without it soldiers on a big map use the engine's slow search while the graph builds)

    --watch-all                    animate every soldier, the cost of an army seen up close (there is no player headless)

Each run folder gets prof.json next to result.json.
"""
import json, pathlib, shutil, sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import selftest as S
import swarm


def take(name, default):
    if name in sys.argv:
        i = sys.argv.index(name)
        value = sys.argv[i + 1]
        del sys.argv[i:i + 2]
        return value
    return default


def main():
    cfg = {"mode": take("--prof-mode", "light"), "warm": int(take("--warm", 90)), "window": int(take("--window", 150))}
    sides, repo = take("--war-sides", None), take("--repo", None)
    if sides:
        cfg["sides"] = int(sides)
    cvars = {}
    while "--late" in sys.argv:
        name, value = take("--late", "").split("=", 1)
        cvars[name] = value
    if cvars:
        cfg["cvars"] = cvars
    if repo:
        S.REPO = pathlib.Path(repo).resolve()
        S.RUNS = S.REPO / "dev" / "tools" / "runs"
        S.MANIFEST = S.RUNS / ".staging.json"
    caches = []
    if "--ways-cache" in sys.argv:
        sys.argv.remove("--ways-cache")
        maps = sys.argv[sys.argv.index("--maps") + 1].split(",") if "--maps" in sys.argv else []
        # the game is the folder above addons/ in the checkout this script sits in
        data = HERE.parents[3] / "data" / "tw_bases" / "ways"
        caches = [data / (m + ".txt") for m in maps if (data / (m + ".txt")).exists()]
        print("ways cache:", ", ".join(c.stem for c in caches) or "none found")
    if "--watch-all" in sys.argv:
        sys.argv.remove("--watch-all")
        cfg["watch_all"] = True
    reset, archive, added = swarm.reset_instance, swarm.archive, []

    def reset_with_prof(root, *a, **k):
        reset(root, *a, **k)
        probe = root / "garrysmod" / "lua" / "autorun" / "0_tw_warprof.lua"
        probe.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(HERE / "warprof.lua", probe)
        added.append(probe)
        for cache in caches:
            to = root / "garrysmod" / "data" / "tw_bases" / "ways"
            to.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(cache, to / cache.name)
        (root / "garrysmod" / "data" / "tw_selftest" / "warprof.txt").write_text(json.dumps(cfg))

    def archive_with_prof(root, run_tag):
        ok = archive(root, run_tag)
        prof = root / "garrysmod" / "data" / "tw_selftest" / "prof.json"
        if prof.exists():
            shutil.copyfile(prof, S.REPO / "dev" / "tools" / "runs" / run_tag / "prof.json")
        return ok

    swarm.reset_instance, swarm.archive = reset_with_prof, archive_with_prof
    try:
        return swarm.main()
    finally:
        for probe in added:  # a clone is reused by other runs: they must not load the profiler
            probe.unlink(missing_ok=True)


if __name__ == "__main__":
    sys.exit(main())
