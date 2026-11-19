"""Summarize a selftest run: python tools/analyze.py <tag> [--units]"""
import json, pathlib, sys

run = pathlib.Path(__file__).resolve().parent / "runs" / sys.argv[1]
r = json.loads((run / "result.json").read_text())
rows = r["rows"]
print("reason:", r["reason"], "| samples:", len(rows), "| counters:", r["counters"])
print("errors captured:", len(r["errors"]))
for e in r["errors"][:15]:
    print("  ERR", e[:300])
print("notes:")
for n in r["notes"][:60]:
    print("  ", n)
bad = [l for l in r["library"] if l.get("err")]
print("library entries with errors:", len(bad))
for l in bad:
    print("  ", l["name"], "->", l["err"])
if rows:
    def series(k):
        return [x.get(k) or 0 for x in rows]
    pb = series("pb_avg"); p99 = series("pb_p99"); tick = series("tick_avg"); tmax = series("tick_max")
    print(f"PB avg ms: mean {sum(pb)/len(pb):.3f} max {max(pb):.3f} | PB p99 max {max(p99):.3f} | PB peak {max(series('pb_peak')):.2f}")
    print(f"server tick interval: mean {sum(tick)/len(tick):.2f} ms, worst {max(tmax):.1f} ms (15.15 = on time)")
    last = rows[-1]
    print("paste:", last.get("paste"), "| queue:", last.get("queue"), "| ents:", last.get("ents"), "| npcs:", last.get("npcs"))
    print("bases:", last["bases"])
    print("zones:", last["zones"])
    print("squads:", last.get("squads"))
    print("bot hostile over time:", [(x["t"], x.get("bot_hostile")) for x in rows[::15]])
    if "--units" in sys.argv:
        for x in rows[::10]:
            print(f"t={x['t']}")
            for u in x["units"]:
                print("   ", u)
    # Movement per unit
    first, moved = {}, {}
    for x in rows:
        for u in x["units"]:
            if u.get("pos"):
                first.setdefault(u["id"], (u["pos"], u["name"], u["type"]))
                f = first[u["id"]][0]
                d = ((u["pos"][0]-f[0])**2 + (u["pos"][1]-f[1])**2) ** 0.5
                moved[u["id"]] = max(moved.get(u["id"], 0), d)
    for i, d in moved.items():
        print(f"  unit {i} {first[i][1]} ({first[i][2]}) max displacement {d:.0f}u")
