"""Live testing in the owner's own GMod client (dev/docs/LIVE.md).

    python dev/tools/live.py start [--map gm_bigcity_improved_lite]   launch the client into a singleplayer map (or, when it
                                                                  is already running, turn live reports and logging on)
    python dev/tools/live.py start --dedicated [--map M] [--players N] [--tools] [--preset "ACF Ultimate"]
                                                                  run TW on a dedicated server (srcds instance "pb", built by
                                                                  GMod-LLM-Wiki/tools/gmod_server.py) and join it with the
                                                                  client: real server tick costs, without client frames.
                                                                  Addons: the "pb" profile (TW's bare minimum + the map's
                                                                  Workshop item); --tools adds small building tools
    python dev/tools/live.py cmd "<console command>" [...]            run console commands in the running client
    python dev/tools/live.py report [--seats]                         write and print a live report (tw_live_report)
    python dev/tools/live.py watch                                    stream TW problems from the client console (one per line)
    python dev/tools/live.py cmd "tw_live_report prof"               5 s lag profile -> data/tw_live/prof.json (hooks by name,
                                                                  entity census, awake physics objects, ticks per second)
    python dev/tools/live.py cmd "tw_live_report owners"             seat/crew ownership -> data/tw_live/owners.json

Launching or sending commands brings the game window forward: only do it when the owner asked for live testing.
"""
import argparse
import json
import pathlib
import re
import subprocess
import sys
import time

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

GM = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\GarrysMod")
EXE = GM / "gmod.exe"
REPORT = GM / "garrysmod" / "data" / "tw_live" / "report.json"
LOG = GM / "garrysmod" / "console.log"
# Dedicated mode: the instance shares data/tw, tw_bases (dev.txt turns the live tools on) and tw_live with the client, so
# the command file and reports work unchanged; only the server's console log lives in the instance.
GMOD_SERVER = pathlib.Path.home() / "Dev" / "GMod-LLM-Wiki" / "tools" / "gmod_server.py"
INSTANCE = pathlib.Path.home() / "Dev" / "gmodds" / "instances" / "pb"
SHARED_DATA = ("tw", "tw_bases", "tw_live")
# A dedicated server reads commands from gmod_server.py's channel (TW's own file channel runs on listen servers only),
# and starts with the owner's TW settings: the archived tw_* values of the owner's own game (cfg/server.vdf).
SERVER_CMDFILE = INSTANCE / "garrysmod" / "data" / "gmod_server" / "cmd.txt"
OWNER_VDF = GM / "garrysmod" / "cfg" / "server.vdf"
VDF_PAIR = re.compile(r'^\s*"(tw_[A-Za-z0-9_]+)"\s+"([A-Za-z0-9_.:/-]*)"\s*$')


def owner_settings(text):
    """The tw_* name/value pairs in a server.vdf text; values that are not plain tokens are left out."""
    return [m.groups() for m in map(VDF_PAIR.match, text.splitlines()) if m]


def dedicated_running():
    m = INSTANCE / "gmod_server.json"
    pid = json.loads(m.read_text(encoding="utf-8")).get("pid") if m.exists() else None
    if not pid:
        return False
    out = subprocess.run(["tasklist", "/FI", f"PID eq {pid}", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout
    return f'"{pid}"' in out


def server_log():
    return INSTANCE / "garrysmod" / "console.log" if dedicated_running() else LOG
PATTERNS = ("[pb_npc_bases]", "[Total Warfare]", "[total_warfare]", "lua/tw/", "[TW-stall] RECYCLE", "[TW-stall] GIVE UP", "[TW-stall] DESPAWN", "paste failed",
            "pausing vehicle", "prop protection rejected", "[TW-live]", "TEAM KILL", "vehicle lanes")


CLIENT_IMAGES = ("gmod.exe", "gmod_win64.exe")  # the x86-64 branch, launched from Steam, runs as gmod_win64.exe


def client_running():
    out = subprocess.run(["tasklist", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout.lower()
    return any(f'"{image}"' in out for image in CLIENT_IMAGES)


def running():
    return client_running() or dedicated_running()


CMDFILE = GM / "garrysmod" / "data" / "tw_live" / "cmd.txt"


def send(*commands):
    """Each command is 'name arg arg'. On a dedicated server every command goes through gmod_server.py's channel. tw_* and con_logfile go through TW's file channel only (read every 2 s); anything
    else is handed to the client with -hijack (which does not reach every client). Sending a command both ways ran it
    twice, and every -hijack launch also started a second gmod.exe ("Only one instance" dialog)."""
    if dedicated_running():
        with open(SERVER_CMDFILE, "a", encoding="utf-8") as f:
            for c in commands:
                f.write(c + chr(10))
        return
    CMDFILE.parent.mkdir(parents=True, exist_ok=True)
    # "cl tw_x" runs TW command tw_x on every client (sv_live_cmd.lua): it goes through the file channel too.
    filed = [c for c in commands if c.split()[0].startswith("tw_") or c.split()[0] == "con_logfile"
             or (c.split()[0] == "cl" and len(c.split()) > 1 and c.split()[1].startswith("tw_"))]
    other = [c for c in commands if c not in filed]
    with open(CMDFILE, "a", encoding="utf-8") as f:
        for c in filed:
            f.write(c + chr(10))
    if other:
        argv = [str(EXE), "-hijack"]
        for c in other:
            parts = c.split()
            argv += ["+" + parts[0]] + parts[1:]
        subprocess.Popen(argv)


def start(map_name, players=1):
    if running():
        send("con_logfile console.log", "tw_live 1")
        print("client running: live reports and console logging turned on")
        return
    # +map on the command line runs before Steam mounts the Workshop, so Workshop maps "do not exist" yet: launch,
    # wait for the mount, then load the map, then turn reports on once TW has loaded (tw_live is archived after that).
    pos = LOG.stat().st_size if LOG.exists() else 0
    subprocess.Popen([str(EXE), "-condebug", "+gamemode", "sandbox"])
    print("launched the client; waiting for the Workshop mount")
    if not wait_for(lambda line: "workshop addons!" in line and "Mounted 0 of" not in line, pos, 240):
        sys.exit("no Workshop mount seen in 240 s")
    # players > 1: a LAN-only listen server (local multiplayer: real networking, still not listed online)
    send("sv_lan 1", "maxplayers " + str(players), "map " + map_name) if players > 1 else send("maxplayers 1", "map " + map_name)
    print(f"loading {map_name} ({'singleplayer' if players <= 1 else f'local multiplayer, {players} slots'})")
    if not wait_for(lambda line: line.startswith("[TW]"), pos, 300):
        sys.exit("TW did not report in 300 s (map missing or addon not loaded?)")
    send("tw_live 1")
    print("TW loaded; live reports every 10 s")


def start_dedicated(map_name, players, preset, tools=False):
    if dedicated_running():
        send("tw_live 1")
        print("dedicated server already running: live reports turned on")
        return
    if client_running():
        sys.exit("close the client first: a listen server holds the game port (the client rejoins once the server is up)")
    addons = ["--profile", "pb"] + (["--tools"] if tools else []) + (["--addons", "preset", "--preset", preset] if preset else [])
    argv = [sys.executable, str(GMOD_SERVER), "up", "pb", *addons, "--share-data", *SHARED_DATA, "--map", map_name,
            "--maxplayers", str(max(2, players)), "--join"]
    if subprocess.run(argv).returncode != 0:
        sys.exit("gmod_server.py could not start the instance")
    mine = owner_settings(OWNER_VDF.read_text(encoding="utf-8", errors="replace")) if OWNER_VDF.exists() else []
    send(*(f"{k} {v}" for k, v in mine if k != "tw_live"))
    print(f"{len(mine)} of the owner's TW settings applied")
    send("tw_live 1")
    print("TW live reports on (dedicated server)")


def wait_for(match, pos, timeout):
    """Waits until a console.log line after byte pos matches."""
    end = time.time() + timeout
    while time.time() < end:
        if LOG.exists() and LOG.stat().st_size > pos:
            with open(LOG, "rb") as f:
                f.seek(pos)
                for line in f.read().decode("utf-8", "replace").splitlines():
                    if match(line):
                        return True
        time.sleep(1)
    return False


def report(seats):
    if not running():
        sys.exit("the client is not running (python dev/tools/live.py start)")
    before = REPORT.stat().st_mtime if REPORT.exists() else 0
    send("tw_live_report seats" if seats else "tw_live_report")
    for _ in range(40):
        time.sleep(0.5)
        if REPORT.exists() and REPORT.stat().st_mtime > before:
            break
    else:
        sys.exit("no new report after 20 s (is a map loaded and TW running?)")
    time.sleep(0.3)
    show(json.loads(REPORT.read_text(encoding="utf-8")))


def show(r):
    t = r.get("Tick", {})
    print(f"{r.get('Map')} t={r.get('Time')}s window={r.get('Window')}s | server tick avg {t.get('AvgMs', 0):.1f} ms, worst {t.get('MaxMs', 0):.0f} ms,"
          f" >50 ms {t.get('Over50')} / >100 ms {t.get('Over100')} | TW {r.get('TW', {}).get('AvgMs') or 0:.2f} ms/tick, heap {r.get('TW', {}).get('HeapKB')} KB")
    print("counters:", r.get("Counters"), "| team kills:", r.get("TeamKills"), "| paste:", r.get("Paste"))
    for e in r.get("Errors", [])[:12]:
        print(f"  ERROR x{e['N']} {'TW' if e.get('TW') else e.get('Addon') or 'other'}: {e['Text'][:200]}")
    for u in r.get("Units", []):
        print(f"  unit {u.get('Name')} ({u.get('Base')}) why={u.get('Why')} stuck={u.get('Stuck')} hold={u.get('Hold')}")
    for p in r.get("Players", []):
        print(f"  player {p.get('Name')} in_vehicle={p.get('InVehicle')}")
        for s in p.get("Seats", []):
            print(f"    own seat {s.get('Class')} crews={s.get('Crews')} unlinked={s.get('UnlinkedCrews')} all_crew_killed={s.get('AllCrewKilled')}"
                  f" restricted={s.get('SeatRestricted')} legal={s.get('LegalSeat')} pb={s.get('TW')}")
            for name, verdict in (s.get("Hooks") or {}).items():
                if verdict != "nil":
                    print(f"      hook {name}: {verdict}")


def report_events(r, seen, last):
    """New or growing errors and counter jumps from a live report (works when the client writes no console.log)."""
    out = []
    for e in r.get("Errors", []):
        key = e["Text"][:140]
        if e["N"] > seen.get(key, 0):
            out.append(f"[live-report] ERROR x{e['N']} {'TW' if e.get('TW') else (e.get('Addon') or 'other')}: {e['Text'][:200]}")
            seen[key] = e["N"]
    c = r.get("Counters", {})
    for k in ("Recycled", "GaveUp"):
        if c.get(k, 0) > last.get(k, 0):
            out.append(f"[live-report] {k} {last.get(k, 0)} -> {c.get(k)}")
        last[k] = c.get(k, 0)
    if r.get("TeamKills"):
        out.append(f"[live-report] team kills in the last window: {r['TeamKills']}")
        for row in (r.get("TeamKillLog") or [])[:min(3, r["TeamKills"])]:
            out.append(f"  TK t={row.get('T')} {row.get('Attacker')} ({row.get('AttackerSide')}) killed {row.get('Victim')} ({row.get('VictimSide')})"
                       f" via {row.get('Inflictor', '-')} same_base={row.get('SameBase')} dist={row.get('Dist', '-')}"
                       + (f" gun={row['Gun']} beyond_aim={row.get('Beyond')} from_aim={row.get('FromAim')}" if row.get("Gun") else ""))
    t = r.get("Tick", {})
    if t.get("Over100", 0) > 10 and r.get("Focused", True) and t.get("MaxMs", 0) < 20000:  # a 20 s+ gap is a pause
        # The report has no figure for TW's own share of a tick (TW.TickAvgMs is the whole server's tick gap): which code
        # a burst belongs to takes `tw_live_report prof`.
        out.append(f"[live-report] lag: {t['Over100']} ticks > 100 ms in {r.get('Window')} s (worst {t.get('MaxMs', 0):.0f} ms,"
                   f" whole-server tick avg {t.get('AvgMs', 0):.1f} ms; TW's share unmeasured, see prof)")
    return out


def watch():
    """Follows console.log (the server's, in dedicated mode) from its current end and the live report; prints only
    TW-relevant problems (for a monitor)."""
    log = server_log()
    pos = log.stat().st_size if log.exists() else 0
    rep_mtime, seen, last = REPORT.stat().st_mtime if REPORT.exists() else 0, {}, {}
    while True:
        if REPORT.exists() and REPORT.stat().st_mtime > rep_mtime:
            rep_mtime = REPORT.stat().st_mtime
            try:
                for line in report_events(json.loads(REPORT.read_text(encoding="utf-8")), seen, last):
                    print(line, flush=True)
            except (ValueError, OSError):
                pass
        if log.exists():
            size = log.stat().st_size
            if size < pos:
                pos = 0  # the client restarted and the log was truncated
            if size > pos:
                with open(log, "rb") as f:
                    f.seek(pos)
                    chunk = f.read(size - pos)
                pos = size
                for line in chunk.decode("utf-8", "replace").splitlines():
                    if any(p in line for p in PATTERNS):
                        print(line[:300], flush=True)
        time.sleep(1)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="what", required=True)
    s = sub.add_parser("start"); s.add_argument("--map", default="gm_bigcity_improved_lite"); s.add_argument("--players", type=int, default=1)
    s.add_argument("--dedicated", action="store_true"); s.add_argument("--preset"); s.add_argument("--tools", action="store_true")
    c = sub.add_parser("cmd"); c.add_argument("commands", nargs="+")
    r = sub.add_parser("report"); r.add_argument("--seats", action="store_true")
    sub.add_parser("watch")
    a = ap.parse_args()
    if a.what == "start":
        start_dedicated(a.map, a.players, a.preset, a.tools) if a.dedicated else start(a.map, a.players)
    elif a.what == "cmd":
        if not running():
            sys.exit("the client is not running")
        send(*a.commands)
    elif a.what == "report":
        report(a.seats)
    else:
        watch()


if __name__ == "__main__":
    main()
