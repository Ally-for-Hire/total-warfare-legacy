"""Old and new vehicle builder side by side on one headless clone: python dev/tools/builder_bench.py [--slot 7] [--only tank]

Uses swarm.py's clone and launch, with dev/tools/builder_probe.lua in place of the war probe. Writes
dev/tools/runs/<tag>/ (console.log, result.json) and prints one line per vehicle.
"""
import argparse, json, pathlib, shutil, sys, time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import selftest as S
import swarm as W


def show(row):
    f = row.get("faces") or {}
    face = lambda n: f"{(f.get(n) or {}).get('mm')}" if f.get(n) else "-"
    turret, flat, slope = row.get("turret") or {}, row.get("flat") or {}, row.get("slope") or {}
    fired = ",".join(f"{k}:{int(v)}" for k, v in (row.get("fired") or {}).items() if v)
    print(f"{row['case']:15} {row['builder']:4} {row.get('tonnes', '-'):>6} t {row.get('ents', '-'):>3} ents build {row.get('build_ms', '-'):>7} ms"
          f" | front/side/rear {face('front')}/{face('side')}/{face('rear')} (want {row.get('want_front')})"
          f" | turret {turret.get('turned', '-')} deg {turret.get('deg_s', '-')}/s | fired {fired or 'nothing'}"
          f" | flat {flat.get('u', '-')} u {flat.get('top_kmh', '-')} kmh | climbs {slope.get('climbs_deg', '-')} deg"
          f"{' | ERR ' + row['err'] if row.get('err') else ''}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--slot", type=int, default=7)
    ap.add_argument("--tag", default="builder")
    ap.add_argument("--only")
    ap.add_argument("--builder", choices=["old", "new"], help="run one builder only")
    ap.add_argument("--map", default="gm_flatgrass")
    args = ap.parse_args()
    n = args.slot * 4
    W.wait_for_capacity(1, args.slot)
    root = W.ensure_instance(n)
    W.reset_instance(root, json.dumps({k: v for k, v in (("only", args.only), ("builder", args.builder)) if v}), args.map, False)
    gm = root / "garrysmod"
    shutil.copyfile(S.REPO / "dev" / "tools" / "builder_probe.lua", gm / "lua" / "autorun" / "server" / "tw_selftest.lua")
    out = gm / "data" / "tw_selftest"
    p, t0 = W.launch(root, args.map, n), time.time()
    try:
        while not (out / "done.txt").exists() and p.poll() is None and time.time() - t0 < 900:
            time.sleep(3)
    finally:
        S.kill(p)  # only the process this started
    time.sleep(2)
    ok = W.archive(root, args.tag)
    run = S.REPO / "dev" / "tools" / "runs" / args.tag
    print(f"wall {time.time() - t0:.0f} s, {run}")
    if not ok:
        print("NO RESULT")
        return 2
    (run / "KEEP").write_text("cited in dev/STATE.md\n")
    res = json.loads((run / "result.json").read_text(encoding="utf-8"))
    for row in res["rows"]:
        show(row)
        print("      trail (u, z, kmh, up):", "; ".join(row.get("trail") or []))
        print("      slope", (row.get("slope") or {}).get("steps"))
        print("      weapons", row.get("weapons"))
        print("      vital rays with no armour %:", row.get("exposed_pct"), row.get("contain"))
        print("      pens", row.get("pens"))
        print("      armour props", row.get("armour_props"))
        print("      crates", row.get("crates"))
        print("      through (rays reaching crew/ammo, least mm, median mm):",
              {f: (v.get("rays"), v.get("least"), v.get("median"), v.get("crew"), v.get("ammo")) for f, v in (row.get("faces") or {}).items()})
        if row.get("settle"):
            print("      settle", row["settle"])
        if row.get("disabled"):
            print("      disabled", row["disabled"])
        if (row.get("settle") or {}).get("pairs"):
            print("      clashes", row["settle"]["pairs"])
    for e in (res.get("errors") or [])[:8]:
        print("ERROR", e[:600])
    return 0


if __name__ == "__main__":
    sys.exit(main())
