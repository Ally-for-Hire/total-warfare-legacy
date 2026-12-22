"""Prepares a map for war.lua: its .bsp, its navmesh and the height of its ground, in one folder.

python dev/tools/bench/war_map.py <map.bsp | map.nav | package.gma> [more of them ...] <out folder>

A .gma (an installed Workshop addon) is only read; a map and its navmesh may come from two of them. The folder is what war.lua and
war_runs.py take as --mapdir. The war itself also needs the map's saved war and ways (data/tw_bases), as TW wrote them in game.
"""
import os, shutil, struct, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def unpack(gma, out):
    """Copies the package's maps/*.bsp and maps/*.nav into out."""
    with open(gma, "rb") as f:
        def text():
            raw = bytearray()
            while (c := f.read(1)) not in (b"\0", b""):
                raw += c
            return raw.decode("utf-8", "replace")
        if f.read(4) != b"GMAD":
            sys.exit(gma + " is not a Garry's Mod package")
        version = f.read(1)[0]
        f.read(16)
        if version > 1:
            while text():
                pass
        for _ in range(3):
            text()
        f.read(4)
        entries = []
        while struct.unpack("<I", f.read(4))[0]:
            name = text()
            entries.append((name, struct.unpack("<qI", f.read(12))[0]))
        at = f.tell()
        for name, size in entries:
            base = os.path.basename(name)
            if name.startswith("maps/") and base.endswith((".bsp", ".nav")):
                f.seek(at)
                with open(os.path.join(out, base), "wb") as copy:
                    copy.write(f.read(size))
            at += size


def main(args):
    if len(args) < 2:
        sys.exit(__doc__)
    *sources, out = args
    os.makedirs(out, exist_ok=True)
    for source in sources:
        if source.endswith(".gma"):
            unpack(source, out)
        else:
            shutil.copy(source, out)
    maps = [f for f in os.listdir(out) if f.endswith(".bsp")]
    if len(maps) != 1:
        sys.exit("%d maps (.bsp) in %s: one is needed" % (len(maps), out))
    name = maps[0][:-4]
    subprocess.run([sys.executable, os.path.join(HERE, "..", "bsp_survey.py"), os.path.join(out, maps[0]), os.path.join(out, name + ".txt"), "256"], check=True)
    if not os.path.exists(os.path.join(out, name + ".nav")):
        print("no navmesh: the war will build its own from the ways")
    print("%s: %s" % (name, ", ".join(sorted(f for f in os.listdir(out) if f.startswith(name + ".")))))


if __name__ == "__main__":
    main(sys.argv[1:])
