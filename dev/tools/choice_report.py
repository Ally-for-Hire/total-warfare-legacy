"""How right were the shot predictions? Reads choice logs (tw/dev/sv_choice_log.lua).

    python dev/tools/choice_report.py FILE [FILE ...]

Two questions from dev/docs/BUILD_PLAN.md: of shots rated 20%, do about 20% hit; and do the ratings separate easy from
hard shots better than one fixed guess (the overall hit rate)?  Brier score: mean squared error, lower is better.
"""
import sys

FIELDS = ("at", "map", "who", "item", "num", "spread", "range", "seen", "p", "hit", "what")
BINS = (0.0, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0001)


def load(paths):
    rows = []
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) != len(FIELDS):
                    continue
                row = dict(zip(FIELDS, parts))
                for k in ("num", "spread", "range", "seen", "p", "hit"):
                    row[k] = float(row[k])
                rows.append(row)
    return rows


def score(rows):
    n = len(rows)
    rate = sum(r["hit"] for r in rows) / n
    mean = sum(r["p"] for r in rows) / n
    brier = sum((r["p"] - r["hit"]) ** 2 for r in rows) / n
    fixed = rate * (1 - rate)  # the Brier score of always guessing the overall rate
    return n, mean, rate, brier, fixed


def line(label, rows):
    n, mean, rate, brier, fixed = score(rows)
    print(f"  {label:<28} shots {n:>7}  predicted {mean:6.1%}  hit {rate:6.1%}  Brier {brier:.4f}  fixed guess {fixed:.4f}")


def main():
    rows = load(sys.argv[1:])
    if not rows:
        sys.exit("no rows")
    line("all", rows)
    print("by predicted chance")
    for lo, hi in zip(BINS, BINS[1:]):
        part = [r for r in rows if lo <= r["p"] < hi]
        if part:
            line(f"rated {lo:.0%}-{min(hi, 1):.0%}", part)
    for key in ("map", "who", "item", "what"):
        print("by " + key)
        groups = {}
        for r in rows:
            groups.setdefault(r[key], []).append(r)
        for name, part in sorted(groups.items(), key=lambda g: -len(g[1]))[:8]:
            line(name, part)


if __name__ == "__main__":
    main()
