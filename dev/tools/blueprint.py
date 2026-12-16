"""The engineering drawing of a blueprint (dev/tools/blueprint.lua): python dev/tools/blueprint.py in.json out.png
Side, front and top views in hidden-line, dimensioned in metres, the components laid out inside them, and a score for
every problem the specification states."""
import json
import math
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H = 2200, 1800
PAPER, LINE, FAINT, DIM, TEXT = (18, 52, 92), (228, 240, 250), (86, 130, 176), (255, 214, 120), (228, 240, 250)
PARTS = {"engine": (255, 170, 90), "cooling": (214, 140, 90), "gearbox": (200, 160, 110), "fuel": (230, 215, 110), "magazine": (255, 105, 105),
         "ready": (255, 105, 105), "troops": (130, 220, 150), "cargo": (170, 170, 170), "basket": (150, 160, 190), "gun": (200, 200, 220)}
CREW = (120, 235, 160)
IN = 0.0254


def font(size, bold=False):
    try:
        return ImageFont.truetype("consolab.ttf" if bold else "consola.ttf", size)
    except OSError:
        return ImageFont.load_default()


def normal(c):
    n = [0.0, 0.0, 0.0]
    for i, p in enumerate(c):
        q = c[(i + 1) % len(c)]
        n[0] += (p[1] - q[1]) * (p[2] + q[2])
        n[1] += (p[2] - q[2]) * (p[0] + q[0])
        n[2] += (p[0] - q[0]) * (p[1] + q[1])
    length = math.sqrt(sum(v * v for v in n)) or 1.0
    return [v / length for v in n]


class View:
    """One orthographic view: `u`, `v` map a point to paper inches (right, up), `d` is depth toward the eye."""

    def __init__(self, u, v, d):
        self.u, self.v, self.d = u, v, d

    def place(self, scale, left, bottom, points):
        self.scale = scale
        self.u0 = min(self.u(p) for p in points)
        self.v0 = min(self.v(p) for p in points)
        self.left, self.bottom = left, bottom

    def at(self, p):
        return (self.left + (self.u(p) - self.u0) * self.scale, self.bottom - (self.v(p) - self.v0) * self.scale)

    def draw(self, pen, faces, size):
        w, h = size
        depth = np.full((h, w), -1e18)
        for face in faces:
            s = [self.at(p) + (self.d(p),) for p in face["c"]]
            for i in range(1, len(s) - 1):
                a, b, c = s[0], s[i], s[i + 1]
                det = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
                if abs(det) < 1e-9:
                    continue
                x0, x1 = max(0, int(min(a[0], b[0], c[0]))), min(w - 1, int(max(a[0], b[0], c[0])) + 1)
                y0, y1 = max(0, int(min(a[1], b[1], c[1]))), min(h - 1, int(max(a[1], b[1], c[1])) + 1)
                if x1 <= x0 or y1 <= y0:
                    continue
                gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
                l1 = ((b[1] - c[1]) * (gx - c[0]) + (c[0] - b[0]) * (gy - c[1])) / det
                l2 = ((c[1] - a[1]) * (gx - c[0]) + (a[0] - c[0]) * (gy - c[1])) / det
                l3 = 1 - l1 - l2
                inside = (l1 >= -1e-6) & (l2 >= -1e-6) & (l3 >= -1e-6)
                z = l1 * a[2] + l2 * b[2] + l3 * c[2]
                region = depth[y0:y1 + 1, x0:x1 + 1]
                take = inside & (z > region)
                region[take] = z[take]
        edges = {}
        normals = [normal(f["c"]) for f in faces]
        key = lambda p: (round(p[0], 1), round(p[1], 1), round(p[2], 1))
        for index, f in enumerate(faces):
            for i, p in enumerate(f["c"]):
                edges.setdefault(tuple(sorted((key(p), key(f["c"][(i + 1) % len(f["c"])])))), []).append((index, p, f["c"][(i + 1) % len(f["c"])]))
        for shared in edges.values():
            first, p, q = shared[0]
            if len(shared) > 1 and all(abs(sum(a * b for a, b in zip(normals[first], normals[o]))) > 0.93 for o, _, _ in shared):
                continue
            a, b = self.at(p) + (self.d(p),), self.at(q) + (self.d(q),)
            steps = max(2, int(math.hypot(b[0] - a[0], b[1] - a[1]) / 4))
            run = []
            colour = FAINT if faces[first]["d"] else LINE
            for s in range(steps + 1):
                t = s / steps
                x, y, z = (a[k] + (b[k] - a[k]) * t for k in range(3))
                xi, yi = int(x), int(y)
                if 0 <= xi < w and 0 <= yi < h and z >= depth[yi, xi] - 2.5:
                    run.append((x, y))
                else:
                    if len(run) > 1:
                        pen.line(run, fill=colour, width=2 if colour == LINE else 1)
                    run = []
            if len(run) > 1:
                pen.line(run, fill=colour, width=2 if colour == LINE else 1)


def dashed(pen, a, b, colour, dash=9):
    length = math.hypot(b[0] - a[0], b[1] - a[1])
    for i in range(0, int(length / dash), 2):
        t0, t1 = i * dash / length, min(1, (i + 1) * dash / length)
        pen.line([(a[0] + (b[0] - a[0]) * t0, a[1] + (b[1] - a[1]) * t0), (a[0] + (b[0] - a[0]) * t1, a[1] + (b[1] - a[1]) * t1)], fill=colour, width=2)


def dimension(pen, a, b, offset, label, vertical=False):
    ax, ay, bx, by = a[0], a[1], b[0], b[1]
    if vertical:
        x = min(ax, bx) - offset
        pen.line([(ax - 6, ay), (x - 8, ay)], fill=DIM)
        pen.line([(bx - 6, by), (x - 8, by)], fill=DIM)
        pen.line([(x, ay), (x, by)], fill=DIM, width=2)
        for y, s in ((ay, -1), (by, 1)):
            pen.polygon([(x, y), (x - 5, y + s * 14), (x + 5, y + s * 14)], fill=DIM)
        pen.text((x - 12, (ay + by) / 2), label, fill=DIM, font=font(22), anchor="rm")
    else:
        y = max(ay, by) + offset
        pen.line([(ax, ay + 6), (ax, y + 8)], fill=DIM)
        pen.line([(bx, by + 6), (bx, y + 8)], fill=DIM)
        pen.line([(ax, y), (bx, y)], fill=DIM, width=2)
        for x, s in ((ax, 1), (bx, -1)):
            pen.polygon([(x, y), (x + s * 14, y - 5), (x + s * 14, y + 5)], fill=DIM)
        pen.text(((ax + bx) / 2, y + 8), label, fill=DIM, font=font(22), anchor="mt")


def main():
    data = json.load(open(sys.argv[1]))
    faces = data["faces"]
    body = [p for f in faces if not f["d"] for p in f["c"]]
    every = [p for f in faces for p in f["c"]]
    span = lambda i, pts: max(p[i] for p in pts) - min(p[i] for p in pts)
    long, wide, high = span(2, every), span(0, every), max(p[1] for p in body) - data["ground"]
    scale = min(1360 / long, 520 / max(1, wide), 330 / max(1, high), 620 / max(1, wide))
    side = View(lambda p: p[2], lambda p: p[1], lambda p: p[0])
    top = View(lambda p: p[2], lambda p: p[0], lambda p: p[1])
    front = View(lambda p: p[0], lambda p: p[1], lambda p: p[2])
    side.place(scale, 130, 560, every)
    top.place(scale, 130, 1270, every)
    front.place(scale, 1580, 560, every)
    sheet = Image.new("RGB", (W, H), PAPER)
    pen = ImageDraw.Draw(sheet)
    for x in range(0, W, 40):
        pen.line([(x, 0), (x, H)], fill=(24, 61, 104))
    for y in range(0, H, 40):
        pen.line([(0, y), (W, y)], fill=(24, 61, 104))
    pen.rectangle([20, 20, W - 21, H - 21], outline=LINE, width=3)
    for view in (side, top, front):
        view.draw(pen, faces, (W, H))
    # the components inside, dashed, on the side and top views
    labelled = set()
    for part in data["parts"]:
        colour = PARTS.get(part["name"], CREW)
        lo, hi = part["min"], part["max"]
        for view, i, j in ((side, 2, 1), (top, 2, 0)):
            corners = []
            for u, v in ((lo[i], lo[j]), (hi[i], lo[j]), (hi[i], hi[j]), (lo[i], hi[j])):
                p = [0.0, 0.0, 0.0]
                p[i], p[j] = u, v
                corners.append(view.at(p))
            for k in range(4):
                dashed(pen, corners[k], corners[(k + 1) % 4], colour)
            if view is top and part["name"] != "basket" and (part["name"], part["turret"]) not in labelled:
                labelled.add((part["name"], part["turret"]))
                cx, cy = sum(c[0] for c in corners) / 4, sum(c[1] for c in corners) / 4
                pen.text((cx, cy), part["name"], fill=colour, font=font(18, True), anchor="mm", stroke_width=3, stroke_fill=PAPER)
    ground = side.at((0, data["ground"], min(p[2] for p in every)))[1]
    pen.line([(90, ground), (1530, ground)], fill=DIM, width=2)
    for x in range(100, 1520, 26):
        pen.line([(x, ground + 2), (x - 14, ground + 16)], fill=FAINT)
    zs = [p[2] for p in body]
    dimension(pen, side.at((0, data["ground"], min(zs))), side.at((0, data["ground"], max(zs))), 34, "%.2f m" % ((max(zs) - min(zs)) * IN))
    dimension(pen, side.at((0, max(p[1] for p in body), min(zs))), side.at((0, data["ground"], min(zs))), 46, "%.2f m" % (high * IN), True)
    xs = [p[0] for p in every]
    dimension(pen, front.at((min(xs), data["ground"], 0)), front.at((max(xs), data["ground"], 0)), 34, "%.2f m" % (wide * IN))
    pen.text((130, 140), "SIDE", fill=TEXT, font=font(24, True))
    pen.text((1580, 140), "FRONT", fill=TEXT, font=font(24, True))
    pen.text((130, 660), "TOP AND LAYOUT", fill=TEXT, font=font(24, True))
    pen.text((50, 40), data["name"].replace("_", " ").upper(), fill=TEXT, font=font(54, True))
    pen.text((50, 100), "%.1f t   %s   %s on %s" % (data["mass"], data["gun"], data["engine"], data["gear"]), fill=TEXT, font=font(24))
    # the scorecard
    x, y = 1580, 680
    pen.rectangle([x - 20, y - 20, W - 40, 1520], outline=LINE, width=2)
    pen.text((x, y), "HOW WELL IT SOLVES THE BRIEF", fill=TEXT, font=font(24, True))
    pen.text((x, y + 40), "%.0f%%" % (data["score"] * 100), fill=DIM, font=font(72, True))
    pen.text((x + 190, y + 56), "best of %d designs\nfirst try scored %.0f%%" % (data["tries"], data["first"] * 100), fill=TEXT, font=font(19))
    y += 140
    step = (1500 - y) // max(1, len(data["scores"]))
    step = min(70, step)
    tight = step < 58
    for row in data["scores"]:
        share = row["score"]
        colour = (110, 220, 140) if share >= 0.9 else (240, 205, 90) if share >= 0.65 else (240, 110, 100)
        pen.text((x, y), row["problem"], fill=TEXT, font=font(20, True))
        pen.text((W - 56, y), "%.0f%%" % (share * 100), fill=colour, font=font(20, True), anchor="ra")
        # a long scorecard keeps one line of detail and a thin bar, so rows never run into each other
        bar = y + (23 if tight else 25)
        thick = 3 if tight else 8
        pen.rectangle([x, bar, W - 56, bar + thick], outline=FAINT)
        pen.rectangle([x, bar, x + (W - 56 - x) * share, bar + thick], fill=colour)
        pen.text((x, bar + thick + 1), "asked %s, got %s" % (row["asked"], row["got"]), fill=(160, 195, 225), font=font(13 if tight else 16))
        y += step
    # the search, one bar a design
    best = 0
    pen.text((130, 1410), "SEARCH: every design tried, and the best so far", fill=TEXT, font=font(18, True))
    n = len(data["history"])
    points = []
    for i, value in enumerate(data["history"]):
        best = max(best, value)
        bx = 130 + i * 1360 / n
        pen.rectangle([bx, 1510 - value * 80, bx + 1360 / n - 4, 1510], fill=FAINT)
        points.append((bx + 680 / n, 1510 - best * 80))
    pen.line(points, fill=DIM, width=3)
    if data.get("why"):
        pen.text((130, 1585), "WHY IT LOOKS LIKE THIS", fill=TEXT, font=font(24, True))
        for i, line in enumerate(data["why"]):
            pen.text((130, 1625 + i * 31), line, fill=DIM, font=font(23))
    sheet.save(sys.argv[2])
    print(sys.argv[2], sheet.size)


if __name__ == "__main__":
    main()
