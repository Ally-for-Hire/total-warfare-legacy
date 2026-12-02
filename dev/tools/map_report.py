"""One row per map of a swarm sweep: the map's size, the war's scale and what it fielded, and what went wrong.

Usage: python dev/tools/map_report.py <tag> [--json]

Reads dev/tools/runs/<tag>-<map>/result.json (and console.log for the war_start line). A map is OK when the war
started (two bases), something fought for it (a vehicle or a squad at the end), and no TW error was recorded.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def row(folder, tag):
    name = os.path.basename(folder)[len(tag) + 1:]
    out = {"map": name, "ok": False, "why": ""}
    res = os.path.join(folder, "result.json")
    log = os.path.join(folder, "console.log")
    text = open(log, encoding="utf-8", errors="replace").read() if os.path.exists(log) else ""
    if not os.path.exists(res):
        out["why"] = "no result (server did not finish: " + ("map not found" if "map load failed" in text.lower() or "CModelLoader::Map_IsValid" in text else "see console.log") + ")"
        return out
    d = json.load(open(res, encoding="utf-8"))
    c = d.get("counters") or {}
    # TW's own errors only: a clone loads other addons too, and theirs are not this sweep's business.
    errors = [e for e in d.get("errors") or [] if re.search(r"lua/tw/|pb_npc_bases|Total Warfare|total_warfare|entities/tw_|\[TW", str(e))]
    out.update(extent=c.get("map_extent", -1), scale=c.get("map_scale", -1), vehicles=c.get("map_vehicles", 1), nav=c.get("nav_source", "?"),
               nodes=c.get("nav_nodes", 0), cap_units=c.get("cap_units", -1), cap_squads=c.get("cap_squads", -1), bases=c.get("end_bases", 0),
               zones=c.get("end_zones", 0), units=c.get("end_units", 0), squads=c.get("end_squads", 0), npcs=c.get("end_npcs", 0),
               errors=len(errors), reason=d.get("reason"), shots=c.get("shots", 0), caps=c.get("caps", 0), inf_lost=c.get("inf_lost_enemy", 0))
    m = re.search(r"war_start: (\w+)", text)
    started = m and m.group(1) == "placed"
    why = []
    if not started:
        f = re.search(r"\[TW\] war: no base spot.*", text)
        why.append("war did not start" + (": " + f.group(0)[:110] if f else ""))
    elif out["bases"] < 2:
        why.append("fewer than two bases at the end")
    if started and out["units"] + out["squads"] == 0:
        why.append("nothing fielded")
    if errors:
        first = errors[0]
        why.append(f"{len(errors)} error(s): " + str(first.get("msg") if isinstance(first, dict) else first)[:110])
    out["ok"] = not why
    out["why"] = "; ".join(why)
    return out


def main(argv):
    if not argv:
        print(__doc__)
        return 1
    tag = argv[0]
    rows = [row(f, tag) for f in sorted(glob.glob(os.path.join(ROOT, "dev", "tools", "runs", tag + "-*")))]
    if "--json" in argv:
        print(json.dumps(rows, indent=1))
        return 0
    print(f"{'map':32} {'ok':3} {'extent':>7} {'scale':>5} {'nav':8} {'capU':>4} {'capSq':>5} {'bases':>5} {'zones':>5} {'units':>5} {'squads':>6} {'shots':>6} {'caps':>4} {'infK':>4}  why")
    for r in sorted(rows, key=lambda r: (r.get("extent") or -1)):
        if "extent" not in r:
            print(f"{r['map']:32} {'NO':3} {'':>7} {'':>5} {'':8} {'':>4} {'':>5} {'':>5} {'':>5} {'':>5} {'':>6} {'':>6} {'':>4} {'':>4}  {r['why']}")
            continue
        print(f"{r['map']:32} {'ok' if r['ok'] else 'NO':3} {r['extent']:>7} {r['scale']:>5.2f} {str(r['nav'])[:8]:8} {r['cap_units']:>4} {r['cap_squads']:>5} "
              f"{r['bases']:>5} {r['zones']:>5} {r['units']:>5} {r['squads']:>6} {r['shots']:>6} {r['caps']:>4} {r['inf_lost']:>4}  {r['why']}")
    good = sum(1 for r in rows if r["ok"])
    print(f"{good} of {len(rows)} maps ok")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
