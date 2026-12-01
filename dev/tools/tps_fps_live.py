"""Live TPS / FPS reads in 10 s windows, from the owner's running client (read-only: changes no settings).

Every 10 s: one server row from TW's live report (tw_live 1 writes data/tw_live/report.json every 10 s) and one client
frame sample (tw_live_cl_fps, 5 s of frame times). Prints a table and writes data/tw_live/tps_fps.csv.

Usage: python dev/tools/tps_fps_live.py [--minutes 5] [--out data/tw_live/tps_fps.csv]
Server tick rate here is ticks counted in the window / window length; on a listen server the ticks run inside the host's
frames, so client FPS below the tick rate batches ticks (see sv_governor.lua).
"""
import argparse
import csv
import json
import os
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GM = os.path.abspath(os.path.join(ROOT, "..", ".."))
LIVE = os.path.join(GM, "data", "tw_live")
REPORT = os.path.join(LIVE, "report.json")


def send(*cmds):
    subprocess.run([sys.executable, os.path.join(ROOT, "dev", "tools", "live.py"), "cmd", *cmds], cwd=ROOT, capture_output=True, timeout=60)


def load(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--minutes", type=float, default=5)
    ap.add_argument("--out", default=os.path.join(LIVE, "tps_fps.csv"))
    a = ap.parse_args()
    cols = ["t", "tps", "tick_avg_ms", "tick_max_ms", "over50", "over100", "tw_avg_ms", "tw_peak_ms", "units", "gov",
            "focused", "fps", "fps_low1", "frame_worst_ms"]
    print(" ".join(f"{c:>13}" for c in cols), flush=True)
    seen, n, end = 0, 0, time.time() + a.minutes * 60
    with open(a.out, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(cols)
        while time.time() < end:
            n += 1
            tag = f"tf{int(time.time())}"
            send(f"tw_live_cl_fps {tag}")
            time.sleep(10)
            d = load(REPORT)
            if not d or os.stat(REPORT).st_mtime <= seen:
                continue
            seen = os.stat(REPORT).st_mtime
            fp = load(os.path.join(LIVE, f"fps_{tag}.json")) or {}
            tk, pb = d.get("Tick", {}), d.get("TW", {})
            win = d.get("Window") or 10
            row = [d.get("Time"), round(tk.get("N", 0) / win, 1), round(tk.get("AvgMs", 0), 2), round(tk.get("MaxMs", 0), 1),
                   tk.get("Over50"), tk.get("Over100"), round(pb.get("AvgMs", 0), 3), round(pb.get("PeakMs", 0), 2),
                   len(d.get("Units", [])), round((d.get("Gov") or {}).get("Scale", 1), 2), d.get("Focused"),
                   round(fp.get("FPS", 0), 1), round(fp.get("Low1FPS", 0), 1), round(fp.get("WorstMs", 0), 1)]
            w.writerow(row)
            f.flush()
            print(" ".join(f"{str(v):>13}" for v in row), flush=True)


if __name__ == "__main__":
    main()
