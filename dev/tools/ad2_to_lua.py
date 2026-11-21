"""Convert AdvDupe2 v5 dupes into PB's pre-decoded form: one Lua table literal per dupe, junk keys stripped.

Prototype for task P3 (dev/docs/PARALLELISM.md row 1): measures how fast a pre-decoded dupe loads compared with
decoding the AD2 file at run time. Output goes to dev/tools/runs/predecoded/pre_<id>.txt (the .txt suffix lets
GMod's file library read it from data/).

    python dev/tools/ad2_to_lua.py <pack-root> [out-dir]
"""
import pathlib, re, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ad2_decode as A

# Runtime copies of the live entity that AD2 saved along with the real data (see dev/docs/PASTE.md section 2).
JUNK = {"OnDieFunctions", "ImprovedWeight", "SolidMod", "ClassData"}  # ClassData: a copy of ACF's class table, cyclic in spg152 (assumed not needed to respawn; unverified)


def esc(s):
    out = []
    for ch in s:
        o = ord(ch)
        if ch in '"\\':
            out.append("\\" + ch)
        elif 32 <= o < 127:
            out.append(ch)
        else:
            out.append("\\%03d" % o)  # decimal escape, safe for any byte
    return '"' + "".join(out) + '"'


def num(n):
    return repr(n)  # round-trip exact: the decoder test compares doubles bit for bit


def lua(v, depth=0):
    if depth > 40:
        raise ValueError("table nesting too deep (cycle?)")
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return num(v)
    if isinstance(v, str):
        return esc(v)
    if isinstance(v, A.Vec):
        return "Vector(%s,%s,%s)" % tuple(num(x) for x in v)
    if isinstance(v, A.Ang):
        return "Angle(%s,%s,%s)" % tuple(num(x) for x in v)
    if isinstance(v, list):
        return "{" + ",".join(lua(x, depth + 1) for x in v) + "}"
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            if isinstance(k, tuple):  # table-valued key: only in stripped junk
                continue
            if isinstance(k, str) and (k.startswith("_") or k in JUNK):
                continue
            parts.append("[%s]=%s" % (esc(k) if isinstance(k, str) else num(k), lua(x, depth + 1)))
        return "{" + ",".join(parts) + "}"
    raise TypeError(type(v))


def convert(path):
    dupe, _, _ = A.decode(path.read_bytes())
    keep = {k: dupe[k] for k in ("Entities", "Constraints", "HeadEnt", "Description") if k in dupe}
    return "return " + lua(keep)


def main():
    root = pathlib.Path(sys.argv[1])
    out = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else pathlib.Path(__file__).resolve().parent / "runs" / "predecoded"
    out.mkdir(parents=True, exist_ok=True)
    total_in = total_out = 0
    for p in sorted(root.rglob("*.txt")):
        if p.name in ("pack.txt", "schema.txt"):
            continue
        ident = f"acf:{p.parent.name}/{p.stem}"
        src = convert(p)
        (out / ("pre_" + re.sub(r"[^A-Za-z0-9]", "_", ident) + ".txt")).write_text(src, encoding="latin-1")
        total_in += p.stat().st_size
        total_out += len(src)
        print(f"{ident:<48} file {p.stat().st_size:>7} B -> pre-decoded {len(src):>8} B")
    print(f"total: {total_in} B on disk as AD2, {total_out} B pre-decoded")


if __name__ == "__main__":
    main()
