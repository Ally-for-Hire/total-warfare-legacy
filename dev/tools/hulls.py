#!/usr/bin/env python3
"""The convex collision meshes of the models a built vehicle's parts use, read from their .phy files, for the overlap
check (lua/tw/sv_fit.lua): ACF samples those meshes to switch off a part that pokes into another.

  python dev/tools/hulls.py      writes lua/tw/sv_fit_table.lua
"""
import os
import struct

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ACF = os.path.join(ROOT, "..", "ACF-3")
VPK = os.path.join(ROOT, "..", "..", "..", "sourceengine", "hl2_misc_dir.vpk")
MODELS = [
    "models/acf/core/t_drive_e.mdl", "models/acf/core/t_gyro.mdl", "models/props_c17/tv_monitor01.mdl",
    "models/chairs_playerstart/sitpose.mdl", "models/acf/core/c_seated_m.mdl", "models/acf/core/c_seated_s.mdl",
    "models/tankgun_new/tankgun_100mm.mdl", "models/machinegun/machinegun_20mm.mdl",
    "models/howitzer/howitzer_105mm.mdl", "models/rotarycannon/kw/20mmrac.mdl", "models/autocannon/autocannon_50mm.mdl",
]
INCH = 39.3700787


def from_vpk(path):
    with open(VPK, "rb") as f:
        _, version, tree = struct.unpack("<III", f.read(12))
        head = 28 if version == 2 else 12
        f.seek(head)

        def word():
            out = b""
            while True:
                c = f.read(1)
                if c in (b"\0", b""):
                    return out.decode("latin1")
                out += c

        for ext in iter(word, ""):
            for folder in iter(word, ""):
                for name in iter(word, ""):
                    _, pre, arc, off, length, _ = struct.unpack("<IHHIIH", f.read(18))
                    data = f.read(pre)
                    if "%s/%s.%s" % (folder, name, ext) == path:
                        if length:
                            part = VPK if arc == 0x7FFF else VPK.replace("_dir.vpk", "_%03d.vpk" % arc)
                            with open(part, "rb") as a:
                                a.seek(off + (head + tree if arc == 0x7FFF else 0))
                                data += a.read(length)
                        return data
    raise SystemExit("not in the game's files: " + path)


def convexes(data):
    """Each convex of the first solid, as its points in the model's frame (inches)."""
    at = struct.unpack_from("<i", data, 0)[0]  # phyheader_t.size
    surface = at + 4 + (28 if data[at + 4:at + 8] == b"VPHY" else 0)
    root = surface + struct.unpack_from("<i", data, surface + 32)[0]
    out, nodes = [], [root]
    while nodes:
        node = nodes.pop()
        right, ledge = struct.unpack_from("<ii", data, node)
        if right:
            nodes += [node + 28, node + right]
            continue
        ledge += node
        points_at = ledge + struct.unpack_from("<i", data, ledge)[0]
        triangles = struct.unpack_from("<h", data, ledge + 12)[0]
        used = sorted({struct.unpack_from("<I", data, ledge + 16 + 16 * t + 4 + 4 * e)[0] & 0xFFFF
                       for t in range(triangles) for e in range(3)})
        faces = []
        for t in range(triangles):
            faces.append([used.index(struct.unpack_from("<I", data, ledge + 16 + 16 * t + 4 + 4 * e)[0] & 0xFFFF)
                          for e in range(3)])
        points = []
        for i in used:
            x, y, z = struct.unpack_from("<3f", data, points_at + 16 * i)
            points.append((x * INCH, z * INCH, -y * INCH))
        out.append((points, faces))
    return out


def main():
    lines = ["-- Output of dev/tools/hulls.py from the models' .phy files: do not edit.",
             "-- model -> convexes -> { points = { x, y, z, ... }, faces = { i, j, k, ... } } (inches, the model's frame)",
             "TW = TW or {}", "TW.FitHulls = {"]
    for model in MODELS:
        phy = model[:-4] + ".phy"
        local = os.path.join(ACF, phy)
        data = open(local, "rb").read() if os.path.exists(local) else from_vpk(phy)
        solids = convexes(data)
        lows = [min(p[k] for points, _ in solids for p in points) for k in range(3)]
        highs = [max(p[k] for points, _ in solids for p in points) for k in range(3)]
        print(model, len(solids), "convexes", [round(v, 1) for v in lows + highs])
        lines.append('\t["%s"] = {' % model)
        for points, faces in solids:
            flat = ",".join("%g" % round(v, 2) for p in points for v in p)
            index = ",".join(str(i + 1) for f in faces for i in f)
            lines.append("\t\t{ points = { %s }, faces = { %s } }," % (flat, index))
        lines.append("\t},")
    lines.append("}")
    with open(os.path.join(ROOT, "lua", "tw", "sv_fit_table.lua"), "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
