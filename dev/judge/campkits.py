"""Before and after pictures of the tier-0 HQs the kit generator builds, from two checkouts, without a game.

    python dev/judge/campkits.py <before repo> <after repo> <out.png>
"""
import json, math, pathlib, subprocess, sys, tempfile
from PIL import Image, ImageDraw

import campdraw as C

C.YAW = math.radians(-125)  # from the front (+x), where the door is
C.TINT.update(slab=(170, 166, 158), wood=(176, 128, 82), metal=(108, 130, 156), clutter=(120, 148, 96))
HERE = pathlib.Path(__file__).resolve().parent


def builds(repo):
    run = subprocess.run(["luajit", str(HERE / "campkits.lua"), repo.rstrip("/\\") + "/"], capture_output=True, text=True, check=True)
    return {(b["style"], b["n"]): b for b in json.loads(run.stdout.strip().splitlines()[-1])}


def main(before, after, out):
    old, new = builds(before), builds(after)
    keys = sorted(set(old) | set(new))
    cell = (C.W // 2, C.H // 2)
    sheet = Image.new("RGB", (cell[0] * 2, cell[1] * len(keys)), (255, 255, 255))
    with tempfile.TemporaryDirectory() as tmp:
        for row, key in enumerate(keys):
            for col, (label, group) in enumerate((("BEFORE", old), ("AFTER", new))):
                b = group.get(key)
                if not b:
                    continue
                png = pathlib.Path(tmp) / f"{row}{col}.png"
                C.draw(b["rows"], f"{label}  {key[0]} HQ, variant {key[1]}: {b['parts']} parts, {b['decor']} decor", png)
                sheet.paste(Image.open(png).resize(cell), (col * cell[0], row * cell[1]))
    pen = ImageDraw.Draw(sheet)
    pen.line([(cell[0], 0), (cell[0], sheet.height)], fill=(0, 0, 0), width=4)
    sheet.save(out)
    print(out, [(k, k in old, k in new) for k in keys])


if __name__ == "__main__":
    main(*sys.argv[1:4])
