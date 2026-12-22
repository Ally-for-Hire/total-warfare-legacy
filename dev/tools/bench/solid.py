"""Writes a map's collision geometry (brushes and displacements) as one binary file that solid.lua traces against.

python dev/tools/bench/solid.py <map.bsp> <out.solid>

World brushes and the solid brush entities (func_brush, func_wall and the like) are kept; doors, breakable glass and triggers
are not, as W.Passable lets a soldier through them. Static props are not read.
Layout: "TWS2", counts (brushes, sides, tris, points, nodes) as int32; brushes as 3 int32 (first side, sides, contents) and 6 floats
(box); sides as 4 floats (normal, dist) and a sky flag as float; tris as 9 floats; points as 3 floats (player spawns);
nodes of the world's tree as 4 floats (plane) and 2 int32 (front, back: a node, -1 a solid leaf, -2 an open one). Outside the map
is a solid leaf with no brush in it.
"""
import os, re, struct, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import bsp_survey as bs

KEEP = 0x1 | 0x2 | 0x8 | 0x10 | 0x20 | 0x4000 | 0x20000 | 0x20000000  # solid, window, grate, slime, water, moveable, monsterclip, ladder
SOLID_ENTITIES = {"func_brush", "func_wall", "func_wall_toggle", "func_lod", "func_conveyor", "func_monitor", "func_reflective_glass"}


def entities(b):
    off, length = b.lumps[0]
    for block in b.data[off:off + length].decode("latin-1").split("}"):
        yield dict(re.findall(r'"([^"]*)"\s+"([^"]*)"', block))


def vec(text):
    try:
        x, y, z = (float(v) for v in text.split()[:3])
        return x, y, z
    except ValueError:
        return 0.0, 0.0, 0.0


def box(planes):
    lo, hi = [-65536.0] * 3, [65536.0] * 3
    for *n, d in planes:
        for a in range(3):
            if abs(n[a]) > 0.99999:
                if n[a] > 0: hi[a] = min(hi[a], d)
                else: lo[a] = max(lo[a], -d)
    return lo + hi


def main(path, out):
    b, planes, _td, texinfo, brushes, sides, nodes, leaves, leafbrushes, models = bs.load(path)
    sets, points = [(0, (0.0, 0.0, 0.0))], []
    for e in entities(b):
        cls, model = e.get("classname", ""), e.get("model", "")
        if cls.startswith("info_player_") or cls == "gmod_player_start":
            points.append(vec(e.get("origin", "")))
        if cls in SOLID_ENTITIES and model.startswith("*") and e.get("StartDisabled", "0") != "1" and e.get("Solidity", "0") != "1":
            sets.append((int(model[1:]), vec(e.get("origin", ""))))
    out_brushes, out_sides = [], []
    for model, at in sets:
        for i in sorted(bs.world_brushes(nodes, leaves, leafbrushes, models[model][9])):
            first, num, contents = brushes[i]
            if not contents & KEEP:
                continue
            start, own = len(out_sides), []
            for plane, ti, _d, _bevel, _t in sides[first:first + num]:
                nx, ny, nz, d = planes[plane][:4]
                d += nx * at[0] + ny * at[1] + nz * at[2]
                sky = 0 <= ti < len(texinfo) and texinfo[ti][16] & (bs.SURF_SKY | bs.SURF_SKY2D)
                own.append((nx, ny, nz, d))
                out_sides.append((nx, ny, nz, d, 1.0 if sky else 0.0))
            out_brushes.append((start, num, contents, *box(own)))
    tris = bs.displacements(b)
    child = lambda c: c if c >= 0 else -1 if leaves[-1 - c][0] & 1 else -2
    tree = [(*planes[n[0]][:4], child(n[1]), child(n[2])) for n in nodes]
    with open(out, "wb") as f:
        f.write(b"TWS2" + struct.pack("<5i", len(out_brushes), len(out_sides), len(tris), len(points), len(tree)))
        f.write(b"".join(struct.pack("<3i6f", *x) for x in out_brushes))
        f.write(b"".join(struct.pack("<5f", *x) for x in out_sides))
        f.write(b"".join(struct.pack("<9f", *p, *q, *r) for p, q, r in tris))
        f.write(b"".join(struct.pack("<3f", *p) for p in points))
        f.write(b"".join(struct.pack("<4f2i", *n) for n in tree))
    print("%s: %d brushes, %d sides, %d displacement triangles, %d spawns" % (os.path.basename(path), len(out_brushes), len(out_sides), len(tris), len(points)))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
