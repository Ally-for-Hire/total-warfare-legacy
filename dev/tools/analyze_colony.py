"""Colony section of a selftest run (dev/docs/COLONY.md, STATE 2n). Used by analyze.py for a --colony job.

Each probe row carries `colony` (TW.Colony.Stats(): settlements with their DONE works, build in progress and its stage,
roads, unconnected links) and `ents`/`npcs`/`structures`. Gates:
  colony_founding  a settlement has every founding kind DONE (hq, house, depot, workshop)
  colony_roads     every settlement with DONE works has roads and no unconnected link at the end
  colony_flat      after the last DONE count change the entity count stays within FLAT_TOL; needs FLAT_MIN_S of tail
Self-test on synthetic rows: python dev/tools/analyze_colony.py --selftest
"""
import sys

FOUNDING = ("hq", "house", "depot", "workshop")
FLAT_TOL = 10      # entities: room for a soldier respawned or a crate swapped, not for a growing pile
FLAT_MIN_S = 60    # seconds of tail after the last finished building, or flatness is not shown
GATES = ["no_pb_errors", "colony_founding", "colony_roads", "colony_flat", "restored"]


def settlements(row):
    col = row.get("colony") or {}
    lst = col.get("List") or []
    return lst if isinstance(lst, list) else list(lst.values())


def works(s):
    w = s.get("Works") or []
    return list(w) if isinstance(w, list) else list(w.values())


def done_count(row):
    return sum(len(works(s)) for s in settlements(row))


def gates(rows):
    last = rows[-1] if rows else {}
    final = settlements(last)
    founding = any(all(k in works(s) for k in FOUNDING) for s in final)
    built = [s for s in final if works(s)]
    roads = bool(built) and all((s.get("Roads") or 0) > 0 and (s.get("Unconnected") or 0) == 0 for s in built)
    change_t, prev = None, None
    for x in rows:
        n = done_count(x)
        if n != prev: change_t, prev = x["t"], n
    tail = [x["ents"] for x in rows if change_t is not None and x["t"] >= change_t]
    span = rows[-1]["t"] - change_t if rows and change_t is not None else 0
    flat = bool(tail) and span >= FLAT_MIN_S and max(tail) - min(tail) <= FLAT_TOL
    return {"colony_founding": founding, "colony_roads": roads, "colony_flat": flat,
            "colony_numbers": {"last_build_t": change_t, "tail_s": span, "tail_ents": [min(tail), max(tail)] if tail else None,
                               "final": [(s.get("Id"), works(s), s.get("Roads"), s.get("Unconnected")) for s in final]}}


def report(rows):
    print("colony: t | settlements | done works | build (stage) | roads | unconnected | npcs | structures | ents")
    prev = None
    for x in rows:
        ss = settlements(x)
        line = (len(ss), done_count(x), ",".join(f"{s.get('Build')}({s.get('BuildStage')})" for s in ss if s.get("Build")) or "-",
                sum(s.get("Roads") or 0 for s in ss), sum(s.get("Unconnected") or 0 for s in ss), x.get("npcs"), x.get("structures"))
        if line != prev or x is rows[-1]:  # a line per change, and the last
            print(f"  {x['t']:>6} | " + " | ".join(str(v) for v in line) + f" | {x.get('ents')}")
        prev = line
    why = ((rows[-1].get("colony") or {}).get("Why")) if rows else None
    if why: print("colony: last reason the tick gave:", why)
    for s in settlements(rows[-1]) if rows else []:
        print(f"colony: settlement {s.get('Id')} people {s.get('People')}/{s.get('Beds')} stock {s.get('Stock')} works {works(s)}"
              + (f" | waiting: {s.get('Why')}" if s.get("Why") else "") + (f" | builder: {s.get('Builder')}" if s.get("Builder") else ""))


def selftest():
    def row(t, ents, ws, roads=3, unc=0):
        return {"t": t, "ents": ents, "npcs": 3, "structures": len(ws),
                "colony": {"List": [{"Id": 1, "Works": list(ws), "Roads": roads, "Unconnected": unc}]}}
    good = [row(0, 100, []), row(50, 120, FOUNDING[:2]), row(100, 140, FOUNDING), row(200, 145, FOUNDING)]
    g = gates(good)
    cases = [
        ("good run passes every gate", g["colony_founding"] and g["colony_roads"] and g["colony_flat"]),
        ("missing workshop fails founding", not gates(good[:2] + [row(200, 140, FOUNDING[:3])])["colony_founding"]),
        ("an unconnected building fails roads", not gates(good[:3] + [row(200, 145, FOUNDING, unc=1)])["colony_roads"]),
        ("no roads fails roads", not gates(good[:3] + [row(200, 145, FOUNDING, roads=0)])["colony_roads"]),
        ("nothing built fails roads", not gates([row(0, 100, []), row(100, 100, [])])["colony_roads"]),
        ("growing entities fail flat", not gates(good[:3] + [row(200, 140 + FLAT_TOL + 1, FOUNDING)])["colony_flat"]),
        ("a short tail fails flat", not gates(good[:3] + [row(100 + FLAT_MIN_S - 1, 140, FOUNDING)])["colony_flat"]),
        ("Lua arrays read as JSON objects still count", done_count({"colony": {"List": {"1": {"Works": {"1": "hq", "2": "house"}}}}}) == 2),
    ]
    bad = [n for n, ok in cases if not ok]
    print(f"analyze_colony selftest: {len(cases) - len(bad)} passed, {len(bad)} failed" + ("".join(f"\n  FAIL {n}" for n in bad)))
    return 1 if bad else 0


if __name__ == "__main__" and "--selftest" in sys.argv:
    sys.exit(selftest())
