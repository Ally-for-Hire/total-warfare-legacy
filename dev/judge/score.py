"""Scores a judge recording against the tests in dev/judge/README.md. Builders do not edit dev/judge.

    python dev/judge/score.py dev/judge/runs/<tag> [--baseline dev/judge/runs/<tag>]

Writes movement.png (top-down paths of every body) beside each scene and prints one block per scene.
"""
import argparse, json, pathlib, re, sys

REPO = pathlib.Path(__file__).resolve().parents[2]
BINS = (0.0, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0001)
MIN_SHOTS, MIN_BIN, BIN_TOL, BRIER_GAIN = 2000, 100, 0.05, 0.10  # proposed; the owner may change them


def tsv(path, width):
    if not path.exists():
        return []
    rows = (line.split("\t") for line in path.read_text(encoding="utf-8", errors="replace").splitlines())
    return [r for r in rows if len(r) == width]


def prediction(shots):
    """(pass, lines) for test P1 and P2."""
    rows = [(float(p), int(h), float(seen)) for _, _, _, seen, p, h, _ in shots]
    offered = [r for r in rows if r[0] >= 0]
    if len(offered) < MIN_SHOTS:
        return False, [f"FAIL P1/P2: {len(offered)} predicted shots, need {MIN_SHOTS} (a quiet war does not pass)"]
    n = len(offered)
    rate = sum(h for _, h, _ in offered) / n
    brier = sum((p - h) ** 2 for p, h, _ in offered) / n
    fixed = rate * (1 - rate)
    lines, worst = [], 0.0
    for lo, hi in zip(BINS, BINS[1:]):
        part = [r for r in offered if lo <= r[0] < hi]
        if len(part) >= MIN_BIN:
            said, was = sum(r[0] for r in part) / len(part), sum(r[1] for r in part) / len(part)
            worst = max(worst, abs(said - was))
            lines.append(f"    rated {lo:.0%}-{min(hi, 1):.0%}: said {said:.1%}, hit {was:.1%} ({len(part)} shots)")
    gain = 1 - brier / fixed if fixed else 0.0
    ok1, ok2 = worst <= BIN_TOL, gain >= BRIER_GAIN
    return ok1 and ok2, [f"{'PASS' if ok1 else 'FAIL'} P1 calibration: worst bin off by {worst:.1%} (limit {BIN_TOL:.0%})",
                         f"{'PASS' if ok2 else 'FAIL'} P2 easy from hard: {gain:.1%} better than one fixed guess (need {BRIER_GAIN:.0%})"] + lines


def war(positions, shots, seconds):
    """What the ten minutes held: contact, movement, water, vehicles."""
    paths, last_wet, bodies, wet, vehicles = {}, {}, 0, 0, set()
    for t, kind, ent, x, y, z, w, _cls in positions:
        if kind == "vehicle":
            vehicles.add(ent)
            continue
        paths.setdefault(ent, []).append((int(x), int(y)))
        bodies += 1
        wet += int(w)
    moved = sorted(sum(((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5 for a, b in zip(p, p[1:])) for p in paths.values())
    still = sum(1 for p in paths.values() if len(p) > 12 and max(abs(a[0] - p[0][0]) + abs(a[1] - p[0][1]) for a in p) < 128)
    first = min((float(s[0]) for s in shots), default=None)
    return paths, {
        "bodies": len(paths), "vehicles": len(vehicles), "median_metres_moved": round(moved[len(moved) // 2] * 0.01905) if moved else 0,
        "never_moved": still, "in_water_share": round(wet / bodies, 3) if bodies else 0,
        "first_shot_s": None if first is None else round(first), "shots_per_min": round(len(shots) / max(seconds / 60, 1)),
        "hit_share": round(sum(int(s[5]) for s in shots) / len(shots), 3) if shots else 0,
        "trace_hit_share": round(sum(int(s[6]) for s in shots) / len(shots), 3) if shots else 0}


def picture(paths, out):
    from PIL import Image, ImageDraw
    pts = [p for path in paths.values() for p in path]
    if not pts:
        return
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    span = max(max(xs) - min(xs), max(ys) - min(ys), 1)
    img = Image.new("RGB", (1200, 1200), (18, 20, 22))
    draw = ImageDraw.Draw(img)
    at = lambda p: (20 + (p[0] - min(xs)) * 1160 / span, 1180 - (p[1] - min(ys)) * 1160 / span)
    for i, path in enumerate(paths.values()):
        colour = tuple(90 + (i * k) % 160 for k in (37, 71, 113))
        if len(path) > 1:
            draw.line([at(p) for p in path], fill=colour, width=1)
        x, y = at(path[-1])
        draw.ellipse((x - 3, y - 3, x + 3, y + 3), fill=colour)
    img.save(out)


def blind():
    """Blind to the test: shipped decision code must not name the judge, a test run or a map."""
    bad = re.compile(r"tw_judge|TWJudge|game\.GetMap\(\)\s*[=~]=\s*[\"']|[\"']gm_(marsh|construct|flatgrass)[\"']")
    hits = []
    for f in (REPO / "lua").rglob("*.lua"):
        if {"dev", "tests", "gluatest"} & set(f.relative_to(REPO / "lua").parts):
            continue
        for i, line in enumerate(f.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            if bad.search(line):
                hits.append(f"{f.relative_to(REPO).as_posix()}:{i}")
    return hits


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("run")
    ap.add_argument("--baseline")
    a = ap.parse_args()
    run = pathlib.Path(a.run)
    total = []
    for scene in sorted(p for p in run.iterdir() if p.is_dir()):
        summary = scene / "summary.json"
        if not summary.exists():
            print(f"{scene.name}: FAIL, no summary (the run died; see console.log)")
            continue
        s = json.loads(summary.read_text(encoding="utf-8"))
        off = tsv(scene / "scatter.txt", 2)
        if len(off) < 20 or len({(a, b) for a, b in off}) < len(off) // 2:
            print(f"INVALID {scene.name}: bullets did not scatter ({len(off)} traced); nothing from this run counts")
            return 1
        shots = tsv(scene / "shots.txt", 7)
        paths, facts = war(tsv(scene / "positions.txt", 8), shots, s["seconds"])
        facts.update(seconds=round(s["seconds"]), game_per_real=round(s.get("game_per_real", 0), 2),
                     errors=sum(s["errors"].values()) if s["errors"] else 0, bullet_wounds=s.get("bullet_wounds"))
        if s.get("timescale", 1) == 1:  # a faster clock changes what a frame holds: stalls are scored at 1x only
            facts.update(hitches_over_50ms=s["hitches"], worst_ms=round(s["worst_ms"]))
        picture(paths, scene / "movement.png")
        (scene / "facts.json").write_text(json.dumps(facts, indent=1))
        total.extend(shots)
        print(f"{scene.name} ({s['why']})")
        base = pathlib.Path(a.baseline) / scene.name / "facts.json" if a.baseline else None
        old = json.loads(base.read_text()) if base and base.exists() else {}
        for k, v in facts.items():
            print(f"    {k:<22} {v}" + (f"   (baseline {old[k]})" if k in old else ""))
        for msg, n in sorted((s["errors"] or {}).items(), key=lambda e: -e[1])[:5]:
            print(f"    error x{n}: {msg[:200]}")
    ok, lines = prediction(total)
    print("\n".join(lines))
    hits = blind()
    print(f"{'PASS' if not hits else 'FAIL'} P4 blind to the test" + ("" if not hits else ": " + ", ".join(hits[:8])))
    return 0 if ok and not hits else 1


if __name__ == "__main__":
    sys.exit(main())
