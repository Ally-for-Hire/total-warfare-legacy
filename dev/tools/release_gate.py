"""Release gate over the live reports (dev/docs/RELEASE_CHECKLIST.md). Reads data/tw_live/report.json and world.json,
which a dev-mode game already writes, and fails on the items they can measure. Sends nothing to the game.

    python dev/tools/release_gate.py [folder holding report.json and world.json]
"""
import json
import re
import sys
import time
from pathlib import Path

folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[4] / "data" / "tw_live"
report = json.loads((folder / "report.json").read_text(encoding="utf-8", errors="replace"))
world = json.loads((folder / "world.json").read_text(encoding="utf-8", errors="replace"))
age = (time.time() - (folder / "report.json").stat().st_mtime) / 60
counters, flags = report.get("Counters", {}), world.get("Flags", {})
anim, tick = counters.get("Anim", {}), report.get("Tick", {})
empty = [v.get("Name", "?") for v in world.get("Vehicles", []) if v.get("Rounds") == 0]

# Scripted flights are drawn and heard only: any code that sends one puts a fake aircraft in the sky.
lua = Path(__file__).resolve().parents[2] / "lua"
fake = [p.name for p in lua.rglob("*.lua") if p.name != "sv_air.lua"
        and re.search(r"(?<![A-Za-z])Air\.(Fly|Assault|Patrol)\(", p.read_text(encoding="utf-8", errors="replace"))]

# (checklist id, what is counted, value, most allowed)
GATES = [
    ("S1", "soldiers in a T-pose", flags.get("TPose", 0) + anim.get("ref", 0), 0),
    ("S1", "sliding, treadmill or frozen animations", sum(anim.get(k, 0) for k in ("slide", "treadmill", "frozen")), 0),
    ("S2", "soldiers floating", flags.get("FloatingSoldiers", 0), 0),
    ("S1", "soldiers left unanimated near a player", flags.get("FarNearHuman", 0), 0),
    ("S9", "soldiers pulled back from under the map", counters.get("Unvoided", 0), 0),
    ("V1", "vehicles stuck and not moving", flags.get("StuckVehicles", 0), 0),
    ("V1", "vehicles overturned", flags.get("Overturned", 0), 0),
    ("V6", "vehicles out of ammo", len(empty), 0),
    ("L13", "files sending fake (scripted) aircraft", len(fake), 0),
    ("W3", "floating buildings", flags.get("FloatingBuildings", 0), 0),
    ("W9", "server ticks over 100 ms in the sample", tick.get("Over100", 0), 0),
    ("W11", "Total Warfare errors", len(report.get("Errors", [])), 0),
]

print(f"{report.get('Map')}  game second {report.get('Time')}  report {age:.0f} min old")
failed = 0
for item, what, value, most in GATES:
    bad = value > most
    failed += bad
    print(f"{'FAIL' if bad else 'pass'}  {item:4} {what}: {value}")
print(f"{failed} of {len(GATES)} gates failed. Everything else in the checklist still needs eyes.")
sys.exit(1 if failed else 0)
