"""Readable timeline and a self-contained HTML map of one run folder.

  python dev/tools/timeline.py <run tag | path>  [--kind death,stall] [--unit 7] [--limit 400] [--no-html]

Reads dev/tools/runs/<tag>/: debug/*.json (TW flight-recorder dumps, see dev/docs/DEBUGGING.md) and result.json
(probe samples). Prints the merged event timeline and writes <run>/timeline.html: unit tracks, deaths,
captures, zones and bases on a top-down map, plus a filterable event table. Works with either source alone.
"""
import argparse
import html
import json
import pathlib
import sys

RUNS = pathlib.Path(__file__).resolve().parent / "runs"
PALETTE = ["#e5534b", "#4b8fe5", "#3fb950", "#d29922", "#a371f7", "#39c5cf"]


def run_dir(arg):
    p = pathlib.Path(arg)
    return p if p.is_dir() else RUNS / arg


def load(run):
    """-> dict(events, tracks, zones, bases, meta, result, dumps). Events are deduplicated across dumps."""
    out = {"events": [], "tracks": {}, "zones": [], "bases": [], "meta": {}, "result": None, "dumps": []}
    dumps = []
    for f in sorted((run / "debug").glob("*.json")) if (run / "debug").is_dir() else []:
        try:
            dumps.append(json.loads(f.read_text(encoding="utf-8", errors="replace")))
            out["dumps"].append(f.name)
        except (ValueError, OSError) as e:
            print(f"skip {f.name}: {e}", file=sys.stderr)
    seen = set()
    for d in sorted(dumps, key=lambda d: (d.get("meta") or {}).get("events_total") or 0):
        meta = d.get("meta") or {}
        if not meta.get("unit") and (meta.get("events_total") or 0) >= (out["meta"].get("events_total") or -1):
            out["meta"] = meta  # the fullest whole-run dump wins for zones/bases/meta
            out["zones"], out["bases"] = d.get("zones") or [], d.get("bases") or []
        for e in d.get("events") or []:
            key = (e.get("t"), e.get("k"), e.get("u"), e.get("m"))
            if key not in seen:
                seen.add(key)
                out["events"].append(e)
        for uid, t in (d.get("tracks") or {}).items():
            pts = t.get("pts") or []
            cur = out["tracks"].get(uid)
            if not cur or len(pts) // 3 > len(cur["pts"]):
                out["tracks"][uid] = {"base": t.get("base"), "role": t.get("role"), "name": t.get("name"), "dead": t.get("dead"),
                                      "pts": [(pts[i], pts[i + 1], pts[i + 2]) for i in range(0, len(pts) - 2, 3)]}
    t0 = out["meta"].get("t0") or 0
    res = run / "result.json"
    if res.exists():
        r = json.loads(res.read_text(encoding="utf-8", errors="replace"))
        out["result"] = r
        start = r.get("start") or 0
        probe_tracks = {}
        for row in r.get("rows") or []:
            for u in row.get("units") or []:
                if u.get("pos"):
                    tr = probe_tracks.setdefault(str(u["id"]), {"base": u.get("base"), "role": u.get("type"), "name": u.get("name"), "dead": False, "pts": []})
                    tr["pts"].append((u["pos"][0], u["pos"][1], row.get("t", 0)))
        for uid, tr in probe_tracks.items():  # probe samples every second: denser than recorder tracks
            if len(tr["pts"]) > len((out["tracks"].get(uid) or {}).get("pts") or []):
                tr["dead"] = (out["tracks"].get(uid) or {}).get("dead")
                out["tracks"][uid] = tr
        if not out["events"]:
            for n in r.get("notes") or []:
                out["events"].append({"t": None, "k": "note", "m": n})
        out["probe_offset"] = start - t0
    out["events"].sort(key=lambda e: (e.get("t") is None, e.get("t") or 0))
    out["t0"] = t0
    return out


def fmt_event(e, t0):
    t = e.get("t")
    ts = f"{t - t0:8.1f}" if isinstance(t, (int, float)) else "       -"
    u = f"u{e['u']}" if e.get("u") is not None else "-"
    return f"[{ts}] {str(e.get('k')):<9} {u:<5} {str(e.get('b') or '-')[:10]:<10} {e.get('m') or ''}"


def base_colors(data):
    cols, i = {}, 0
    for b in data["bases"]:
        c = b.get("col")
        if c and len(c) == 3:
            cols[b.get("name")] = "#%02x%02x%02x" % tuple(max(0, min(255, int(v))) for v in c)
    for tr in data["tracks"].values():
        if tr.get("base") not in cols:
            cols[tr.get("base")] = PALETTE[i % len(PALETTE)]
            i += 1
    return cols


def write_html(run, data, path):
    cols = base_colors(data)
    pts = [(x, y) for tr in data["tracks"].values() for x, y, _ in tr["pts"]]
    pts += [(z["pos"][0], z["pos"][1]) for z in data["zones"] if z.get("pos")] + [(b["pos"][0], b["pos"][1]) for b in data["bases"] if b.get("pos")]
    pts += [(e["d"]["pos"][0], e["d"]["pos"][1]) for e in data["events"] if isinstance(e.get("d"), dict) and isinstance(e["d"].get("pos"), list)]
    if not pts:
        pts = [(0, 0), (1, 1)]
    x0, x1 = min(p[0] for p in pts), max(p[0] for p in pts)
    y0, y1 = min(p[1] for p in pts), max(p[1] for p in pts)
    pad = max(x1 - x0, y1 - y0, 1) * 0.05 + 200
    x0, x1, y0, y1 = x0 - pad, x1 + pad, y0 - pad, y1 + pad
    size = 900
    k = size / max(x1 - x0, y1 - y0)

    def sx(x): return (x - x0) * k

    def sy(y): return (y1 - y) * k  # world +y is up on the map

    t0 = data["t0"]
    svg = [f'<svg viewBox="0 0 {size} {size}" xmlns="http://www.w3.org/2000/svg">', f'<rect width="{size}" height="{size}" class="bg"/>']
    for z in data["zones"]:
        if z.get("pos"):
            c = cols.get(z.get("owner"), "#888")
            svg.append(f'<circle cx="{sx(z["pos"][0]):.1f}" cy="{sy(z["pos"][1]):.1f}" r="{max(3, (z.get("r") or 0) * k):.1f}" fill="{c}" fill-opacity="0.12" stroke="{c}" stroke-dasharray="4 3">'
                       f'<title>zone {html.escape(str(z.get("name")))} owner {html.escape(str(z.get("owner") or "neutral"))}</title></circle>')
            svg.append(f'<text x="{sx(z["pos"][0]):.1f}" y="{sy(z["pos"][1]):.1f}" class="lbl">{html.escape(str(z.get("name")))}</text>')
    for b in data["bases"]:
        if b.get("pos"):
            c = cols.get(b.get("name"), "#888")
            svg.append(f'<rect x="{sx(b["pos"][0]) - 7:.1f}" y="{sy(b["pos"][1]) - 7:.1f}" width="14" height="14" fill="{c}"><title>base {html.escape(str(b.get("name")))}</title></rect>')
    for uid, tr in sorted(data["tracks"].items(), key=lambda kv: int(kv[0]) if kv[0].isdigit() else 0):
        if len(tr["pts"]) < 1:
            continue
        c = cols.get(tr.get("base"), "#888")
        line = " ".join(f"{sx(x):.1f},{sy(y):.1f}" for x, y, _ in tr["pts"])
        tip = html.escape(f"unit {uid} {tr.get('base')} {tr.get('role')} {tr.get('name')}")
        svg.append(f'<polyline points="{line}" fill="none" stroke="{c}" stroke-width="1.6" stroke-opacity="0.8" data-u="{uid}"><title>{tip}</title></polyline>')
        x, y, _ = tr["pts"][-1]
        svg.append(f'<circle cx="{sx(x):.1f}" cy="{sy(y):.1f}" r="2.5" fill="{c}"><title>{tip} (last seen)</title></circle>')
    for e in data["events"]:
        d = e.get("d") if isinstance(e.get("d"), dict) else {}
        p = d.get("pos")
        if not isinstance(p, list) or e.get("k") not in ("death", "capture", "lost", "stall", "recycle"):
            continue
        tip = html.escape(fmt_event(e, t0))
        X, Y = sx(p[0]), sy(p[1])
        if e["k"] == "death":
            svg.append(f'<path d="M{X - 5:.1f},{Y - 5:.1f}L{X + 5:.1f},{Y + 5:.1f}M{X - 5:.1f},{Y + 5:.1f}L{X + 5:.1f},{Y - 5:.1f}" class="death"><title>{tip}</title></path>')
        elif e["k"] in ("stall", "recycle"):
            svg.append(f'<circle cx="{X:.1f}" cy="{Y:.1f}" r="4" class="stall"><title>{tip}</title></circle>')
        else:
            svg.append(f'<path d="M{X:.1f},{Y - 6:.1f}L{X + 6:.1f},{Y + 5:.1f}L{X - 6:.1f},{Y + 5:.1f}Z" class="cap"><title>{tip}</title></path>')
    svg.append("</svg>")
    rows = "\n".join(f'<tr data-k="{html.escape(str(e.get("k")))}"><td>{html.escape(fmt_event(e, t0))}</td></tr>' for e in data["events"])
    legend = " ".join(f'<span style="color:{c}">&#9632; {html.escape(str(n))}</span>' for n, c in cols.items())
    meta = data["meta"]
    title = f"TW run {run.name}"
    page = f"""<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{html.escape(title)}</title><style>
:root{{--bg:#fff;--fg:#1f2328;--muted:#656d76;--panel:#f6f8fa}}
@media (prefers-color-scheme:dark){{:root{{--bg:#0d1117;--fg:#e6edf3;--muted:#8d96a0;--panel:#161b22}}}}
body{{background:var(--bg);color:var(--fg);font:14px system-ui,sans-serif;margin:0 auto;padding:16px;max-width:960px}}
svg{{width:100%;height:auto;border-radius:6px}} .bg{{fill:var(--panel)}} .lbl{{fill:var(--muted);font-size:11px}}
.death{{stroke:#e5534b;stroke-width:2.2}} .stall{{fill:none;stroke:#d29922;stroke-width:2}} .cap{{fill:#3fb950}}
table{{width:100%;border-collapse:collapse;font:12px ui-monospace,monospace}} td{{padding:2px 4px;white-space:pre-wrap}}
tr:nth-child(odd){{background:var(--panel)}} input{{width:100%;box-sizing:border-box;padding:6px;margin:8px 0;background:var(--panel);color:var(--fg);border:1px solid var(--muted);border-radius:4px}}
</style></head><body><h2>{html.escape(title)}</h2>
<p>map {html.escape(str(meta.get("map", "?")))} &middot; {len(data["events"])} events &middot; {len(data["tracks"])} tracks &middot; dumps: {len(data["dumps"])} &middot; {legend}<br>
<span style="color:#e5534b">&#10005; death</span> &middot; <span style="color:#d29922">&#9675; stall/recycle</span> &middot; <span style="color:#3fb950">&#9650; capture/lost</span> (hover for details)</p>
{"".join(svg)}
<input id="q" placeholder="filter events (e.g. death, u7, Red, stuck)"><table id="ev">{rows}</table>
<script>document.getElementById('q').addEventListener('input',function(){{var q=this.value.toLowerCase();
document.querySelectorAll('#ev tr').forEach(function(r){{r.style.display=r.textContent.toLowerCase().indexOf(q)<0?'none':''}})}});</script>
</body></html>"""
    path.write_text(page, encoding="utf-8")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("run")
    ap.add_argument("--kind")
    ap.add_argument("--unit", type=int)
    ap.add_argument("--limit", type=int, default=400)
    ap.add_argument("--no-html", action="store_true")
    a = ap.parse_args()
    run = run_dir(a.run)
    if not run.is_dir():
        sys.exit(f"no run folder {run}")
    data = load(run)
    kinds = set(a.kind.split(",")) if a.kind else None
    evs = [e for e in data["events"] if (not kinds or e.get("k") in kinds) and (a.unit is None or e.get("u") == a.unit)]
    print(f"{run.name}: {len(data['dumps'])} dumps, {len(data['events'])} events, {len(data['tracks'])} tracks (showing {min(len(evs), a.limit)})")
    for e in evs[-a.limit:]:
        print(fmt_event(e, data["t0"]))
    counts = {}
    for e in data["events"]:
        counts[e.get("k")] = counts.get(e.get("k"), 0) + 1
    print("by kind:", ", ".join(f"{k} {n}" for k, n in sorted(counts.items(), key=lambda kv: -kv[1])))
    if not a.no_html:
        out = run / "timeline.html"
        write_html(run, data, out)
        print("map:", out)


if __name__ == "__main__":
    main()
