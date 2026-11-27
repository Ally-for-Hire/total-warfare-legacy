"""How alike generated vehicles look (VEHICLE_GEN.md item 8): each design's faces become three silhouettes (side, top,
front); two designs are as alike as their silhouettes overlap (intersection over union, the three views averaged).
A pair too alike means the genome lacks a dimension; the mean is the number the loop can chase down.

    luajit dev/tools/render_tanks.lua tanks.json tank 2 1-40
    python dev/tools/variety.py tanks.json [pairs=5]
"""
import json
import sys

from PIL import Image, ImageChops, ImageDraw

# the frame: x right, y up, z forward, in game units; each view keeps two axes, one pixel a unit
VIEWS = {"side": (2, 1), "top": (2, 0), "front": (0, 1)}
SPAN = {0: (-120, 120), 1: (-100, 130), 2: (-260, 260)}


def silhouettes(vehicle):
    masks = {}
    for name, (across, up) in VIEWS.items():
        (a0, a1), (u0, u1) = SPAN[across], SPAN[up]
        mask = Image.new("1", (a1 - a0, u1 - u0), 0)
        draw = ImageDraw.Draw(mask)
        for face in vehicle["faces"]:
            draw.polygon([(p[across] - a0, u1 - p[up]) for p in face["c"]], fill=1)
        masks[name] = mask
    return masks


def lit(mask):
    return mask.histogram()[-1]


def alike(a, b):
    total = 0
    for name in VIEWS:
        both, either = lit(ImageChops.logical_and(a[name], b[name])), lit(ImageChops.logical_or(a[name], b[name]))
        total += both / either if either else 1
    return total / len(VIEWS)


def main(path, shown=5):
    vehicles = json.load(open(path, encoding="utf-8"))
    masks = [silhouettes(v) for v in vehicles]
    pairs = []
    for i in range(len(vehicles)):
        for j in range(i + 1, len(vehicles)):
            pairs.append((alike(masks[i], masks[j]), vehicles[i]["seed"], vehicles[j]["seed"]))
    if not pairs:
        print("need two vehicles or more")
        return
    pairs.sort(reverse=True)
    mean = sum(p[0] for p in pairs) / len(pairs)
    print(f"{len(vehicles)} vehicles, {len(pairs)} pairs: mean likeness {mean:.3f} (1 is the same silhouette)")
    for score, a, b in pairs[:shown]:
        print(f"  seeds {a} and {b}: {score:.3f}")


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 5)
