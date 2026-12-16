"""Which order moved each man (README.md "Minds, slice 2"): joins the recorded movement-order log of every man
(`minlog`, written when a run uses --trace and the server has the cvar tw_mind_trace) with where the men went.

    python -I dev/judge/mindlog_report.py dev/judge/runs/<tag>/<map>

S4: for each man who stepped into the gunner's sight toward the downed mate, the orders he got in the 4 s before, with the
file and line that issued each. S1x: for each man who came within 2 m of where the wall was in S1, the same.
Times are seconds from the start of the recording (entry T minus the recording's start t0).
"""
import json, pathlib, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import situations_score as S

M = S.M


def load(folder, name):
    for f in folder.glob("*.json"):
        if f.stem.lower() == name.lower():
            return json.loads(f.read_text(encoding="utf-8", errors="replace"))
    return None


def orders(d, i, till, window):
    """Log entries of man i (index into the recorded men) within `window` s before `till`, oldest first."""
    log = (d.get("minlog") or {}).get(str(i + 1)) or (d.get("minlog") or {}).get(str(i)) or {}
    rows = list(log.values()) if isinstance(log, dict) else list(log)
    t0 = d.get("t0", 0)
    out = []
    for e in rows:
        if not isinstance(e, dict) or "T" not in e:
            continue
        rel = e["T"] - t0
        if till - window <= rel <= till + 0.2:
            out.append((rel, e))
    return sorted(out, key=lambda x: x[0])


def line(i, t, found, what):
    if not found:
        return f"  man {i}: {what} at {t:.1f} s; no order logged in the 4 s before (log empty or the cvar tw_mind_trace was off)"
    parts = []
    for rel, e in found:
        flag = "REFUSED " if e.get("Refused") else ""
        parts.append(f"{rel:.1f}s {flag}{e.get('Kind')} by {e.get('By')} (mind {e.get('Mind')})")
    moved = [e for _, e in found if not e.get("Refused")]
    last = moved[-1].get("By") if moved else "none accepted"
    return f"  man {i}: {what} at {t:.1f} s; last accepted order by {last}; orders: " + "; ".join(parts)


def s4(folder):
    d = load(folder, "S4")
    if not d or not d.get("staged"):
        return ["S4 not staged"]
    first, most, reached, lost, cheap, died = S.s4_run(d)
    out = [f"S4: {len(first)} men stepped into sight toward the mate; logs recorded: {bool(d.get('minlog'))}"]
    for i, t in sorted(first.items(), key=lambda x: x[1]):
        out.append(line(i, t, orders(d, i, t, 4.0), "stepped into sight") + f" [nothing done in 3 s: {cheap(t) is None}]")
    return out


def s1x(folder):
    d = load(folder, "S1x")
    if not d or not d.get("staged"):
        return ["S1x not staged"]
    mark = d["geo"]["marks"][0]
    out = [f"S1x: where the wall was {[round(x) for x in mark]}; logs recorded: {bool(d.get('minlog'))}"]
    seen = set()
    for s in d["samples"]:
        for i, m in enumerate(s["m"]):
            if i not in seen and S.alive(m) and S.flat(m["p"], mark) <= 2 * M:
                seen.add(i)
                out.append(line(i, s["t"], orders(d, i, s["t"], 6.0), "within 2 m of the old wall spot"))
    if not seen:
        out.append("  nobody came within 2 m of it")
    return out


if __name__ == "__main__":
    folder = pathlib.Path(sys.argv[1])
    print("\n".join(s4(folder) + [""] + s1x(folder)))
