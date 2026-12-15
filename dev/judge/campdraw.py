"""Draws camps from a campdump.lua file: per side, the whole settlement and its HQ close up.

    python dev/judge/campdraw.py <camps_N.txt> <out prefix>

Geometry only (piece boxes, a flat grid for scale): no textures, props or terrain. It is not a screenshot.
"""
import json, math, sys
from PIL import Image, ImageDraw

W, H = 1200, 800
YAW, PITCH = math.radians(35), math.radians(32)
FACES = [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
TINT = {"hq": (196, 154, 98), "walls": (150, 150, 140)}
OTHER = (128, 146, 120)


def project(p):
    x, y, z = p
    u = x * math.cos(YAW) - y * math.sin(YAW)
    d = x * math.sin(YAW) + y * math.cos(YAW)  # away from the viewer
    return u, z * math.cos(PITCH) + d * math.sin(PITCH), d * math.cos(PITCH) - z * math.sin(PITCH)


def draw(rows, title, out):
    pts = [c for r in rows for p in r["pieces"] for c in p]
    if not pts:
        return False
    flat = [project(c) for c in pts]
    lo = [min(f[i] for f in flat) for i in (0, 1)]
    hi = [max(f[i] for f in flat) for i in (0, 1)]
    k = min((W - 80) / max(hi[0] - lo[0], 1), (H - 100) / max(hi[1] - lo[1], 1))
    mid = [(lo[i] + hi[i]) / 2 for i in (0, 1)]
    at = lambda f: (W / 2 + (f[0] - mid[0]) * k, H / 2 + 20 - (f[1] - mid[1]) * k)
    img = Image.new("RGB", (W, H), (214, 222, 230))
    g = ImageDraw.Draw(img)
    floor = min(c[2] for c in pts)
    xs, ys = [c[0] for c in pts], [c[1] for c in pts]
    step = 200  # about 3.8 m
    x0, x1 = (min(xs) // step) * step, (max(xs) // step + 1) * step
    y0, y1 = (min(ys) // step) * step, (max(ys) // step + 1) * step
    for x in range(int(x0), int(x1) + 1, step):
        g.line([at(project((x, y0, floor))), at(project((x, y1, floor)))], fill=(180, 188, 196))
    for y in range(int(y0), int(y1) + 1, step):
        g.line([at(project((x0, y, floor))), at(project((x1, y, floor)))], fill=(180, 188, 196))
    faces = []
    for r in rows:
        tint = TINT.get(r["kind"], OTHER)
        for p in r["pieces"]:
            v = [project(c) for c in p]
            for n, f in enumerate(FACES):
                shade = (0.6, 1.1, 0.95, 0.75, 0.95, 0.75)[n]
                faces.append((sum(v[i][2] for i in f) / 4, [at(v[i]) for i in f], tuple(min(255, int(c * shade)) for c in tint)))
    for _, poly, colour in sorted(faces, key=lambda t: -t[0]):
        g.polygon(poly, fill=colour, outline=(60, 60, 60))
    g.text((16, 12), title + "   (drawn from piece boxes, grid 3.8 m)", fill=(20, 20, 20))
    img.save(out)
    return True


def main(path, prefix):
    data = json.load(open(path, encoding="utf-8"))
    rows = [r for r in data["rows"] if r.get("pieces")]
    made = []
    for side in sorted({r["side"] for r in rows}):
        mine = [r for r in rows if r["side"] == side]
        name = "".join(c for c in side if c.isalnum()) or "side"
        kinds = ", ".join(sorted({r["kind"] for r in mine}))
        for view, pick in (("wide", mine), ("hq", [r for r in mine if r["kind"] == "hq"])):
            out = f"{prefix}_{name}_{view}.png"
            if draw(pick, f"{data['map']}  {side}  {view}: {kinds if view == 'wide' else 'hq'}", out):
                made.append(out)
    print("\n".join(made) or "nothing built yet")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
