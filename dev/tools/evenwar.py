"""How even the sides of a thrown-in war are: thousands of offline wars, as win rates.

    python dev/tools/evenwar.py [quick|long|endless] [wars] [seed] [none|few|paper|0..1] [ground]
                                                     (default: quick 4000 any-seed few)

The fourth word is the vehicles: none (no vehicle mod installed), few (guesswork: their guns bear 2 % of the time)
or paper (whenever they see somebody). Ground: a map of bench/fields.txt, or "open"; default every one in turn.
What sv_draw.lua's Parts, Kinds and Against are set by. A side's win rate is of the wars one of the two sides won. Tune on
one seed and report on another: the wars of a seed are always the same ones. What the wars leave out: bench/evenwar.lua.
Not part of the gate.
"""
import collections, concurrent.futures, math, os, random, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")).replace("\\", "/") + "/"
MODE = sys.argv[1] if len(sys.argv) > 1 else "quick"
WARS = int(sys.argv[2]) if len(sys.argv) > 2 else 4000
SEED = int(sys.argv[3]) if len(sys.argv) > 3 else random.randrange(10 ** 8)
# The share of the time a vehicle's gun in sight of its target really bears on it. Nothing recorded says what it is (the
# game's ledger counts vehicles killed, not men), so sides that hold at none, few and paper hold whatever it is.
GUNS = {"none": 0, "few": 0.02, "paper": 1}
ARMED = sys.argv[4] if len(sys.argv) > 4 else "few"
GROUND = sys.argv[5:6]
JOBS = 1 if MODE == "endless" else max(1, (os.cpu_count() or 2) // 2)


def main():
    each = max(1, math.ceil(WARS / JOBS))
    def work(i):
        return subprocess.run(["luajit", ROOT + "dev/tools/bench/evenwar.lua", ROOT, MODE, str(each), str(SEED + i),
                               str(GUNS.get(ARMED, ARMED)), *GROUND],
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    with concurrent.futures.ThreadPoolExecutor(JOBS) as pool:  # a thread a worker: an unread pipe stops its worker
        jobs = list(pool.map(work, range(JOBS)))
    lines = [line for job in jobs for line in job.stdout.splitlines()]
    broken = [(SEED + i, job) for i, job in enumerate(jobs) if job.returncode]
    for seed, job in broken[:3]:
        print(f"the worker of seed {seed} stopped with {job.returncode}:\n  " + "\n  ".join(job.stdout.splitlines()[-12:]))
    if broken or MODE == "endless":
        print("" if broken else "\n".join(lines))
        return 1 if broken else 0
    wars = [line.split() for line in lines]
    minutes = sorted(int(war[1]) / 60 for war in wars)
    rate = collections.defaultdict(lambda: [0, 0])
    for war in wars:
        for side, own, foe in (("1", war[10:15], war[15:20]), ("2", war[15:20], war[10:15])):
            if war[0] in ("1", "2"):
                keys = [("faction", own[0]), ("come", own[1]), ("men", own[2]), ("nature", own[3]), ("on " + war[4], own[0])]
                for key in keys + ([(own[0] + " against", foe[0])] if own[0] != foe[0] else []):
                    rate[key][0] += war[0] == side
                    rate[key][1] += 1
    print(f"{MODE}, seed {SEED}: {len(wars)} wars, {sum(w[0] == '3' for w in wars)} won by a splinter or nobody, "
          f"{sum(w[0] == 'over' for w in wars)} still fought after 30 min; minutes: median {minutes[len(wars) // 2]:.1f}, "
          f"9 of 10 under {minutes[len(wars) * 9 // 10]:.1f}")
    for group in sorted({key[0] for key in rate}, key=lambda g: (g.endswith("against"), g)):
        print(f"  {group:>25}: " + ", ".join(f"{name} {100 * won / of:.0f}%" for (g, name), (won, of) in sorted(rate.items()) if g == group))
    built, lost, bitten, shot = (sum(int(war[i]) for war in wars) for i in (6, 7, 8, 9))
    print(f"  vehicles {ARMED}: {built / len(wars):.1f} a war, {lost} of {built} lost ({bitten} to blows), {shot / max(1, lost):.1f} men killed for each lost")
    print(f"  the least counted number is good to +-{50 / math.sqrt(min(of for _, of in rate.values())):.0f}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
