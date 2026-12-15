"""The checks that need time (dev/docs/RELEASE_CHECKLIST.md): reads data/tw_live/world.json each time a dev-mode game
rewrites it (every 10 s) and judges the run. Sends nothing to the game. The limits are judgement calls.

    python dev/tools/war_watch.py [seconds=300] [folder holding world.json]
"""
import json
import math
import re
import sys
import time
from pathlib import Path

ATTACK = {"capture", "hunt", "attack", "assault", "raid", "offensive"}
SWING = re.compile(r"attack|melee|swipe|charge|pounce|minigun|shove", re.I)
LEAST_ATTACKING = 0.35  # of all units, on average
IDLE_SECONDS, IDLE_RADIUS = 60, 150  # a vehicle that has driven, then sits this long within this distance
RUNNING, ALONE = 150, 600  # a soldier faster than this with no friend this near is running in alone


def far(a, b):
    return math.dist(a[:3], b[:3])


def judge(samples):
    """samples = world.json dicts, oldest first. Returns [(id, what, passed, detail)]."""
    shares, parked, idle, swinging, loops = [], [], {}, {}, set()
    deaths, lone = 0, 0
    previous = {}
    for world in samples:
        now = world["T"]
        soldiers, vehicles = world.get("Soldiers") or [], world.get("Vehicles") or []
        units = len(soldiers) + len(vehicles)
        if units:
            attacking = sum(s.get("Order") in ATTACK for s in soldiers)
            attacking += sum(v.get("Order") in ATTACK and (v.get("Speed") or 0) > 20 for v in vehicles)
            shares.append(attacking / units)
        current = {s["Ent"]: s for s in soldiers}
        for ent, s in previous.items():
            if ent in current:
                continue
            deaths += 1
            friends = [o for e, o in previous.items() if e != ent and o.get("Side") == s.get("Side")]
            if (s.get("Speed") or 0) > RUNNING and s.get("Order") in ATTACK and all(far(s["Pos"], o["Pos"]) > ALONE for o in friends):
                lone += 1
        previous = current
        for ent, s in current.items():
            swinging[ent] = swinging.get(ent, 0) + 1 if SWING.search(s.get("Seq") or "") else 0
            if swinging[ent] >= 3:
                loops.add((ent, s.get("Seq")))
        seen = {}
        for v in vehicles:  # world.json names no entity: the same name, nearest to where it last was
            key = (v.get("Side"), v.get("Name"))
            old = [k for k in idle if k[:2] == key and k not in seen and far(idle[k]["pos"], v["Pos"]) < 4000]
            k = min(old, key=lambda k: far(idle[k]["pos"], v["Pos"])) if old else key + (len(idle),)
            rec = idle.get(k) or {"anchor": v["Pos"], "since": now, "drove": False, "flagged": False}
            rec["pos"] = v["Pos"]
            if far(rec["anchor"], v["Pos"]) > IDLE_RADIUS:
                rec.update(anchor=v["Pos"], since=now, drove=True, flagged=False)
            elif rec["drove"] and not rec["flagged"] and now - rec["since"] >= IDLE_SECONDS:
                rec["flagged"] = True
                parked.append(f"{v.get('Name')} (order {v.get('Order')}, {v.get('Why')})")
            seen[k] = rec
        idle = seen
    average = sum(shares) / len(shares) if shares else 0
    return [
        ("V10", "war keeps moving", average >= LEAST_ATTACKING,
         f"{average:.0%} of units attacking on average, lowest {min(shares, default=0):.0%}"),
        ("V11", "no vehicle goes idle after driving", not parked, "; ".join(parked[:4]) or "none"),
        ("S10", "nobody runs in alone to die", lone < 3 or lone < deaths * 0.2, f"{lone} of {deaths} who vanished were lone runners"),
        ("S11", "no attack animation loops", not loops, "; ".join(f"#{e} {s}" for e, s in sorted(loops)[:4]) or "none"),
    ]


def main():
    seconds = int(sys.argv[1]) if len(sys.argv) > 1 else 300
    folder = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).resolve().parents[4] / "data" / "tw_live"
    path, samples, stamp, end = folder / "world.json", [], 0, time.time() + seconds
    while time.time() < end:
        try:
            changed = path.stat().st_mtime
            if changed != stamp:
                world = json.loads(path.read_text(encoding="utf-8", errors="replace"))
                stamp = changed
                if not samples or world["T"] > samples[-1]["T"]:
                    samples.append(world)
                else:
                    samples = [world]  # the clock went back: a new war, start over
        except (OSError, ValueError, KeyError):
            pass  # caught mid-write: the next look reads it
        time.sleep(2)
    span = samples[-1]["T"] - samples[0]["T"] if samples else 0
    if span < seconds * 0.7:
        print(f"only {span} game seconds seen in {seconds} s: is the game running with tw_live 1?")
        return 2
    print(f"{samples[-1].get('Map')}: {len(samples)} samples over {span} game seconds")
    results = judge(samples)
    for item, what, passed, detail in results:
        print(f"{'pass' if passed else 'FAIL'}  {item:4} {what}: {detail}")
    return 0 if all(r[2] for r in results) else 1


if __name__ == "__main__":
    sys.exit(main())
