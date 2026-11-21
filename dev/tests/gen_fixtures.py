"""Writes dev/tests/fixtures/ for the pure-Lua dupe decoder test (dev/tests/run_tests.lua).

For every bundled ACF dupe: <name>.body.bin (the decompressed payload the Lua decoder reads), <name>.raw.bin (the AD2
file, for the container test) and <name>.oracle.txt (what dev/tools/ad2_decode.py decoded, junk keys stripped, doubles exact).

    python dev/tests/gen_fixtures.py [pack-root]
"""
import pathlib, sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tools"))
import ad2_decode as A
import ad2_to_lua as L

DEFAULT = r"C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/addons/_disabled/ACF-3/data_static/acf_public_dupes"


def main():
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else DEFAULT)
    out = HERE / "fixtures"
    out.mkdir(exist_ok=True)
    names = []
    for p in sorted(root.rglob("*.txt")):
        if p.name in ("pack.txt", "schema.txt"):
            continue
        raw = p.read_bytes()
        name = p.parent.name + "__" + p.stem
        (out / (name + ".body.bin")).write_bytes(A.body_of(raw))
        (out / (name + ".raw.bin")).write_bytes(raw)
        (out / (name + ".oracle.txt")).write_text(L.convert(p), encoding="latin-1")
        names.append(name)
    (out / "index.txt").write_text(chr(10).join(names))
    print(f"{len(names)} fixtures in {out}")


if __name__ == "__main__":
    main()
