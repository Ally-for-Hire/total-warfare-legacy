"""How even the sides of a thrown-in war are: thousands of offline wars, as win rates.

    python dev/tools/evenwar.py [quick|long|endless] [wars] [seed]     (default: quick 4000, about half a minute)

What sv_draw.lua's Parts, Kinds and Against are set by. A side's win rate is of the wars one of the two sides won. Tune on
one seed and report on another: the wars of a seed are always the same ones. What the wars leave out: bench/evenwar.lua.
Not part of the gate.
"""
import collections, concurrent.futures, math, os, random, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")).replace("\\", "/") + "/"
MODE = sys.argv[1] if len(sys.argv) > 1 else "quick"
WARS = int(sys.argv[2]) if len(sys.argv) > 2 else 4000
SEED = int(sys.argv[3]) if len(sys.argv) > 3 else random.randrange(10 ** 8)
JOBS = 1 if MODE == "endless" else max(1, (os.cpu_count() or 2) // 2)


def main():
    each = max(1, math.ceil(WARS / JOBS))
    def work(i):
        return subprocess.run(["luajit", ROOT + "dev/tools/bench/evenwar.lua", ROOT, MODE, str(each), str(SEED + i)],
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    with concurrent.futures.ThreadPoolExecutor(JOBS) as pool:  # a thread a worker: an unread pipe stops its worker
        jobs = list(pool.map(work, range(JOBS)))
    lines = [line for job in jobs for line in job.stdout.splitlines()]
    if any(job.returncode for job in jobs) or MODE == "endless":
        print("\n".join(lines[-20:]))
        return max(job.returncode for job in jobs)
    wars = [line.split() for line in lines]
    minutes = sorted(int(war[1]) / 60 for war in wars)
    rate = collections.defaultdict(lambda: [0, 0])
    for war in wars:
        for side, own, foe in (("1", war[6:11], war[11:16]), ("2", war[11:16], war[6:11])):
            if war[0] in ("1", "2"):
                keys = [("faction", own[0]), ("come", own[1]), ("men", own[2]), ("nature", own[3]), ("sight " + war[4], own[0])]
                for key in keys + ([(own[0] + " against", foe[0])] if own[0] != foe[0] else []):
                    rate[key][0] += war[0] == side
                    rate[key][1] += 1
    print(f"{MODE}, seed {SEED}: {len(wars)} wars, {sum(w[0] == '3' for w in wars)} won by a splinter or nobody, "
          f"{sum(w[0] == 'over' for w in wars)} still fought after 30 min; minutes: median {minutes[len(wars) // 2]:.1f}, "
          f"9 of 10 under {minutes[len(wars) * 9 // 10]:.1f}")
    for group in sorted({key[0] for key in rate}, key=lambda g: (g.endswith("against"), g)):
        print(f"  {group:>25}: " + ", ".join(f"{name} {100 * won / of:.0f}%" for (g, name), (won, of) in sorted(rate.items()) if g == group))
    print(f"  the least counted number is good to +-{50 / math.sqrt(min(of for _, of in rate.values())):.0f}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
