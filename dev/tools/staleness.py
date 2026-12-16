"""What a watched war looked like, from swarm runs made with --war-start --spectate.

    python dev/tools/staleness.py base4s-gm_construct [more tags ...] [--per-run] [--json out.json]

Per run: who holds the ground at the end and since when, how often regions change hands, how the fights went (deaths
within FIGHT_GAP s and FIGHT_R u are one fight; its odds are the men of each side standing round the first death) and
what the generals did. Totals over all runs follow.
"""
import argparse, collections, json, pathlib, statistics, sys

RUNS = pathlib.Path(__file__).resolve().parent / "runs"
FIGHT_GAP, FIGHT_R = 20.0, 1500.0
EVEN, LOPSIDED = 1.5, 2.0  # odds up to EVEN: an even fight; from LOPSIDED: one side picked it well


def fights(deaths):
    out = []
    for d in sorted(deaths, key=lambda e: e["t"]):
        for f in out:
            if d["t"] - f["last"] <= FIGHT_GAP and (d["x"] - f["x"]) ** 2 + (d["y"] - f["y"]) ** 2 <= FIGHT_R ** 2:
                f["last"] = d["t"]
                f["dead"][d["side"]] += 1
                break
        else:
            out.append({"x": d["x"], "y": d["y"], "last": d["t"], "dead": collections.Counter({d["side"]: 1}),
                        "first": d["side"], "mine": d["mine"] + 1, "theirs": d["theirs"]})
    return out


def read(tag):
    path = RUNS / tag / "result.json"
    data = json.loads(path.read_text(encoding="utf-8", errors="replace"))
    events, rows = data.get("war") or [], data.get("rows") or []
    if isinstance(events, dict):
        events = list(events.values())
    if not rows:
        return None
    last = rows[-1]
    held = dict(last.get("sectors") or {})
    total = held.pop("total", 0) or 1
    held.pop("cells", None)
    shares = {side: value / total for side, value in held.items()}
    ranked = sorted(shares.items(), key=lambda kv: -kv[1])
    leader, second = (ranked + [("?", 0), ("?", 0)])[:2]
    # Since when the final leader held at least twice the next side's ground, to the end.
    decided = None
    for row in rows:
        sectors = dict(row.get("sectors") or {})
        sectors.pop("total", None)
        sectors.pop("cells", None)
        mine = sectors.get(leader[0], 0)
        other = max([v for k, v in sectors.items() if k != leader[0]] or [0])
        if mine > 0 and mine >= 2 * other:
            decided = decided if decided is not None else row["t"]
        else:
            decided = None
    owner, flips, takes = {}, 0, 0
    for e in events:
        if e["k"] == "z":
            takes += 1
            if owner.get(e["zone"]) not in (None, e.get("side")):
                flips += 1
            owner[e["zone"]] = e.get("side")
    deaths = [e for e in events if e["k"] == "d"]
    real = [f for f in fights(deaths) if sum(f["dead"].values()) >= 3]
    odds = [max(f["mine"], f["theirs"]) / max(min(f["mine"], f["theirs"]), 1) for f in real]
    gen = last.get("gen") or {}
    if isinstance(gen, list):
        gen = {}
    def total_of(key):
        return sum(g.get(key) or 0 for g in gen.values())
    plans = collections.Counter()
    for g in gen.values():
        plans.update(g.get("plans") or {})
    orders = collections.Counter()
    for row in rows[::10]:
        for squad in row.get("squads") or []:
            orders[squad.get("order") or "none"] += 1
    return {
        "tag": tag, "seconds": last["t"], "extent": (data.get("counters") or {}).get("map_extent"),
        "errors": len(data.get("errors") or []),
        "shares": {k: round(v, 2) for k, v in ranked}, "winner": leader[0], "margin": leader[1] - second[1],
        "decided_at": decided, "takes": takes, "flips": flips, "deaths": len(deaths),
        "lost_by_side": dict(collections.Counter(e["side"] for e in deaths)),
        "fights": len(real), "fight_dead": statistics.mean([sum(f["dead"].values()) for f in real]) if real else 0,
        "men_at_fight": statistics.mean([f["mine"] + f["theirs"] for f in real]) if real else 0,
        "even": sum(o <= EVEN for o in odds), "lopsided": sum(o >= LOPSIDED for o in odds),
        "assaults": total_of("assaults"), "fallbacks": total_of("fallbacks"), "switches": total_of("switches"),
        "gen_orders": total_of("orders"),
        "scouts": total_of("scouts"), "refused": total_of("refused"), "army": max([g.get("army") or 0 for g in gen.values()] or [0]),
        "plans": dict(plans), "squad_orders": dict(orders),
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("tags", nargs="+")
    ap.add_argument("--per-run", action="store_true")
    ap.add_argument("--json")
    args = ap.parse_args()
    runs = []
    for tag in args.tags:
        if not (RUNS / tag / "result.json").exists():
            print(f"{tag}: no result.json", file=sys.stderr)
            continue
        run = read(tag)
        if run:
            runs.append(run)
    if not runs:
        return 1
    if args.per_run:
        print(f"{'run':34}{'s':>5}{'take':>5}{'flip':>5}{'dead':>5}{'fight':>6}{'even':>5}{'lop':>4}{'asslt':>6}{'back':>5}{'switch':>7}  end shares / decided at")
        for r in runs:
            share = " ".join(f"{k} {v:.0%}" for k, v in r["shares"].items())
            print(f"{r['tag'][:33]:34}{r['seconds']:5}{r['takes']:5}{r['flips']:5}{r['deaths']:5}{r['fights']:6}{r['even']:5}{r['lopsided']:4}"
                  f"{r['assaults']:6}{r['fallbacks']:5}{r['switches']:7}  {share} / {r['decided_at']}" + (f"  ERRORS {r['errors']}" if r["errors"] else ""))
    def add(key):
        return sum(r[key] for r in runs)
    fought, decided = add("fights"), [r["decided_at"] for r in runs if r["decided_at"] is not None]
    wins = collections.Counter(r["winner"] for r in runs)
    total = {
        "runs": len(runs), "errors": add("errors"), "winners": dict(wins),
        "decided_runs": len(decided), "median_decided_s": statistics.median(decided) if decided else None,
        "mean_margin": round(statistics.mean(r["margin"] for r in runs), 3),
        "takes_per_run": round(add("takes") / len(runs), 1), "flips_per_run": round(add("flips") / len(runs), 1),
        "deaths_per_run": round(add("deaths") / len(runs), 1),
        "fights_per_run": round(fought / len(runs), 1),
        "men_at_fight": round(statistics.mean(r["men_at_fight"] for r in runs if r["fights"]), 1) if fought else 0,
        "dead_per_fight": round(statistics.mean(r["fight_dead"] for r in runs if r["fights"]), 1) if fought else 0,
        "even_share": round(add("even") / fought, 2) if fought else 0,
        "lopsided_share": round(add("lopsided") / fought, 2) if fought else 0,
        "assaults_per_run": round(add("assaults") / len(runs), 1), "fallbacks_per_run": round(add("fallbacks") / len(runs), 1),
        "switches_per_run": round(add("switches") / len(runs), 1),
        "scouts_per_run": round(add("scouts") / len(runs), 1), "refused_per_run": round(add("refused") / len(runs), 1), "general_orders_per_run": round(add("gen_orders") / len(runs), 1),
        "squad_orders": dict(sum((collections.Counter(r["squad_orders"]) for r in runs), collections.Counter()).most_common()),
        "plans": dict(sum((collections.Counter(r["plans"]) for r in runs), collections.Counter()).most_common()),
    }
    print(json.dumps(total, indent=1))
    if args.json:
        pathlib.Path(args.json).write_text(json.dumps({"total": total, "runs": runs}, indent=1), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
