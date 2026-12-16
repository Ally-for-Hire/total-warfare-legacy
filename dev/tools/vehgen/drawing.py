"""Three-view engineering drawing of real-family vehicles (dev/tools/real.lua json): side, front and top at one scale,
with dimensions, and the 3D view built from the same outlines. python dev/tools/drawing.py in.json out.png [index ...]"""
import json
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, __file__.replace("\\", "/").rsplit("/", 2)[0])  # dev/tools, for concept.py
import concept

PAPER, INK, FAINT = (22, 60, 112), (228, 238, 252), (96, 136, 190)
M = 39.3701
SS = 2  # supersampling


def normal(c):
    n = np.zeros(3)
    for i, p in enumerate(c):
        q = c[(i + 1) % len(c)]
        n += ((p[1] - q[1]) * (p[2] + q[2]), (p[2] - q[2]) * (p[0] + q[0]), (p[0] - q[0]) * (p[1] + q[1]))
    return n / (np.linalg.norm(n) or 1)


def view(faces, axes, scale, pad=6):
    """axes(p) -> (right, up, toward the eye). Hidden lines removed. Returns the image and the bounds."""
    pts = [[axes(p) for p in f["c"]] for f in faces]
    flat = np.array([q for f in pts for q in f])
    x0, y0 = flat[:, 0].min(), flat[:, 1].min()
    x1, y1 = flat[:, 0].max(), flat[:, 1].max()
    k = scale * SS
    w, h = int((x1 - x0) * k) + 2 * pad * SS, int((y1 - y0) * k) + 2 * pad * SS
    screen = [[((q[0] - x0) * k + pad * SS, h - pad * SS - (q[1] - y0) * k, q[2]) for q in f] for f in pts]
    depth = np.full((h, w), -1e18)
    part = np.zeros((h, w), dtype=np.int32)
    face_normal = np.zeros((h, w, 3))
    for f, s in zip(faces, screen):
        n = normal(f["c"])
        for i in range(1, len(s) - 1):
            a, b, c = s[0], s[i], s[i + 1]
            det = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
            if abs(det) < 1e-9:
                continue
            lo = (max(0, int(min(a[0], b[0], c[0]))), max(0, int(min(a[1], b[1], c[1]))))
            hi = (min(w - 1, int(max(a[0], b[0], c[0])) + 1), min(h - 1, int(max(a[1], b[1], c[1])) + 1))
            if hi[0] <= lo[0] or hi[1] <= lo[1]:
                continue
            gx, gy = np.meshgrid(np.arange(lo[0], hi[0] + 1) + 0.5, np.arange(lo[1], hi[1] + 1) + 0.5)
            l1 = ((b[1] - c[1]) * (gx - c[0]) + (c[0] - b[0]) * (gy - c[1])) / det
            l2 = ((c[1] - a[1]) * (gx - c[0]) + (a[0] - c[0]) * (gy - c[1])) / det
            l3 = 1 - l1 - l2
            z = l1 * a[2] + l2 * b[2] + l3 * c[2]
            box = (slice(lo[1], hi[1] + 1), slice(lo[0], hi[0] + 1))
            take = (l1 >= -1e-6) & (l2 >= -1e-6) & (l3 >= -1e-6) & (z > depth[box])
            depth[box][take] = z[take]
            part[box][take] = f.get("q", 1)
            face_normal[box][take] = n
    # a line only where the eye sees one: another part, a real fold in the surface, or a step in depth
    line = np.zeros((h, w), dtype=bool)
    for axis in (0, 1):
        other_part = np.roll(part, 1, axis)
        fold = np.abs((face_normal * np.roll(face_normal, 1, axis)).sum(axis=2)) < 0.93
        step = np.abs(depth - np.roll(depth, 1, axis)) > 2.5
        line |= (part != other_part) | ((part > 0) & (other_part > 0) & (fold | step))
    grown = line.copy()
    grown[1:, :] |= line[:-1, :]
    grown[:, 1:] |= line[:, :-1]
    pixels = np.empty((h, w, 3), dtype=np.uint8)
    pixels[:] = PAPER
    pixels[grown] = INK
    image = Image.fromarray(pixels)
    return image.resize((w // SS, h // SS), Image.LANCZOS), (x0, y0, x1, y1)


def dimension(pen, font, a, b, text, vertical=False):
    pen.line([a, b], fill=FAINT, width=1)
    for p in (a, b):
        pen.line([(p[0] - 5, p[1]), (p[0] + 5, p[1])] if vertical else [(p[0], p[1] - 5), (p[0], p[1] + 5)], fill=INK, width=1)
    mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    wide = pen.textlength(text, font=font)
    at = (mid[0] + 8, mid[1] - 9) if vertical else (mid[0] - wide / 2, mid[1] - 9)
    pen.rectangle([at[0] - 3, at[1] - 1, at[0] + wide + 3, at[1] + 18], fill=PAPER)
    pen.text(at, text, fill=INK, font=font)


def sheet(v):
    faces = v["faces"]
    scale = 92 / M  # pixels per inch, the same in all three views
    side, sb = view(faces, lambda p: (p[2], p[1], -p[0]), scale)
    front, fb = view(faces, lambda p: (p[0], p[1], p[2]), scale)
    top, tb = view(faces, lambda p: (p[2], p[0], p[1]), scale)
    width = 60 + side.width + 90 + max(front.width, 460) + 40
    height = 90 + max(side.height, front.height) + 80 + max(top.height, 330) + 70
    out = Image.new("RGB", (width, height), PAPER)
    pen = ImageDraw.Draw(out)
    for x in range(0, width, 46):
        pen.line([(x, 0), (x, height)], fill=(28, 68, 122), width=1)
    for y in range(0, height, 46):
        pen.line([(0, y), (width, y)], fill=(28, 68, 122), width=1)
    try:
        big, font = ImageFont.truetype("consolab.ttf", 30), ImageFont.truetype("consola.ttf", 17)
    except OSError:
        big = font = ImageFont.load_default()
    pen.text((40, 22), v["label"].upper(), fill=INK, font=big)
    pen.text((40, 58), v.get("note", ""), fill=FAINT, font=font)
    base = 100 + max(side.height, front.height)  # side and front stand on one ground line
    fx = 60 + side.width + 90
    out.paste(side, (60, base - side.height))
    out.paste(front, (fx, base - front.height))
    pen.line([(40, base - 5), (width - 30, base - 5)], fill=FAINT, width=1)
    for x, text in ((60, "SIDE"), (fx, "FRONT")):
        pen.text((x, base + 40), text, fill=FAINT, font=font)
    dimension(pen, font, (66, base + 18), (54 + side.width, base + 18), "%.2f m overall" % ((sb[2] - sb[0]) / M))
    dimension(pen, font, (fx + 6, base + 18), (fx + front.width - 6, base + 18), "%.2f m" % ((fb[2] - fb[0]) / M))
    roof = v["roof"] * M
    ry = base - 6 - (roof - sb[1]) * scale
    dimension(pen, font, (34, ry), (34, base - 5), "%.2f" % v["roof"], vertical=True)
    ty = base + 80
    out.paste(top, (60, ty))
    pen.text((60, ty + top.height + 34), "TOP", fill=FAINT, font=font)
    hull = v["hull"] * M
    hx = 66 + (0 - sb[0]) * scale
    dimension(pen, font, (hx, ty + top.height + 14), (hx + hull * scale, ty + top.height + 14), "%.2f m hull" % v["hull"])
    iso = concept.draw_view(faces, (-0.8, 0.5, 0.75), max(front.width, 460), max(top.height + 40, 330))
    out.paste(iso, (fx, ty))
    return out


def main():
    vehicles = json.load(open(sys.argv[1]))
    wanted = [int(a) for a in sys.argv[3:]] or range(len(vehicles))
    sheets = [sheet(vehicles[i]) for i in wanted]
    out = Image.new("RGB", (max(s.width for s in sheets), sum(s.height for s in sheets) + 6 * (len(sheets) - 1)), PAPER)
    y = 0
    for s in sheets:
        out.paste(s, (0, y))
        y += s.height + 6
    out.save(sys.argv[2])
    print(sys.argv[2], out.size)


if __name__ == "__main__":
    main()
