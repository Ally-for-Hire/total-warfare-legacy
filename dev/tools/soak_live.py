"""Live soak (PLAN Phase 7 gate) in the owner's running client: sets a test population, records PB's live report every
10 s for the given time, then restores the settings it changed, whatever happens. Read-only otherwise.

Usage: python dev/tools/soak_live.py [--minutes 120] [--units 24] [--out data/pb_live/soak.csv]
Needs a client started by dev/tools/live.py with a war running (pb_live 1 writes data/pb_live/report.json every 10 s; one CSV row per report).
The settings to restore are given with --restore "pb_max_units 4" "pb_governor 1" (read them first: never assume).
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
REPORT = os.path.join(GM, "data", "pb_live", "report.json")


def send(*cmds):
    subprocess.run([sys.executable, os.path.join(ROOT, "dev", "tools", "live.py"), "cmd", *cmds], cwd=ROOT, capture_output=True, timeout=60)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--minutes", type=float, default=120)
    ap.add_argument("--units", type=int, default=24)
    ap.add_argument("--out", default=os.path.join(GM, "data", "pb_live", "soak.csv"))
    ap.add_argument("--restore", nargs="+", required=True)
    a = ap.parse_args()
    cols = ["t", "units", "soldiers", "ents", "hooks", "pb_tasks", "heap_kb", "pb_avg_ms", "pb_peak_ms", "tick_avg_ms",
            "over50", "over100", "tick_max_ms", "recycled", "water_escapes", "pastes", "errors"]
    send(f"pb_max_units {a.units}", "pb_governor 0")
    print(f"soak started: {a.minutes} min, pb_max_units {a.units}, governor off; restore after: {a.restore}", flush=True)
    seen, end = 0, time.time() + a.minutes * 60
    try:
        with open(a.out, "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(cols)
            while time.time() < end:
                time.sleep(2)
                try:
                    st = os.stat(REPORT).st_mtime
                    if st <= seen:
                        continue
                    seen = st
                    d = json.load(open(REPORT, encoding="utf-8"))
                except (OSError, ValueError):
                    continue
                c, pb, tk = d.get("Counters", {}), d.get("PB", {}), d.get("Tick", {})
                row = [d.get("Time"), len(d.get("Units", [])), c.get("Soldiers"), c.get("Ents"), c.get("Hooks"), c.get("PBTasks"),
                       round(pb.get("HeapKB", 0)), round(pb.get("AvgMs", 0), 4), round(pb.get("PeakMs", 0), 2),
                       round(tk.get("AvgMs", 0), 2), tk.get("Over50"), tk.get("Over100"), round(tk.get("MaxMs", 0), 1),
                       c.get("Recycled"), c.get("WaterEscapes"), (d.get("Paste") or {}).get("Count"), len(d.get("Errors", []))]
                w.writerow(row)
                f.flush()
                print(" ".join(f"{k}={v}" for k, v in zip(cols, row)), flush=True)
    finally:
        send(*a.restore)
        print("restored: " + "; ".join(a.restore), flush=True)


if __name__ == "__main__":
    main()
