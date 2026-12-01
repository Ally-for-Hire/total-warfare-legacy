"""Swarm run with the TW flight recorder on (headless; never launches a game client).

  python dev/tools/debugrun.py --slot 6 --maps gm_construct --duration 150 --seed 11 --keep-going --tag dbg-1
  python dev/tools/debugrun.py --ab --slot 6 --maps gm_construct --duration 150 --seed 11 --keep-going --tag dbg-ab

Same arguments as dev/tools/swarm.py, plus:
  --ab   one map, two clones at once: recorder ON in <tag>-<map>-1 and OFF in <tag>-<map>-2 (overhead comparison;
         compare with: python dev/tools/diffruns.py <tag>-<map>-2 <tag>-<map>-1).
Recording starts at boot via data/tw_bases/debug/autostart.txt in the clone. The recorder's dumps
(data/tw_bases/debug/*.json) are copied to dev/tools/runs/<run tag>/debug/, and debug_mode.txt says on/off.
Then: python dev/tools/timeline.py <run tag>   (timeline + HTML map).
"""
import pathlib
import shutil
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import swarm  # noqa: E402
import selftest as S  # noqa: E402


def main():
    argv = sys.argv[1:]
    ab = "--ab" in argv
    argv = [a for a in argv if a != "--ab"]
    if ab:
        i = argv.index("--maps") if "--maps" in argv else -1
        maps = argv[i + 1].split(",") if i >= 0 else ["gm_construct"]
        if len(maps) != 1:
            sys.exit("--ab takes exactly one map (it runs it twice: recorder on and off)")
        if i >= 0:
            argv[i + 1] = f"{maps[0]},{maps[0]}"
        else:
            argv += ["--maps", f"{maps[0]},{maps[0]}"]
    modes = {}
    order = [0]
    orig_reset, orig_archive = swarm.reset_instance, swarm.archive

    def reset(root, job_text, map_name=None, sweps=True):
        orig_reset(root, job_text, map_name, sweps)
        on = not ab or order[0] == 0
        order[0] += 1
        modes[str(root)] = on
        if on:
            d = root / "garrysmod" / "data" / "tw_bases" / "debug"
            d.mkdir(parents=True, exist_ok=True)
            (d / "autostart.txt").write_text("1")

    def archive(root, run_tag):
        ok = orig_archive(root, run_tag)
        dst = S.REPO / "dev" / "tools" / "runs" / run_tag
        dst.mkdir(parents=True, exist_ok=True)
        (dst / "debug_mode.txt").write_text("on" if modes.get(str(root), True) else "off")
        src = root / "garrysmod" / "data" / "tw_bases" / "debug"
        if src.is_dir():
            out = dst / "debug"
            if out.exists():
                shutil.rmtree(out)
            out.mkdir()
            n = 0
            for f in src.glob("*.json"):
                shutil.copyfile(f, out / f.name)
                n += 1
            print(f"[{run_tag}] {n} debug dumps -> {out}")
        return ok

    swarm.reset_instance, swarm.archive = reset, archive
    sys.argv = [sys.argv[0]] + argv
    return swarm.main()


if __name__ == "__main__":
    sys.exit(main())
