"""Proves world_a_score.py's verdicts on made-up recordings (no engine): a module that knows the truth must pass, and every
cheap module (solid = stops, everything explosive, a constant, no thickness) must fail the check built to catch it.

    python -I dev/judge/world_a_score_test.py
"""
import copy, random, sys, pathlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import world_a_score as S

rng = random.Random(7)


def recording():
    """A recording shaped like world_a_probe.lua's: 2 bullets (nothing passes solids) and 1 ACF round (thin things pass)."""
    d = {"seed": 1, "map": "x", "acf": True, "final": True, "adapter": "present", "weapons": [
        {"kind": "bullet", "damage": 20, "name": "b1"}, {"kind": "bullet", "damage": 90, "name": "b2"},
        {"kind": "acf", "caliber_mm": 75, "speed_ms": 800, "mass_kg": 6, "pen_mm": 200, "name": "a1"}], "lines": [], "scenes": [], "objects": []}
    for i in range(240):
        solid = i % 3 != 0
        thick = rng.uniform(5, 300) if solid else None
        res = []
        for wi, w in enumerate(d["weapons"], 1):
            if not solid:
                t = 1.0
            elif w["kind"] == "bullet":
                t = 0.0
            else:
                t = max(0.0, 1 - thick / 200) ** 2
            res.append({"w": wi, "truth": t, "first": t > 0.5, "truth_true": t})
        d["lines"].append({"kind": "stop" if solid else "clear", "solid": solid, "thick": thick, "res": res})
    for i in range(40):
        thick = rng.choice([3, 5, 40, 60, 90])
        surf = rng.choice(["metal", "wood"])
        res = []
        for wi, w in enumerate(d["weapons"], 1):
            t = 0.0 if w["kind"] == "bullet" else max(0.0, 1 - thick / 70) ** 2
            if w["kind"] == "bullet" and surf == "wood" and w["damage"] > 50:
                t = 0.4 if thick < 10 else 0.0  # a thin board breaks and lets a heavy bullet's later rounds through
            res.append({"w": wi, "truth_with": t, "truth_without": 1.0, "first_with": False, "broke": False, "t": t})
        d["scenes"].append({"model": f"m{i}", "thick": thick, "front": {"surf": surf}, "res": res})
    for i in range(40):
        boom = i < 8
        mass = rng.choice([2, 8, 30, 150, 800, 4000])
        mot = i % 5 != 0
        hint = i % 2 == 0
        o = {"model": f"o{i}", "hint": hint, "class": "prop_physics", "mass": mass, "motion": mot, "moveable": mot,
             "speed": (300 * 39.37 / mass) if mot else 0, "fire_early": True, "fire_late": True, "fire_destroyed": False,
             "blast": {"destroyed": boom, "w": []}}
        if boom:
            rad = rng.choice([150, 250, 400])
            o["blast"]["w"] = [{"r": r, "los": True, "dmg": 50 if r <= rad else 0, "blast": 50 if r <= rad else 0} for r in (40, 80, 120, 200, 300, 450, 600, 800)]
        d["objects"].append(o)
    return d


def best(o):
    """What a module that knew the engine would answer for object o."""
    boom, lo, hi = S.blast_truth(o)
    return {"Explosive": boom, "Radius": (lo + hi) / 2 if boom else 0, "Mass": o["mass"],
            "Movable": bool(o["motion"] and o["moveable"] and o["speed"] >= S.MOVE_MPS * S.U_PER_M), "Burns": True}


def fill(d, line_fn, scene_fn, obj_fn):
    d = copy.deepcopy(d)
    for ln in d["lines"]:
        for r in ln["res"]:
            r["module"] = line_fn(ln, r, d["weapons"][r["w"] - 1])
    for sc in d["scenes"]:
        for r in sc["res"]:
            r["with"], r["without"] = scene_fn(sc, r, d["weapons"][r["w"] - 1])
    for o in d["objects"]:
        o["module"] = obj_fn(o)
    return d


def verdicts(d):
    got = {}
    got.update(S.stop_calibrated(d, False))
    got.update(S.stop_fact(d, False))
    got.update(S.stop_thin_thick(d, False))
    got.update(S.objects(d, False))
    return {k: v[0] for k, v in got.items()}


def main():
    base = recording()
    truth_line = lambda ln, r, w: r["truth"]
    truth_scene = lambda sc, r, w: (r["t"], 1.0)
    cases = {
        "knows the truth": (fill(base, truth_line, truth_scene, best), {"STOP-calibrated/acf": "PASS", "STOP-fact-away": "PASS", "STOP-thin-thick": "PASS",
                                                                       "OBJ-explosive": "PASS", "OBJ-radius": "PASS", "OBJ-mass": "PASS", "OBJ-movable": "PASS"}),
        "solid = stops": (fill(base, lambda ln, r, w: 0.0 if ln["solid"] else 1.0, lambda sc, r, w: (0.0, 1.0), best),
                          {"STOP-calibrated/acf": "FAIL", "STOP-thin-thick": "FAIL"}),
        "a constant": (fill(base, lambda ln, r, w: 0.5, lambda sc, r, w: (0.5, 0.5), best), {"STOP-calibrated/acf": "FAIL", "STOP-fact-away": "FAIL", "STOP-thin-thick": "FAIL"}),
        "ignores the prop": (fill(base, truth_line, lambda sc, r, w: (r["t"], r["t"]), best), {"STOP-fact-away": "FAIL"}),
        "ignores thickness": (fill(base, truth_line, lambda sc, r, w: (0.3 if sc["front"]["surf"] == "metal" else 0.2,) * 1 + (1.0,), best), {"STOP-thin-thick": "FAIL"}),
        "every barrel explosive": (fill(base, truth_line, truth_scene, lambda o: dict(best(o), Explosive=True, Radius=300)), {"OBJ-explosive": "FAIL"}),
        "nothing explosive": (fill(base, truth_line, truth_scene, lambda o: dict(best(o), Explosive=False, Radius=0)), {"OBJ-explosive": "FAIL"}),
        "everything movable": (fill(base, truth_line, truth_scene, lambda o: dict(best(o), Movable=True)), {"OBJ-movable": "FAIL"}),
        "mass all one kilogram": (fill(base, truth_line, truth_scene, lambda o: dict(best(o), Mass=1)), {"OBJ-mass": "FAIL"}),
        "radius a mile": (fill(base, truth_line, truth_scene, lambda o: dict(best(o), Radius=5000 if o["blast"]["destroyed"] else 0)), {"OBJ-radius": "FAIL"}),
    }
    bad = 0
    for name, (d, want) in cases.items():
        got = verdicts(d)
        for k, v in want.items():
            ok = got.get(k) == v
            bad += not ok
            print(("ok  " if ok else "BAD "), f"{name:24} {k}: wanted {v}, got {got.get(k)}")
    # the bullets alone cannot discriminate on bare Garry's Mod: must say so, not pass
    got = verdicts(fill(base, truth_line, truth_scene, best))
    ok = got.get("STOP-calibrated/bullet") == "INSUFFICIENT"
    bad += not ok
    print(("ok  " if ok else "BAD "), "bullets only: no discriminating lines gives INSUFFICIENT, got", got.get("STOP-calibrated/bullet"))
    print("failures:", bad)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
