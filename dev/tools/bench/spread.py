"""How far a war spreads: scores war pictures (war.lua --out, or a recording of the live channel's world.json) and replays them.

python dev/tools/bench/spread.py [--from 480] [--ways <ways file>] [--ground <ground file> --html <out.html>] name=<glob> [name=<glob> ...]

One name is one build, its files are its runs (seeds). The first name is the one the others are compared with. Per minute, over
spots 1000 u apart on the ground people can walk on (the map's saved ways):
  near    share of the spots with someone within 3000 u during that minute
  close   share with someone on the move within 1500 u
  lonely  share of the spots with someone near in fewer than a quarter of the minutes
Brackets are 95% intervals over the runs (bootstrap). --html writes one page that replays the first run of every build side by side.
"""
import base64, glob, json, math, os, random, statistics as st, sys

NEAR, CLOSE, MINUTE = 3000, 1500, 60
GAME = "C:/Program Files (x86)/Steam/steamapps/common/GarrysMod/garrysmod/"
HERE = os.path.dirname(os.path.abspath(__file__))


def spots(ways):
    """The centres of the 1000 u squares that hold a walkable floor."""
    lines = open(ways, encoding="utf-8").read().split("\n")
    found = set()
    for line in lines[1:1 + int(lines[0].split()[4])]:
        x, y = line.split()[:2]
        found.add((math.floor(int(x) / 1000) * 1000 + 500, math.floor(int(y) / 1000) * 1000 + 500))
    return sorted(found)


def reached(ground, men, radius):
    """Indexes of the spots within radius of any of men."""
    cells, out, r2 = {(p[0] // 250, p[1] // 250): p for p in men}.values(), set(), radius * radius
    for i, (x, y) in enumerate(ground):
        if any((x - p[0]) ** 2 + (y - p[1]) ** 2 < r2 for p in cells):
            out.add(i)
    return out


def minutes(run, since):
    """The run's pictures grouped by minute, whole minutes only."""
    groups = {}
    for shot in run:
        if shot["T"] >= since:
            groups.setdefault(int(shot["T"] // MINUTE), []).append(shot)
    full = max((len(g) for g in groups.values()), default=0)
    return {m: g for m, g in sorted(groups.items()) if len(g) >= 0.8 * full}


def score(run, ground, since):
    near, close, seen = {}, [], [0] * len(ground)
    for minute, shots in minutes(run, since).items():
        men = [s for shot in shots for s in shot["Soldiers"]]
        here = reached(ground, [s["Pos"] for s in men], NEAR)
        near[minute] = 100 * len(here) / len(ground)
        close.append(100 * len(reached(ground, [s["Pos"] for s in men if s["Speed"] > 20], CLOSE)) / len(ground))
        for i in here:
            seen[i] += 1
    if not near:
        return None
    return {"near": st.mean(near.values()), "close": st.mean(close), "lonely": 100 * sum(n < 0.25 * len(near) for n in seen) / len(ground),
            "men": st.mean(len(s["Soldiers"]) for s in run if s["T"] >= since), "by_minute": near}


def interval(draw):
    values = sorted(draw() for _ in range(4000))
    return values[100], values[3899]


def report(builds, ground, since):
    rng, first, out = random.Random(1), None, {}
    mean = lambda rows: st.mean(rng.choices(rows, k=len(rows)))
    for name, runs in builds.items():
        rows = [r for r in (score(run, ground, since) for run in runs) if r]
        if not rows:
            sys.exit("%s has no whole minute after %d s" % (name, since))
        out[name] = rows
        print("%s: %d runs" % (name, len(rows)))
        for key in ("near", "close", "lonely", "men"):
            values = [r[key] for r in rows]
            line = "  %-7s %5.1f" % (key, st.mean(values))
            if len(values) > 1:
                line += "  [%.1f .. %.1f]" % interval(lambda: mean(values))
                if first and key != "men" and len(first) > 1:
                    base = [r[key] for r in first]
                    line += "   against the first %+.1f  [%+.1f .. %+.1f]" % ((st.mean(values) - st.mean(base),) + interval(lambda: mean(values) - mean(base)))
            print(line)
        first = first or rows
    return out


def page(builds, scores, ground, ground_file, out):
    head, *cells = open(ground_file).read().strip().split("\n")
    w, h, cell, x0, y0 = head.split()
    heights = [None if c.split()[0] == "-" else float(c.split()[0]) for c in cells]
    wet = [c.split()[1] != "-" and c.split()[0] != "-" and float(c.split()[1]) > float(c.split()[0]) for c in cells]
    known = sorted(z for z in heights if z is not None)
    lo, hi = known[len(known) // 50], known[-len(known) // 50]
    shade = bytes(0 if z is None else (255 if wet[i] else 1 + int(253 * min(1, max(0, (z - lo) / max(hi - lo, 1))))) for i, z in enumerate(heights))
    films = []
    for name, runs in builds.items():
        sides, frames = [], []
        for shot in runs[0]:
            for s in shot["Soldiers"]:
                if s["Side"] not in sides:
                    sides.append(s["Side"])
            frames.append([shot["T"], [[s["Ent"], s["Pos"][0], s["Pos"][1], sides.index(s["Side"])] for s in shot["Soldiers"]]])
        last = runs[0][-1]["Sides"]
        curve = {}
        for row in scores[name]:
            for minute, value in row["by_minute"].items():
                curve.setdefault(minute, []).append(value)
        films.append({"name": name, "sides": sides, "frames": frames, "bases": [[b["Name"], b["Pos"][0], b["Pos"][1]] for b in last],
                      "runs": len(runs), "curve": [[m, round(st.mean(v), 1)] for m, v in sorted(curve.items())]})
    data = {"w": int(w), "h": int(h), "cell": float(cell), "x0": float(x0), "y0": float(y0), "shade": base64.b64encode(shade).decode(),
            "spots": ground, "near": NEAR, "films": films}
    text = open(os.path.join(HERE, "spread.html"), encoding="utf-8").read().replace("/*DATA*/null", json.dumps(data, separators=(",", ":")).replace("</", "<\\/"))
    open(out, "w", encoding="utf-8", newline="\n").write(text)
    print("wrote", out)


def main(args):
    opts = {"from": "480", "ways": GAME + "data/tw_bases/ways/gm_marsh.txt"}
    builds = {}
    while args:
        a = args.pop(0)
        if a.startswith("--"):
            opts[a[2:]] = args.pop(0)
        else:
            name, _, pattern = a.partition("=")
            files = sorted(glob.glob(pattern))
            if not files:
                sys.exit("no file matches " + pattern)
            builds[name] = [json.load(open(f, encoding="utf-8")) for f in files]
    if not builds:
        sys.exit(__doc__)
    ground = spots(opts["ways"])
    scores = report(builds, ground, int(opts["from"]))
    if "html" in opts:
        page(builds, {n: [score(r, ground, 0) for r in runs] for n, runs in builds.items()}, ground, opts["ground"], opts["html"])


if __name__ == "__main__":
    main(sys.argv[1:])
