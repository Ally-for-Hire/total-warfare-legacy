"""Draws what solve.lua built: each turret in 3D, then its side and top views as line drawings.
    python dev/tools/vehsolve/draw.py <in.json> <out.png>"""
import json, os, sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, ".."))
sys.path.insert(0, os.path.join(here, "..", "vehgen"))
import concept, drawing
from PIL import Image, ImageDraw, ImageFont

W, H, IN = 900, 1800, 39.3701


def section(pen, t, ox, oy, font):
    """The cut through the gun: face armour, the mantlet, and the gun level, up and down about its pivot."""
    pen.text((ox + 24, oy), "GUN MOUNT, CUT THROUGH THE SIDE", fill=(170, 195, 232), font=font)
    pen.text((ox + 24, oy + 20), t["mantlet"], fill=(255, 220, 130), font=font)
    shapes = t["section"]
    t["pivot"] = next(p["pts"][0] for p in shapes if p["kind"] == "pivot")
    zs = [p[0] for s in shapes for p in s["pts"]]
    ys = [p[1] for s in shapes for p in s["pts"]]
    k = min((W - 80) / (max(zs) - min(zs)), 330 / (max(ys) - min(ys)))
    left = ox + (W - (max(zs) - min(zs)) * k) / 2

    def at(p):
        return (left + (p[0] - min(zs)) * k, oy + 50 + (max(ys) - p[1]) * k)

    for s in sorted(shapes, key=lambda s: {"shell": -1, "armour": 0, "mantlet": 1, "up": 2, "down": 2, "level": 3, "pivot": 4}[s["kind"]]):
        pts = [at(p) for p in s["pts"]]
        if s["kind"] == "armour":
            pen.polygon(pts, fill=(86, 128, 188), outline=drawing.INK)
        elif s["kind"] == "shell":
            pen.line(pts + [pts[0]], fill=(150, 185, 235), width=2)
        elif s["kind"] == "mantlet":
            pen.polygon(pts, fill=(214, 168, 70), outline=drawing.INK)
        elif s["kind"] == "pivot":
            x, y = pts[0]
            pen.ellipse([x - 7, y - 7, x + 7, y + 7], outline=(255, 220, 130), width=3)
        else:
            pen.line(pts + [pts[0]], fill=drawing.INK if s["kind"] == "level" else (110, 150, 205), width=2 if s["kind"] == "level" else 1)
    # name what is cut, each with a leader to it
    def centre(kind, pick):
        pts = pick([s for s in shapes if s["kind"] == kind])
        return at((sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))) if pts else None

    low = oy + 50 + (max(ys) - min(ys)) * k + 14
    for text, point, x in (("breech", at((min(zs) + 0.75, t["pivot"][1])), 0.08), ("trunnion (pivot)", centre("pivot", lambda l: l[0]["pts"]), 0.3),
                           ("face armour", centre("armour", lambda l: l[0]["pts"] if l else []), 0.55), ("mantlet", centre("mantlet", lambda l: l[0]["pts"]), 0.74),
                           ("barrel", at((max(zs) - 0.15, t["pivot"][1])), 0.9)):
        if point:
            tx = ox + W * x
            pen.line([point, (tx + 20, low)], fill=(255, 220, 130), width=1)
            pen.text((tx, low + 4), text, fill=drawing.INK, font=font)


def solid_of(t):
    """The turret on a slab of hull roof, for scale and so it has something to sit on."""
    x, z0, z1, top, low = 1.8 * IN, -2.9 * IN, 2.4 * IN, -0.2, -7.5
    slab = [((-x, top, z0), (x, top, z0), (x, top, z1), (-x, top, z1)), ((-x, low, z1), (x, low, z1), (x, top, z1), (-x, top, z1)),
            ((-x, low, z0), (-x, low, z1), (-x, top, z1), (-x, top, z0))]
    return t["faces"] + [{"c": [list(p) for p in q], "p": [78, 83, 64]} for q in slab]


def on_ground(t):
    x, z0, z1 = 2.4 * IN, -5.2 * IN, 6.0 * IN
    return t["faces"] + [{"c": [[-x, -1.5, z0], [x, -1.5, z0], [x, -1.5, z1], [-x, -1.5, z1]], "p": [150, 146, 128]}]


def board(turrets, path):
    """All of them on one sheet, three across: 3D, from above, from the side, at one scale."""
    cw, ch, across = 900, 1400, 5
    big, mid = ImageFont.truetype("consolab.ttf", 34), ImageFont.truetype("consola.ttf", 21)
    image = Image.new("RGB", (cw * across, ch * ((len(turrets) + across - 1) // across)), drawing.PAPER)
    pen = ImageDraw.Draw(image)
    for k, t in enumerate(turrets):
        ox, oy = (k % across) * cw, (k // across) * ch
        pen.text((ox + 24, oy + 16), t["name"].upper(), fill=drawing.INK, font=big)
        pen.text((ox + 24, oy + 60), t["fights"], fill=(255, 220, 130), font=mid)
        pen.text((ox + 24, oy + 88), ", ".join(x for x in (t["means"], t["pack"]) if x), fill=(170, 195, 232), font=mid)
        image.paste(concept.draw_view(on_ground(t), (-0.72, 0.5, 0.62), cw - 48, 520), (ox + 24, oy + 122))
        for project, cy in ((lambda p: (p[2], p[0], p[1]), oy + 670), (lambda p: (p[2], p[1], p[0]), oy + 1060)):
            view, _ = drawing.view(t["faces"], project, 68 / drawing.M)
            image.paste(view, (ox + (cw - view.width) // 2, cy))
        pen.line([(ox, oy + ch - 2), (ox + cw, oy + ch - 2)], fill=(80, 125, 190), width=4)
        pen.line([(ox + cw - 2, oy), (ox + cw - 2, oy + ch)], fill=(80, 125, 190), width=4)
    image.save(path)


def main():
    turrets = json.load(open(sys.argv[1]))
    if len(sys.argv) > 3:
        return board(turrets, sys.argv[2])
    turrets = [dict(t, faces=t["turret"]) for t in turrets if "turret" in t]
    big, mid, tiny = ImageFont.truetype("consolab.ttf", 28), ImageFont.truetype("consola.ttf", 19), ImageFont.truetype("consola.ttf", 15)
    image = Image.new("RGB", (W * 2, H * ((len(turrets) + 1) // 2)), drawing.PAPER)
    for k, t in enumerate(turrets):
        ox, oy = (k % 2) * W, (k // 2) * H
        pen = ImageDraw.Draw(image)
        pen.text((ox + 24, oy + 16), t["name"].upper(), fill=drawing.INK, font=big)
        pen.text((ox + 24, oy + 52), "%s (%d deg arc): %s" % (t["fights"], t["arc"], t["choice"]), fill=(255, 220, 130), font=mid)
        pen.text((ox + 24, oy + 78), "%s. armour %.1f + making %.1f = %.1f (plain box %.1f)" % (t["means"], t["mass"], t["fab"], t["mass"] + t["fab"], t["box"]), fill=(170, 195, 232), font=mid)
        image.paste(concept.draw_view(solid_of(t), (-0.72, 0.5, 0.68), W - 48, 560), (ox + 24, oy + 110))
        for label, project, cy in (("SIDE", lambda p: (p[2], p[1], p[0]), oy + 690), ("TOP", lambda p: (p[2], p[0], p[1]), oy + 940)):
            view, _ = drawing.view(t["faces"], project, 82 / drawing.M)
            pen.text((ox + 24, cy), label, fill=(170, 195, 232), font=tiny)
            image.paste(view, (ox + (W - view.width) // 2, cy + 8))
        section(pen, t, ox, oy + 1350, tiny)
        pen.line([(ox, oy + H - 2), (ox + W, oy + H - 2)], fill=(80, 125, 190), width=4)
        pen.line([(ox + W - 2, oy), (ox + W - 2, oy + H)], fill=(80, 125, 190), width=4)
    image.save(sys.argv[2])


main()
