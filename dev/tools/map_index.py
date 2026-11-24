"""Index every map in the installed Workshop packages, for dev/tools/swarm.py --maps.

Usage: python dev/tools/map_index.py [--list]

Reads only each package's file list (GMAD header; "_legacy.bin" packages are LZMA-compressed, of which the first few
megabytes are decompressed), never the files, and writes MAPCACHE/map_index.json:
    { "<map name>": { "src": "<package path>", "mb": <bsp size> }, ... }
swarm.py extracts a package the first time one of its maps is asked for. --list prints the maps, largest first.
"""
import glob
import io
import json
import lzma
import os
import pathlib
import struct
import sys

WORKSHOP = pathlib.Path(os.environ.get("PB_WORKSHOP", "C:/Program Files (x86)/Steam/steamapps/workshop/content/4000"))
MAPCACHE = pathlib.Path(os.environ.get("PB_MAPCACHE", r"C:/Users/owner/Dev/gmodds/mapcache"))
HEAD_BYTES = 8 * 1024 * 1024  # compressed bytes read from a .bin: the file list sits at the start


def cstr(f):
    b = bytearray()
    while True:
        c = f.read(1)
        if not c or c == b"\0":
            return b.decode("utf-8", "replace")
        b += c


def entries(f):
    """(name, size) of every file in a GMAD stream, or None when it is not one."""
    if f.read(4) != b"GMAD":
        return None
    ver = f.read(1)[0]
    f.read(16)
    if ver > 1:
        while cstr(f) != "":
            pass
    cstr(f), cstr(f), cstr(f)
    f.read(4)
    out = []
    while len(out) < 200000:
        raw = f.read(4)
        if len(raw) < 4 or struct.unpack("<I", raw)[0] == 0:
            break
        name = cstr(f)
        raw = f.read(12)
        if len(raw) < 12:
            break
        out.append((name, struct.unpack("<q", raw[:8])[0]))
    return out


def package_entries(path):
    with open(path, "rb") as f:
        if f.read(4) == b"GMAD":
            f.seek(0)
            return entries(f)
        f.seek(0)
        try:
            data = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(f.read(HEAD_BYTES), max_length=4 * 1024 * 1024)
        except lzma.LZMAError:
            return None
        return entries(io.BytesIO(data + b"\0" * 64))


def build():
    found, packages = {}, 0
    for p in glob.glob(str(WORKSHOP / "*" / "*")):
        if os.path.splitext(p)[1].lower() not in (".gma", ".bin"):
            continue
        packages += 1
        try:
            es = package_entries(p)
        except (OSError, struct.error, IndexError):
            es = None
        for name, size in es or []:
            low = name.lower()
            if low.startswith("maps/") and low.endswith(".bsp") and low.count("/") == 1:
                found.setdefault(os.path.basename(name)[:-4], {"src": p.replace("\\", "/"), "mb": round(size / 1e6, 1)})
    return found, packages


def main(argv):
    found, packages = build()
    MAPCACHE.mkdir(parents=True, exist_ok=True)
    (MAPCACHE / "map_index.json").write_text(json.dumps(found, indent=1, sort_keys=True), encoding="utf-8")
    print(f"map index: {len(found)} maps in {packages} packages -> {MAPCACHE / 'map_index.json'}")
    if "--list" in argv:
        for m, e in sorted(found.items(), key=lambda kv: -kv[1]["mb"]):
            print(f"{e['mb']:8.1f} MB  {m}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
