"""Read a map's collision geometry straight from its .bsp and write the atlas survey grid, with no game running.

python dev/tools/bsp_survey.py <map.bsp> <out.txt> [cells=96]

For every column of the grid it finds the highest solid surface seen from the sky (world brushes and displacements,
sky brushes ignored) and the highest water surface above it. That is what lua/tw/sh_atlas.lua's World asks for in
game, so the same Lua runs on the same shape here. Static props are not read.
Output: one header line "w h cell minx miny", then one line per cell "z water" ("-" for no ground), row by row.
"""
import math
import struct, sys

SOLID, WINDOW, GRATE, WATER = 0x1, 0x2, 0x8, 0x20
SURF_SKY, SURF_SKY2D = 0x4, 0x2


class Bsp:
    def __init__(self, path):
        self.data = open(path, "rb").read()
        magic, self.version = struct.unpack_from("<4si", self.data, 0)
        assert magic == b"VBSP", "not a Source BSP"
        self.lumps = [struct.unpack_from("<iii", self.data, 8 + 16 * i)[:2] for i in range(64)]

    def lump(self, index, fmt):
        offset, length = self.lumps[index]
        raw = self.data[offset:offset + length]
        assert raw[:4] != b"LZMA", "compressed lump %d" % index
        size = struct.calcsize(fmt)
        return [struct.unpack_from(fmt, raw, i * size) for i in range(len(raw) // size)]


def load(path):
    b = Bsp(path)
    planes = b.lump(1, "<4fi")          # normal, dist, type
    texdata = b.lump(2, "<3f5i")
    texinfo = b.lump(6, "<16f2i")       # ..., flags, texdata
    brushes = b.lump(18, "<3i")         # firstside, numsides, contents
    sides = b.lump(19, "<HhhBB")        # plane, texinfo, dispinfo, bevel, thin
    nodes = b.lump(5, "<3i6h2Hh2x")
    leaf_fmt = "<i8h4Hh" + "2x" if b.version >= 20 else "<i8h4Hh24x2x"
    leaves = b.lump(10, leaf_fmt)
    leafbrushes = [v[0] for v in b.lump(17, "<H")]
    models = b.lump(14, "<9f3i")        # mins, maxs, origin, headnode, firstface, numfaces
    return b, planes, texdata, texinfo, brushes, sides, nodes, leaves, leafbrushes, models


def world_brushes(nodes, leaves, leafbrushes, head):
    """Brush indices of one model: the leaves under its head node."""
    out, stack = set(), [head]
    while stack:
        n = stack.pop()
        if n >= 0:
            stack.extend(nodes[n][1:3])
        else:
            leaf = leaves[-1 - n]
            first, count = leaf[11], leaf[12]  # firstleafbrush, numleafbrushes
            out.update(leafbrushes[first:first + count])
    return out


def displacements(b):
    """Triangles of every displacement surface."""
    verts = b.lump(3, "<3f")
    edges = b.lump(12, "<2H")
    surfedges = [v[0] for v in b.lump(13, "<i")]
    faces = b.lump(7, "<H2BihhhhBBBBifiiiiiHHI")
    infos_off, infos_len = b.lumps[26]
    dverts = b.lump(33, "<3fff")
    tris = []
    for i in range(infos_len // 176):
        start = struct.unpack_from("<3f", b.data, infos_off + i * 176)
        vstart, _tstart, power = struct.unpack_from("<3i", b.data, infos_off + i * 176 + 12)
        mapface = struct.unpack_from("<H", b.data, infos_off + i * 176 + 36)[0]
        face = faces[mapface]
        first, count = face[3], face[4]
        if count != 4:
            continue
        corners = []
        for k in range(first, first + count):
            se = surfedges[k]
            corners.append(verts[edges[se][0]] if se >= 0 else verts[edges[-se][1]])
        near = min(range(4), key=lambda c: sum((corners[c][j] - start[j]) ** 2 for j in range(3)))
        c = corners[near:] + corners[:near]
        n = (1 << power) + 1
        grid = []
        for row in range(n):
            t = row / (n - 1)
            left = [c[0][j] + (c[1][j] - c[0][j]) * t for j in range(3)]
            right = [c[3][j] + (c[2][j] - c[3][j]) * t for j in range(3)]
            line = []
            for col in range(n):
                s = col / (n - 1)
                dv = dverts[vstart + row * n + col]
                line.append([left[j] + (right[j] - left[j]) * s + dv[j] * dv[3] for j in range(3)])
            grid.append(line)
        for row in range(n - 1):
            for col in range(n - 1):
                a, bb, cc, d = grid[row][col], grid[row + 1][col], grid[row + 1][col + 1], grid[row][col + 1]
                if (row * n + col) % 2 == 1:  # the engine flips the diagonal square by square
                    tris.append((a, bb, d))
                    tris.append((d, bb, cc))
                else:
                    tris.append((a, bb, cc))
                    tris.append((a, cc, d))
    return tris


def spawn(b):
    """Where a player appears: the first spawn entity in the entity lump."""
    off, length = b.lumps[0]
    text = b.data[off:off + length].decode("latin-1")
    for block in text.split("}"):
        if '"info_player_' in block:
            for line in block.split("\n"):
                if line.startswith('"origin"'):
                    return [float(v) for v in line.split('"')[3].split()]
    return [0.0, 0.0, 0.0]


def survey(path, cells=96):
    b, planes, texdata, texinfo, brushes, sides, nodes, leaves, leafbrushes, models = load(path)
    solid, water, skies = [], [], []
    for i in world_brushes(nodes, leaves, leafbrushes, models[0][9]):
        first, num, contents = brushes[i]
        if not contents & (SOLID | WINDOW | GRATE | WATER):
            continue
        halves, sky = [], False
        for plane, ti, _disp, bevel, _thin in sides[first:first + num]:
            if 0 <= ti < len(texinfo) and texinfo[ti][16] & (SURF_SKY | SURF_SKY2D):
                sky = True
            if not bevel:
                halves.append(planes[plane][:4])
        lo, hi = [-32768.0, -32768.0], [32768.0, 32768.0]
        for nx, ny, nz, d in halves:  # axial sides give the brush's footprint
            if abs(nx) == 1 and ny == 0 and nz == 0:
                if nx > 0: hi[0] = min(hi[0], d)
                else: lo[0] = max(lo[0], -d)
            if abs(ny) == 1 and nx == 0 and nz == 0:
                if ny > 0: hi[1] = min(hi[1], d)
                else: lo[1] = max(lo[1], -d)
        group = skies if sky else water if contents & WATER and not contents & SOLID else solid
        group.append((lo, hi, halves))
    tris = displacements(b)

    def interval(halves, x, y):
        """Where the vertical line through (x, y) is inside the brush, or None."""
        low, high = -1e9, 1e9
        for nx, ny, nz, d in halves:
            rest = d - nx * x - ny * y
            if nz > 1e-6: high = min(high, rest / nz)
            elif nz < -1e-6: low = max(low, rest / nz)
            elif rest < -0.01: return None
        return (low, high) if low <= high else None

    # The playable room lies under the sky over a player spawn; the sealing shell and a 3D skybox room lie above it.
    sx, sy, sz = spawn(b)
    over = [iv[0] for lo, hi, halves in skies if lo[0] <= sx <= hi[0] and lo[1] <= sy <= hi[1]
            for iv in [interval(halves, sx, sy)] if iv and iv[0] > sz]
    ceiling = min(over) if over else 32768.0

    top = ceiling - 2  # sv_atlas.lua starts its traces here

    def raster(x0, y0, cell, w, h):
        """What a downward world trace from `top` finds at each point (x0 + gx*cell, y0 + gy*cell):
        ground height and water height, None where the trace starts in solid, meets sky or meets nothing."""
        ground, wet = [None] * (w * h), [None] * (w * h)
        blocked, sky_top = bytearray(w * h), bytearray(w * h)

        def points(lo, hi):
            return (range(max(0, int((lo[0] - x0) / cell) - 1), min(w, int((hi[0] - x0) / cell) + 2)),
                    range(max(0, int((lo[1] - y0) / cell) - 1), min(h, int((hi[1] - y0) / cell) + 2)))

        def put(i, z, sky):
            if ground[i] is None or z > ground[i]:
                ground[i], sky_top[i] = z, sky

        for group, sky, water_group in ((solid, 0, False), (skies, 1, False), (water, 0, True)):
            for lo, hi, halves in group:
                rx, ry = points(lo, hi)
                for gy in ry:
                    for gx in rx:
                        iv = interval(halves, x0 + gx * cell, y0 + gy * cell)
                        if not iv:
                            continue
                        i = gy * w + gx
                        if water_group:
                            if iv[1] < top and (wet[i] is None or iv[1] > wet[i]):
                                wet[i] = iv[1]
                        elif iv[0] <= top <= iv[1]:
                            blocked[i] = 1
                        elif iv[1] < top:
                            put(i, iv[1], sky)

        for a, bb, c in tris:
            den = (bb[1] - c[1]) * (a[0] - c[0]) + (c[0] - bb[0]) * (a[1] - c[1])
            if abs(den) < 1e-6:
                continue
            rx, ry = points((min(a[0], bb[0], c[0]), min(a[1], bb[1], c[1])), (max(a[0], bb[0], c[0]), max(a[1], bb[1], c[1])))
            for gy in ry:
                y = y0 + gy * cell
                for gx in rx:
                    x = x0 + gx * cell
                    u = ((bb[1] - c[1]) * (x - c[0]) + (c[0] - bb[0]) * (y - c[1])) / den
                    v = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / den
                    t = 1 - u - v
                    if u >= -1e-4 and v >= -1e-4 and t >= -1e-4:
                        z = u * a[2] + v * bb[2] + t * c[2]
                        if z < top:
                            put(gy * w + gx, z, 0)

        for i in range(w * h):
            if blocked[i] or sky_top[i]:
                ground[i] = None
            if ground[i] is None or wet[i] is None or wet[i] <= ground[i] + 8:
                wet[i] = None
        return ground, wet

    # The same coarse pass and fine grid as Survey() in sv_atlas.lua, so both see the same map. The engine reports world
    # bounds one unit wider than the model lump holds, and every sample point hangs from them.
    mins, maxs = [v - 1 for v in models[0][0:3]], [v + 1 for v in models[0][3:6]]
    coarse = max(maxs[0] - mins[0], maxs[1] - mins[1]) / 64

    def steps(lo, hi):
        out = []
        while lo + coarse / 2 + len(out) * coarse <= hi:
            out.append(lo + coarse / 2 + len(out) * coarse)
        return out

    px, py = steps(mins[0], maxs[0]), steps(mins[1], maxs[1])
    found, _ = raster(px[0], py[0], coarse, len(px), len(py))
    xs = sorted(px[i % len(px)] for i, z in enumerate(found) if z is not None)
    ys = sorted(py[i // len(px)] for i, z in enumerate(found) if z is not None)
    skip = len(xs) // 200
    minx, maxx = xs[skip] - coarse / 2, xs[-1 - skip] + coarse / 2
    miny, maxy = ys[skip] - coarse / 2, ys[-1 - skip] + coarse / 2
    cell = max(maxx - minx, maxy - miny) / cells
    w = min(int(math.ceil((maxx - minx) / cell)), cells)
    h = min(int(math.ceil((maxy - miny) / cell)), cells)
    ground, wet = raster(minx + cell / 2, miny + cell / 2, cell, w, h)
    return w, h, cell, minx, miny, ground, wet


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    w, h, cell, minx, miny, ground, wet = survey(sys.argv[1], int(sys.argv[3]) if len(sys.argv) > 3 else 96)
    with open(sys.argv[2], "w", newline="\n") as out:
        out.write("%d %d %.3f %.3f %.3f\n" % (w, h, cell, minx, miny))
        for z, wz in zip(ground, wet):
            if z is None:
                out.write("- 0\n")
            elif wz is not None and wz > z + 8:
                out.write("%d 1\n" % round(wz))
            else:
                out.write("%d 0\n" % round(z))
    known = [z for z in ground if z is not None]
    print("%dx%d cells of %.1f u; ground in %d, z %.0f..%.0f, water %d" % (
        w, h, cell, len(known), min(known), max(known), sum(1 for z, wz in zip(ground, wet) if wz is not None and z is not None and wz > z + 8)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
