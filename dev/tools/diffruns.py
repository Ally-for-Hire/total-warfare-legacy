"""Compare two runs' key metrics side by side.

  python dev/tools/diffruns.py <run A> <run B> [--json]

Run = a tag under dev/tools/runs/ or a folder path. A is the baseline: the delta column is B - A. Metrics come from
result.json (probe samples, counters, errors) and, when present, debug/*.json (flight-recorder events by kind).
Typical use: overhead of the recorder (python dev/tools/debugrun.py --ab ...), or before/after a change.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import timeline  # noqa: E402


def metrics(run):
    m = {}
    res = run / "result.json"
    if res.exists():
        r = json.loads(res.read_text(encoding="utf-8", errors="replace"))
        rows = r.get("rows") or []

        def series(k):
            return [x.get(k) or 0 for x in rows]
        if rows:
            pb, tick = series("tw_avg"), series("tick_avg")
            m["TW ms/tick mean"] = sum(pb) / len(pb)
            m["TW ms/tick max (avg)"] = max(pb)
            m["TW p99 ms max"] = max(series("tw_p99"))
            m["TW peak ms"] = max(series("tw_peak"))
            m["server tick mean ms"] = sum(tick) / len(tick)
            m["server worst tick ms"] = max(series("tick_max"))
            m["Lua KB last"] = series("lua_kb")[-1]
            m["samples"] = len(rows)
        for k, v in sorted((r.get("counters") or {}).items()):
            if isinstance(v, (int, float)):
                m["count " + k] = v
        m["errors captured"] = len(r.get("errors") or [])
        m["outside error kinds"] = len(r.get("outside") or {})
        m["reason"] = r.get("reason")
    mode = run / "debug_mode.txt"
    m["debug recorder"] = mode.read_text().strip() if mode.exists() else ("dumps" if (run / "debug").is_dir() else "off")
    if (run / "debug").is_dir():
        data = timeline.load(run)
        m["debug dumps"] = len(data["dumps"])
        for e in data["events"]:
            key = "event " + str(e.get("k"))
            m[key] = m.get(key, 0) + 1
        perf = None
        for f in sorted((run / "debug").glob("*_live.json")):
            perf = (json.loads(f.read_text(encoding="utf-8", errors="replace")) or {}).get("perf")
        if perf:
            m["recorder ms/poll"] = perf.get("recorder_ms") or 0
            m["invariant ms/check"] = perf.get("invariant_ms") or 0
    return m


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 2:
        sys.exit(__doc__)
    a, b = (timeline.run_dir(x) for x in args)
    for r in (a, b):
        if not r.is_dir():
            sys.exit(f"no run folder {r}")
    ma, mb = metrics(a), metrics(b)
    if "--json" in sys.argv:
        print(json.dumps({"a": ma, "b": mb}, indent=1))
        return
    keys = list(ma) + [k for k in mb if k not in ma]
    print(f"{'metric':<26} {a.name[:22]:>22} {b.name[:22]:>22} {'delta':>10} {'%':>7}")
    for k in keys:
        va, vb = ma.get(k), mb.get(k)
        if isinstance(va, (int, float)) and isinstance(vb, (int, float)) and not isinstance(va, bool):
            d = vb - va
            pct = f"{d / va * 100:+.0f}%" if va else ""
            f = "{:>22d}" if isinstance(va, int) and isinstance(vb, int) else "{:>22.3f}"
            print(f"{k:<26} " + f.format(va) + " " + f.format(vb) + f" {d:>+10.3f} {pct:>7}")
        else:
            print(f"{k:<26} {str(va):>22} {str(vb):>22}")


if __name__ == "__main__":
    main()
