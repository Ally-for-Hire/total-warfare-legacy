"""Draws views of a vehicle from its faces; used by dev/tools/vehgen/drawing.py: python dev/tools/concept.py in.json out.png [cols]
Each cell: a three-quarter view above a side view, flat shaded, drawn with a depth buffer."""
import json
import math
import sys

from PIL import Image, ImageDraw, ImageFont

CELL_W, VIEW_H, SIDE_H, SCALE = 560, 330, 200, 2
LIGHT = (0.45, 0.8, 0.4)
BACKGROUND = (210, 214, 208)


def unit(v):
    n = math.sqrt(sum(c * c for c in v)) or 1.0
    return tuple(c / n for c in v)


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def draw_view(faces, toward, width, height):
    """Orthographic, looking from `toward` at the vehicle, per-pixel depth."""
    import numpy as np
    w, h = width * SCALE, height * SCALE
    view = unit(toward)
    right = unit(cross((0, 1, 0), view))
    up = cross(view, right)
    points = [p for f in faces for p in f["c"]]
    xs, ys = [dot(p, right) for p in points], [dot(p, up) for p in points]
    scale = min((w - 30) / (max(xs) - min(xs)), (h - 30) / (max(ys) - min(ys)))
    cx, cy = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
    image = np.zeros((h, w, 3), dtype=np.uint8)
    image[:] = BACKGROUND
    depth = np.full((h, w), -1e18)
    light = unit(LIGHT)
    floor_y = min(p[1] for p in points)
    for face in faces:
        corners = face["c"]
        screen = [((dot(p, right) - cx) * scale + w / 2, h / 2 - (dot(p, up) - cy) * scale, dot(p, view)) for p in corners]
        n = [0.0, 0.0, 0.0]
        for i, p in enumerate(corners):
            q = corners[(i + 1) % len(corners)]
            n[0] += (p[1] - q[1]) * (p[2] + q[2])
            n[1] += (p[2] - q[2]) * (p[0] + q[0])
            n[2] += (p[0] - q[0]) * (p[1] + q[1])
        n = unit(n)
        if dot(n, view) < 0:
            n = tuple(-c for c in n)
        # sky from above, a warm key from the front quarter, and a cool fill so no side goes black
        sky = 0.5 + 0.5 * n[1]
        key = max(0.0, dot(n, light))
        fill = max(0.0, dot(n, unit((-1.0, 0.1, -0.2))))
        shade = 0.55 + 0.35 * sky + 0.55 * key + 0.18 * fill
        colour = [min(255, int(c * shade)) for c in face["p"]]
        low = floor_y
        for i in range(1, len(screen) - 1):
            a, b, c = screen[0], screen[i], screen[i + 1]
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
            # the lower a surface sits the less sky reaches it
            hy = l1 * corners[0][1] + l2 * corners[i][1] + l3 * corners[i + 1][1]
            ao = np.clip(0.72 + 0.28 * (hy - low) / 45.0, 0.72, 1.0)
            image[y0:y1 + 1, x0:x1 + 1][take] = (np.array(colour)[None, None, :] * ao[:, :, None])[take]
    out = Image.fromarray(image)
    pen = ImageDraw.Draw(out)
    # only real creases get a line: an edge shared by two faces nearly in one plane is a construction seam
    def key_of(p):
        return (round(p[0], 1), round(p[1], 1), round(p[2], 1))
    normals = []
    edges = {}
    for index, face in enumerate(faces):
        c = face["c"]
        n = [0.0, 0.0, 0.0]
        for i, p in enumerate(c):
            q = c[(i + 1) % len(c)]
            n[0] += (p[1] - q[1]) * (p[2] + q[2])
            n[1] += (p[2] - q[2]) * (p[0] + q[0])
            n[2] += (p[0] - q[0]) * (p[1] + q[1])
        normals.append(unit(n))
        for i, p in enumerate(c):
            edges.setdefault(tuple(sorted((key_of(p), key_of(c[(i + 1) % len(c)])))), []).append(index)
    for face_index, face in enumerate(faces):
        corners = face["c"]
        screen = [((dot(p, right) - cx) * scale + w / 2, h / 2 - (dot(p, up) - cy) * scale, dot(p, view)) for p in corners]
        for i, a in enumerate(screen):
            shared = edges[tuple(sorted((key_of(corners[i]), key_of(corners[(i + 1) % len(corners)]))))]
            if len(shared) > 1 and all(abs(dot(normals[face_index], normals[o])) > 0.9 for o in shared):
                continue
            b = screen[(i + 1) % len(screen)]
            steps = 24
            run = []
            for s in range(steps + 1):
                t = s / steps
                x, y, z = (a[k] + (b[k] - a[k]) * t for k in range(3))
                xi, yi = int(x), int(y)
                seen = 0 <= xi < w and 0 <= yi < h and z >= depth[yi, xi] - 1.5
                if seen:
                    run.append((x, y))
                else:
                    if len(run) > 1:
                        pen.line(run, fill=(38, 40, 34), width=1)
                    run = []
            if len(run) > 1:
                pen.line(run, fill=(38, 40, 34), width=1)
    return out.resize((width, height), Image.LANCZOS)


def main():
    vehicles = json.load(open(sys.argv[1]))
    cols = int(sys.argv[3]) if len(sys.argv) > 3 else 3
    rows = (len(vehicles) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * CELL_W, rows * (VIEW_H + SIDE_H)), BACKGROUND)
    try:
        font = ImageFont.truetype("arialbd.ttf", 22)
    except OSError:
        font = ImageFont.load_default()
    for index, v in enumerate(vehicles):
        x, y = (index % cols) * CELL_W, (index // cols) * (VIEW_H + SIDE_H)
        sheet.paste(draw_view(v["faces"], (-0.8, 0.45, 0.75), CELL_W, VIEW_H), (x, y))
        sheet.paste(draw_view(v["faces"], (-1, 0, 0), CELL_W, SIDE_H), (x, y + VIEW_H))
        pen = ImageDraw.Draw(sheet)
        pen.text((x + 12, y + 8), v["label"], fill=(20, 20, 20), font=font)
        if v.get("note"):
            pen.text((x + 12, y + 36), v["note"], fill=(40, 40, 40), font=font)
        pen.rectangle([x, y, x + CELL_W - 1, y + VIEW_H + SIDE_H - 1], outline=(150, 154, 148))
    sheet.save(sys.argv[2])
    print(sys.argv[2], sheet.size)


if __name__ == "__main__":
    main()
