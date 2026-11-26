"""Contact sheet of generated vehicles (VEHICLE_GEN.md G8), drawn offline from dev/tools/render_tanks.lua's JSON.

Each cell: a three-quarter view from the front left above a side view from the left, orthographic, flat-shaded plates
(painter's order, back faces dropped) with the running gear as a track loop and road wheel discs.
Run from the addon root:
    luajit dev/tools/render_tanks.lua tanks.json tank 3 1-12
    python dev/tools/render_tanks.py tanks.json sheet.png [rear]
"rear" draws the three-quarter view from the back right instead, for the stern, bustle and rear kit.
"""
import json
import math
import sys

from PIL import Image, ImageDraw, ImageFont

CELL_W, CELL_H, COLUMNS = 520, 440, 4
THREE_QUARTER = (1.0, -0.42, -1.0)  # view direction: from the front left, a little above
REAR_QUARTER = (-1.0, -0.42, 1.0)  # from the back right, a little above
SIDE = (1.0, 0.0, 0.0)  # from the left
LIGHT = (-0.45, 0.85, 0.55)
BACKGROUND, GROUND_LINE, RUBBER, WHEEL = (214, 216, 210), (150, 150, 140), (38, 38, 36), (70, 72, 66)


def unit(v):
    length = math.sqrt(sum(c * c for c in v))
    return tuple(c / length for c in v)


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def camera(direction):
    forward = unit(direction)
    right = unit(cross(forward, (0.0, 1.0, 0.0)))
    up = cross(right, forward)
    return forward, right, up


def newell(corners):
    n = [0.0, 0.0, 0.0]
    for i, p in enumerate(corners):
        q = corners[(i + 1) % len(corners)]
        n[0] += (p[1] - q[1]) * (p[2] + q[2])
        n[1] += (p[2] - q[2]) * (p[0] + q[0])
        n[2] += (p[0] - q[0]) * (p[1] + q[1])
    length = math.sqrt(sum(c * c for c in n)) or 1.0
    return tuple(c / length for c in n)


def circle(centre, radius, x, steps=20):
    z, y = centre
    return [(x, y + radius * math.sin(2 * math.pi * i / steps), z + radius * math.cos(2 * math.pi * i / steps)) for i in range(steps)]


def hull_2d(points):
    """Convex hull of (z, y) points, counter-clockwise."""
    points = sorted(set(points))
    if len(points) < 3:
        return points
    def turn(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lower, upper = [], []
    for p in points:
        while len(lower) >= 2 and turn(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(points):
        while len(upper) >= 2 and turn(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


LOOP_STRIPS = 28  # the track loop's side face is drawn as this many vertical strips, so each sorts at its own depth


def span(loop, z):
    """The lowest and highest y of a convex (z, y) loop at z."""
    ys = []
    for i, (z1, y1) in enumerate(loop):
        z2, y2 = loop[(i + 1) % len(loop)]
        if min(z1, z2) <= z <= max(z1, z2) and z1 != z2:
            ys.append(y1 + (y2 - y1) * (z - z1) / (z2 - z1))
    return (min(ys), max(ys)) if ys else None


def strips(loop, x):
    """The loop's side face at x as vertical quads."""
    z_low, z_high = min(z for z, _ in loop), max(z for z, _ in loop)
    step = (z_high - z_low) / LOOP_STRIPS
    quads = []
    for i in range(LOOP_STRIPS):
        za, zb = z_low + i * step + 1e-6, z_low + (i + 1) * step - 1e-6
        a, b = span(loop, za), span(loop, zb)
        if a and b:
            quads.append([(x, a[0], za), (x, b[0], zb), (x, b[1], zb), (x, a[1], za)])
    return quads


def running_gear(gear):
    """Polygons (corners, colour) for both sides: the track loop as a band and the road wheels, sprocket and idler."""
    r = gear["roadR"]
    wheels = [((z, gear["ground"] + r), r) for z in gear["roadZ"]]
    ends = [((gear["sprocketZ"], gear["idlerY"]), r * 0.9), ((gear["idlerZ"], gear["idlerY"]), r * 0.9)]
    loop_points = []
    for (z, y), radius in wheels + ends:
        for i in range(24):
            a = 2 * math.pi * i / 24
            loop_points.append((round(z + (radius + 2) * math.cos(a), 2), round(y + (radius + 2) * math.sin(a), 2)))
    loop = hull_2d(loop_points)
    polygons = []
    for side in (-1, 1):
        outer = side * (gear["trackX"] + gear["trackW"] / 2)
        inner = side * (gear["trackX"] - gear["trackW"] / 2)
        for x in (outer, inner):
            polygons.extend((quad, RUBBER) for quad in strips(loop, x))
        for i, (z, y) in enumerate(loop):  # the band's tread, edge on
            z2, y2 = loop[(i + 1) % len(loop)]
            polygons.append(([(outer, y, z), (outer, y2, z2), (inner, y2, z2), (inner, y, z)], RUBBER))
        for (centre, radius) in wheels + ends:
            polygons.append((circle(centre, radius, outer + side * 0.6), WHEEL))
    return polygons


def draw_view(draw, vehicle, direction, box):
    forward, right, up = camera(direction)
    items = []
    for face in vehicle["faces"]:
        corners = face["c"]
        normal = newell(corners)
        if dot(normal, forward) >= 0:
            continue
        shade = 0.42 + 0.58 * max(0.0, dot(normal, unit(LIGHT)))
        colour = tuple(min(255, int(c * shade)) for c in face["p"])
        items.append((corners, colour))
    for corners, colour in running_gear(vehicle["gear"]):
        normal = newell(corners)
        shade = 0.6 + 0.4 * abs(dot(normal, unit(LIGHT)))
        items.append((corners, tuple(int(c * shade) for c in colour)))
    projected = []
    for corners, colour in items:
        screen = [(dot(p, right), -dot(p, up)) for p in corners]
        depth = max(dot(p, forward) for p in corners)  # farthest corner: big plates draw before the kit sitting on them
        projected.append((depth, screen, colour))
    xs = [x for _, s, _ in projected for x, _ in s]
    ys = [y for _, s, _ in projected for _, y in s]
    x0, y0, x1, y1 = box
    scale = min((x1 - x0) / (max(xs) - min(xs)), (y1 - y0) / (max(ys) - min(ys))) * 0.94
    ox = x0 + ((x1 - x0) - (max(xs) - min(xs)) * scale) / 2 - min(xs) * scale
    oy = y0 + ((y1 - y0) - (max(ys) - min(ys)) * scale) / 2 - min(ys) * scale
    for _, screen, colour in sorted(projected, key=lambda item: -item[0]):
        draw.polygon([(ox + x * scale, oy + y * scale) for x, y in screen], fill=colour, outline=tuple(int(c * 0.7) for c in colour))
    if direction == SIDE:
        ground = vehicle["gear"]["ground"]
        draw.line([(x0, oy - ground * scale), (x1, oy - ground * scale)], fill=GROUND_LINE)


def main(json_path, png_path, quarter=THREE_QUARTER):
    vehicles = json.load(open(json_path))
    rows = math.ceil(len(vehicles) / COLUMNS)
    sheet = Image.new("RGB", (CELL_W * COLUMNS, CELL_H * rows), BACKGROUND)
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default()
    for i, vehicle in enumerate(vehicles):
        cx, cy = (i % COLUMNS) * CELL_W, (i // COLUMNS) * CELL_H
        draw_view(draw, vehicle, quarter, (cx + 6, cy + 18, cx + CELL_W - 6, cy + CELL_H * 0.64))
        draw_view(draw, vehicle, SIDE, (cx + 6, cy + CELL_H * 0.64, cx + CELL_W - 6, cy + CELL_H - 6))
        draw.text((cx + 8, cy + 4), "seed %d: %s" % (vehicle["seed"], vehicle["ref"][:70]), fill=(40, 40, 40), font=font)
    sheet.save(png_path)
    print("%d vehicles -> %s" % (len(vehicles), png_path))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], REAR_QUARTER if sys.argv[3:] == ["rear"] else THREE_QUARTER)
