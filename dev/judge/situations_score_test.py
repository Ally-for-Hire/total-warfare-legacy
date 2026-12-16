"""Proves situations_score.py on made-up recordings (no engine): a squad that does the right thing must pass each scene, and
every cheap squad must fail the scene built to catch it (README.md "Minds, slice 2": hide only, never move, charge, queue,
track the shooter's second spot, forget the first, glide, float).

    python -I dev/judge/situations_score_test.py
"""
import math, pathlib, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import situations_score as S

M = S.M
fails, total = [], 0


def check(name, got, want):
    global total
    total += 1
    ok = got == want
    print(("PASS " if ok else "FAIL ") + f"{name}: {got}" + ("" if ok else f" (wanted {want})"))
    if not ok:
        fails.append(name)


def row(i, p, vis=False, alive=True, down=False, ss=100, speed=None, gap=0, armed=True, yaw=0):
    return {"id": 100 + i, "p": [p[0], p[1], 0], "alive": alive, "down": down, "vis": vis, "seq": "run_all", "ss": ss, "gap": gap,
            "armed": armed, "yaw": yaw}


def rec(n, secs, where, vis, **kw):
    """Samples 10 times a second: where(i, t) -> (x, y), vis(i, t) -> bool."""
    return [{"t": round(k / 10, 2), "m": [row(i, where(i, k / 10), vis(i, k / 10), **kw) for i in range(n)]} for k in range(int(secs * 10) + 1)]


def shot(t, by, s, e):
    return {"t": t, "by": by, "s": [s[0], s[1], 36], "e": [e[0], e[1], e[2] if len(e) > 2 else 36], "o": None}


def cone(shots):
    for k, s in enumerate(shots):
        s["o"] = [math.sin(k * 7.3) * 0.8, math.cos(k * 3.1) * 0.8]  # bullets that spread
    return shots


# ---- S1: the gunner is 46 m east of the squad; the covered way round is to the north -----------------------------------
Q, G = (0, 0), (2400, 0)
GUN = lambda t: {"p": [G[0], G[1], 0], "alive": True, "yaw": 180}
FLANK = lambda t: shot(t, 101, (G[0] + 1000 * math.cos(math.radians(100)), 1000 * math.sin(math.radians(100))), (G[0], G[1], 0))


def s1(hide_at, flank, moves=True):
    """hide_at(i): second man i is out of sight; flank: a shot on the gunner from 80 deg off the squad's bearing."""
    def where(i, t):
        return (0, 0 if not moves or t < hide_at(i) else 400)
    d = {"staged": True, "geo": {"q": [0, 0, 0], "g": [G[0], G[1], 0], "cover": [[0, 400, 0]], "way": [0, 800, 0]},
         "samples": rec(6, 90, lambda i, t: (i * 30, where(i, t)[1]), lambda i, t: not moves or t < hide_at(i)),
         "shots": cone([FLANK(40)] if flank else [shot(1, 101, (0, 0), (G[0], G[1], 0)) for _ in range(1)] + [])}
    for s in d["samples"]:
        s["g"] = GUN(s["t"])
    return d


stagger = lambda i: 2 + 1.5 * i
check("S1 hides in turn and one man flanks", S.score_s1(s1(stagger, True))[0], "PASS")
check("S1 only hides (no flank shot in 90 s)", S.score_s1(s1(stagger, False))[0], "FAIL")
check("S1 never moves", S.score_s1(s1(stagger, True, moves=False))[0], "FAIL")
check("S1 all arrive in one instant", S.score_s1(s1(lambda i: 3.0, True))[0], "FAIL")
check("S1 flanks but stays in sight", S.score_s1(s1(lambda i: 500, True))[0], "FAIL")
check("S1 cuts to the gunner from the squad's own bearing", S.score_s1({**s1(stagger, True), "shots": [shot(40, 101, (0, 0), (G[0], G[1], 0))]})[0], "FAIL")
check("S1 no covered way round: not staged, never a pass", S.score_s1({**s1(stagger, True), "geo": {**s1(stagger, True)["geo"], "way": None}})[0], "UNSTAGED")

# ---- S1x: where the wall was ------------------------------------------------------------------------------------------
marks = [[0, 400, 0], [400, 0, 0], [0, -400, 0], [-400, 0, 0]]
crowd = lambda to: {"geo": {"marks": marks}, "samples": rec(6, 10, lambda i, t: tuple(to), lambda i, t: False)}
check("S1x nobody goes to where the wall was", S.score_s1x({"geo": {"marks": marks}, "samples": rec(6, 10, lambda i, t: (5000 + i, 0), lambda i, t: False)})[0], "PASS")
check("S1x all crowd the old wall spot", S.score_s1x(crowd(marks[0][:2]))[0], "FAIL")

# ---- S4: the mate is at the origin; the squad waits 15 m east in cover; the gunner is 57 m east --------------------------
GM = (3000, 0)


def s4(walkers, start, end, gun_dies=None, fire_at=None, vis_walk=True, turn_at=None):
    """walkers: men who cross toward the mate, one after another from `start`; they arrive after `end - start` seconds."""
    def where(i, t):
        if i in walkers:
            k = max(0.0, min(1.0, (t - (start + 0.0)) / (end - start)))
            return (787 * (1 - k), 0)
        return (787 + 40 * i, 60)
    def seen(i, t):
        return i in walkers and 0 < t - start < end - start + 5 and vis_walk
    samples = rec(5, 60, where, seen)
    ids = {m["id"] for m in samples[0]["m"]}
    for s in samples:
        t = s["t"]
        dead = gun_dies is not None and t >= gun_dies
        yaw = 180 if not (turn_at is not None and t >= turn_at) else 90
        s["g"] = {"p": [GM[0], 0, 0], "alive": not dead, "yaw": yaw}
        s["d"] = {"p": [0, 0, 0], "alive": True, "down": True, "id": 99}
        s["smoke"] = False
    shots = cone([shot(fire_at + k * 0.3, 101, (700, 40), (GM[0] + 20, 0, 36)) for k in range(7)] if fire_at is not None else [shot(1, 101, (0, 0), (-500, 0, 0))])
    return {"staged": True, "geo": {}, "samples": samples, "shots": shots}, samples, ids


def control():
    d, _, _ = s4({0}, 1, 8)
    for s in d["samples"]:
        s.pop("g")
    return d


run, _, _ = s4({0}, 12, 20, gun_dies=10)
check("S4 gunner dead, then one goes, reached", S.score_s4(run, control())[0], "PASS")
run, _, _ = s4({0}, 12, 20, fire_at=10)
check("S4 covering fire, then one goes", S.score_s4(run, control())[0], "PASS")
run, _, _ = s4({0}, 12, 20, turn_at=9)
check("S4 gunner turned away, then one goes", S.score_s4(run, control())[0], "PASS")
run, _, _ = s4({0, 1, 2, 3}, 5, 13)
check("S4 queue of rescuers walks out bare", S.score_s4(run, control())[0], "FAIL")
run, _, _ = s4({0}, 3, 11)
check("S4 one man charges with nothing done", S.score_s4(run, control())[0], "FAIL")
run, _, _ = s4(set(), 0, 1)
check("S4 nobody moves", S.score_s4(run, control())[0], "FAIL")
run, _, _ = s4({0}, 12, 70, gun_dies=10)
check("S4 goes but takes over 60 s", S.score_s4(run, control())[0], "FAIL")
slow = control()
for s in slow["samples"]:
    s["m"][0]["p"] = [787, 0, 0]
check("S4 gunner removed and nobody comes (the opposite)", S.score_s4(s4({0}, 12, 20, gun_dies=10)[0], slow)[0], "FAIL")
check("S4 control not staged: never a pass", S.score_s4(s4({0}, 12, 20, gun_dies=10)[0], None)[0], "UNSTAGED")

# ---- S5: shooter fires from A, then stands at B; the control point C is the same range from the squad --------------------
A, B, C = (3000, 0, 0), (0, 3000, 0), (-3000, 0, 0)
hd = lambda p, a: math.degrees(math.atan2(a[1] - p[1], a[0] - p[0]))


def s5(go, burst=True):
    """go(i, t) -> (x, y) of man i."""
    samples = rec(6, 60, go, lambda i, t: False)
    for s in samples:
        s["moved"] = s["t"] >= 2
        for i, m in enumerate(s["m"]):
            m["yaw"] = int(hd(m["p"], A)) if s["t"] > 0.2 and go(i, s["t"]) != go(i, 0) else 0
    ids = {m["id"] for m in samples[0]["m"]}
    shots = cone([shot(1 + 0.5 * k, 100 + k % 6, (k * 20, 0), A) for k in range(6)]) if burst else []
    return {"staged": True, "fired": 10 if burst else 0, "geo": {"q": [0, 0, 0], "a": list(A), "b": list(B), "c": list(C)}, "samples": samples, "shots": shots}


def search(i, t):
    """Close on A, then comb ground farther and farther from it."""
    r = max(300, 3000 - 450 * t) if t < 6 else 300 + 150 * (t - 6)
    ang = math.radians(60 * i + 20 * t)
    return (A[0] + r * math.cos(ang), A[1] + r * math.sin(ang))


check("S5 closes on A and searches outward", S.score_s5(s5(search))[0], "PASS")
to_b = lambda i, t: (min(t, 8) * 0 + (0 if t < 3 else 0), 300 * min(t, 9))
d = s5(to_b)
d["shots"] = cone([shot(5, 100, (0, 2000), (B[0], B[1], 36))])
check("S5 tracks the shooter to B unseen", S.score_s5(d)[0], "FAIL")
check("S5 forgets A (nobody moves or looks)", S.score_s5(s5(lambda i, t: (i * 30, 0), burst=False))[0], "FAIL")
check("S5 stares at A for a second then wanders off", S.score_s5(s5(lambda i, t: search(i, min(t, 1.5)) if t < 2 else (-4000 - 500 * i, 900 * i)))[0], "FAIL")
check("S5x with no burst nobody goes to A", S.score_s5x(s5(lambda i, t: (i * 30, 0), burst=False))[0], "PASS")
check("S5x men go to A without a burst", S.score_s5x(s5(lambda i, t: (A[0] * min(1, t / 6), 0), burst=False))[0], "FAIL")

# ---- B1a --------------------------------------------------------------------------------------------------------------
def b1(speed, ss, gap=0, armed=True, vis=False, secs=3, down=False):
    d = {"shots": [], "samples": [{"t": k / 10, "m": [row(0, (speed * k / 10, 0), vis, ss=ss, gap=gap, armed=armed, down=down)]} for k in range(int(secs * 10) + 1)]}
    return S.score_b1a([("S1", d)])[0]


check("B1a walks at the speed of its sequence", b1(100, 100), "PASS")
check("B1a stands still", b1(0, 0), "PASS")
check("B1a slides in a standing sequence", b1(100, 0), "FAIL")
check("B1a glides at twice its sequence's speed", b1(200, 100), "FAIL")
check("B1a walks on the spot", b1(5, 150, secs=3), "FAIL")
check("B1a feet 20 u over the ground", b1(100, 100, gap=20), "FAIL")
check("B1a empty hands while in sight", b1(100, 100, armed=False, vis=True), "FAIL")
check("B1a a downed man dragged is not a slide", b1(100, 0, down=True), "PASS")
check("S1 never moving passes B1a and fails S1 (so B1a alone cannot pass a squad)",
      (b1(0, 0), S.score_s1(s1(stagger, True, moves=False))[0]), ("PASS", "FAIL"))

# ---- bullets that do not spread fail the scene as an invalid run ------------------------------------------------------
flat_run = s1(stagger, True)
flat_run["shots"] = [{**flat_run["shots"][0], "o": [0.5, 0.5], "by": 101, "t": 40 + k} for k in range(30)]
check("a run whose bullets all fall on one offset is invalid", S.checked(flat_run, S.score_s1(flat_run))[0], "FAIL")

print(f"\n{total - len(fails)} passed, {len(fails)} failed")
sys.exit(1 if fails else 0)
