"""One command for "is TW shippable". The gate a contributor must pass is five general checks:
  1. every Lua file compiles;
  2. a headless war (dev/tools/bench/chaos.lua: vehicles fighting under throwing calls, vanishing parts and NaN
     positions) runs with no escaped Lua error;
  3. the client/server messages round-trip (net smoke + hostile payloads);
  4. addon.json is valid;  5. the package ships only the mod (dev/ stays out).
--internal also runs the maintainers' detailed suite (dev/tests: thousands of narrow checks, an internal tool, not a
spec to design against), the bench smoke, the GMod regression guard and the generated-file / naming checks.
--gma builds the Workshop package with gmad into a temporary folder.

Usage: python dev/tools/check.py [--internal] [--gma] [--luajit PATH]
Exit code 0 only when every step passes. No game or server is started.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

import task_note

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GUARD = "C:/Users/owner/Dev/GMod-LLM-Wiki/tools/gmod_regression_guard.py"


def find_luajit(explicit):
    for cand in [explicit, shutil.which("luajit"), os.path.expandvars(r"%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe")]:
        if cand and os.path.exists(cand):
            return cand
    return None


def start(cmd, env=None):
    """Start a gate in the background (one core each): the gates share nothing, so they run side by side."""
    # Output goes to a file, not a pipe: a pipe holds ~64 KB, and a gate nobody is reading yet would stall on it and not run in parallel.
    log = tempfile.TemporaryFile(mode="w+", encoding="utf-8", errors="replace")
    proc = subprocess.Popen(cmd, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, env={**os.environ, **env} if env else None)
    proc.log = log
    return proc


def finish(proc):
    """Wait for a gate started with start(): (exit code, everything it printed)."""
    proc.wait()
    proc.log.seek(0)
    out = proc.log.read()
    proc.log.close()
    return proc.returncode, out


def step(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + (": " + detail if detail else ""))
    return ok


def main():
    args = sys.argv[1:]
    known = {"--internal", "--gma", "--luajit"}
    unknown = [a for a in args if a.startswith("-") and a not in known]
    if unknown:  # --help (or a typo) prints the usage instead of starting the whole gate
        print(__doc__)
        return 0 if unknown == ["--help"] or unknown == ["-h"] else 2
    luajit = find_luajit(args[args.index("--luajit") + 1] if "--luajit" in args else None)
    results = []
    internal = "--internal" in args

    # 1. Every Lua file compiles (LuaJIT bytecode list: syntax only, nothing runs).
    if not luajit:
        results.append(step("lua compile", False, "luajit not found (pass --luajit)"))
    else:
        bad = []
        files = 0
        for base in ("lua", os.path.join("dev", "tests"), os.path.join("dev", "tools")):
            for dirpath, _, names in os.walk(os.path.join(ROOT, base)):
                for n in names:
                    if n.endswith(".lua"):
                        files += 1
                        p = os.path.join(dirpath, n)
                        r = subprocess.run([luajit, "-bl", p], capture_output=True, text=True)
                        if r.returncode != 0:
                            bad.append(os.path.relpath(p, ROOT) + ": " + (r.stderr.strip().splitlines() or ["?"])[-1])
                        elif base == "lua":
                            # A camelCase global read is a local that no longer exists (our locals are camelCase, no GMod or
                            # Lua global is): a rename once left the war map reading an undefined zoneCount.
                            stray = sorted(set(re.findall(r'GGET\s.*; "([a-z]+[A-Z][A-Za-z0-9]*)"', r.stdout)))
                            if stray:
                                bad.append(os.path.relpath(p, ROOT) + ": reads undefined " + ", ".join(stray))
        results.append(step("lua compile", not bad, f"{files} files" if not bad else "; ".join(bad[:5])))

        # The slow gates start now and are collected below, so the whole check takes as long as its slowest gate.
        smoke, chaos = start([luajit, "dev/tests/net_smoke.lua"]), start([luajit, "dev/tools/bench/chaos.lua", "--seconds", "60", "--n", "8"])
        bench = start([luajit, "dev/tools/bench/tw_bench.lua", "--sizes", "2", "--seconds", "10"]) if internal else None
        if internal:  # the detailed suite: an internal tool (see the module docstring)
            # 2. Headless tests, TEST_RUNS times: a test that leaks state into a seeded one fails only some runs (a doctrine
            # test that taught the global assault learner failed 4-5 runs in 10), so one green run is not enough.
            TEST_RUNS = 5
            bad_runs, detail, fails = 0, "", []
            # TW_TEST_ALL: every test; a bare run_tests.lua runs only the core list (dev/tests/core.txt).
            runs = [start([luajit, "dev/tests/run_tests.lua"], {"TW_TEST_ALL": "1"}) for _ in range(TEST_RUNS)]
            for proc in runs:
                rc, out = finish(proc)
                m = re.search(r"(\d+) passed, (\d+) failed", out)
                run_ok = rc == 0 and m is not None and m.group(2) == "0"
                if not detail or not run_ok:
                    detail = m.group(0) if m else "no summary: " + (out.strip().splitlines() or ["?"])[-1][:200]
                if not run_ok:
                    bad_runs += 1
                    fails = fails or [l for l in out.splitlines() if l.startswith("FAIL")]
            flaky = f"; failed {bad_runs} of {TEST_RUNS} runs" + (" (flaky)" if bad_runs < TEST_RUNS else "") if bad_runs else f" x{TEST_RUNS}"
            results.append(step("tests", bad_runs == 0, detail + flaky + ("; " + "; ".join(fails[:3]) if fails else "")))

        # 2b. Menu protocol smoke + fuzz (real sv_net/cl_hud/cl_menu against a strict mock net; hostile payloads).
        rc, out = finish(smoke)
        m = re.search(r"net smoke: (\d+) passed, (\d+) failed", out)
        ok = rc == 0 and m is not None and m.group(2) == "0"
        fails = [l for l in out.splitlines() if l.startswith("FAIL")]
        results.append(step("net smoke + fuzz", ok, (m.group(0) if m else "no summary") + ("; " + "; ".join(fails[:3]) if fails else "")))

        # 2c. Chaos gate: TW's tick under throwing AIO calls, vanishing parts and NaN positions (dev/tools/bench/chaos.lua).
        rc, out = finish(chaos)
        out = out.strip().splitlines()
        results.append(step("chaos gate", rc == 0, "; ".join(l for l in out if l.startswith("chaos:"))[:300]))

        if internal:
            # 2d. Bench smoke: every tw_bench scenario at the smallest army runs without a Lua error (the bench's mock engine
            # rots silently otherwise: soldier scenarios errored for a day before anyone ran it).
            rc, out = finish(bench)
            out = out.strip().splitlines()
            errs = [l.strip() for l in out if "ERROR" in l]
            # The park scenario has nothing to do, so no unit may have a target: otherwise it measures something else (it
            # measured a standoff for weeks once guns engaged at any range they could see: STATE 306).
            park = next((out[i + 2].split() for i, l in enumerate(out) if l.startswith("park:") and i + 2 < len(out)), [])
            idle = bool(park) and park[-1] == "0/2"
            if not errs and not idle: errs = ["park: units found targets (" + (park[-1] if park else "no row") + "); the scenario no longer measures an idle army"]
            results.append(step("bench smoke", rc == 0 and not errs, ("; ".join(errs[:2]) if errs else "all scenarios ran")[:300]))

    if internal:
        # 3. Regression guard (errors are blockers).
        if os.path.exists(GUARD):
            r = subprocess.run([sys.executable, GUARD, "lua", "dev/tests", "dev/tools"], cwd=ROOT, capture_output=True, text=True)
            last = (r.stdout.strip().splitlines() or ["?"])[-1]
            results.append(step("regression guard", r.returncode == 0 and "PASS" in last, last))
        else:
            results.append(step("regression guard", True, "guard not installed here (skipped)"))

        # 3b. dev/docs/REFERENCE.md generated from the source must be current.
        r = subprocess.run([sys.executable, os.path.join(ROOT, "dev", "tools", "docs_ref.py"), "--check"], cwd=ROOT, capture_output=True, text=True)
        results.append(step("dev/docs/REFERENCE.md", r.returncode == 0, (r.stdout.strip().splitlines() or ["?"])[-1]))

        # 3c. The English localization file generated from the source must be current.
        r = subprocess.run([sys.executable, os.path.join(ROOT, "dev", "tools", "l10n.py"), "--check"], cwd=ROOT, capture_output=True, text=True)
        results.append(step("localization file", r.returncode == 0, (r.stdout.strip().splitlines() or ["?"])[-1]))
        # 3d. Naming scheme (dev/docs/EXTENDING.md "Naming"): no local or parameter inside a function left in PascalCase.
        r = subprocess.run([sys.executable, os.path.join(ROOT, "dev", "tools", "rename_locals.py"), "--check", "--gate", "lua", os.path.join("dev", "tests"),
                            os.path.join("dev", "tools", "bench")], cwd=ROOT, capture_output=True, text=True)
        results.append(step("naming scheme", r.returncode == 0, (r.stdout.strip().splitlines() or ["?"])[-1]
                            + ("" if r.returncode == 0 else " (fix: python dev/tools/rename_locals.py lua dev/tests dev/tools/bench)")))

        # 3d2. Layers (dev/tools/layers.py): every file in one layer; core, engine, terrain and story name no mod.
        r = subprocess.run([sys.executable, os.path.join(ROOT, "dev", "tools", "layers.py")], cwd=ROOT, capture_output=True, text=True)
        results.append(step("layers", r.returncode == 0, (r.stdout.strip().splitlines() or ["?"])[-1].replace("PASS layers: ", "").replace("FAIL layers: ", "")))

        # 3e. Static cross-checks (dev/tools/static_scan.py): every call into a TW module has a definition, every setting,
        # net message, hook and networked name that is used exists, and no shipped file writes a global but TW.
        r = subprocess.run([sys.executable, os.path.join(ROOT, "dev", "tools", "static_scan.py")] + (["--luajit", luajit] if luajit else []),
                           cwd=ROOT, capture_output=True, text=True)
        out = r.stdout.strip().splitlines() or ["?"]
        results.append(step("static scan", r.returncode == 0, out[-1].replace("static scan: ", "", 1) if r.returncode == 0 else "; ".join(l.strip() for l in out[:4])[:300]))

    # 4. addon.json.
    try:
        with open(os.path.join(ROOT, "addon.json"), encoding="utf-8") as f:
            meta = json.load(f)
        ok = isinstance(meta.get("title"), str) and meta.get("type") in ("gamemode", "map", "weapon", "vehicle", "npc", "entity", "tool", "effects", "model", "servercontent")
        results.append(step("addon.json", ok, meta.get("title", "?")))
    except Exception as e:  # noqa: BLE001 - report any parse problem
        results.append(step("addon.json", False, str(e)))

    # 4b. Ship/dev split: every top-level entry is shipped or dev-only, and addon.json "ignore" excludes the dev parts
    # (dev/tools/package.py holds the lists).
    sys.path.insert(0, os.path.join(ROOT, "dev", "tools"))
    import package  # noqa: E402 - path set just above
    bad = package.layout_problems(ROOT)
    results.append(step("ship layout", not bad, "; ".join(bad) if bad else "%d shipped files, dev/ kept apart" % len(package.ship_files(ROOT))))

    # 5. Workshop package (gmad applies addon.json "ignore" and its own file whitelist).
    if "--gma" in args:
        gmad = os.path.join(ROOT, "..", "..", "..", "bin", "gmad.exe")
        if not os.path.exists(gmad):
            results.append(step("gma build", False, "gmad.exe not found next to the game"))
        else:
            out_dir = tempfile.mkdtemp(prefix="tw_gma_")
            out = os.path.join(out_dir, "total_warfare.gma")
            r = subprocess.run([gmad, "create", "-folder", ROOT, "-out", out], capture_output=True, text=True)
            ok = r.returncode == 0 and os.path.exists(out)
            text = (r.stdout + r.stderr).strip().splitlines()
            detail = f"{os.path.getsize(out) // 1024} KB ({out})" if ok else "; ".join(l for l in text if "rror" in l or "not allowed" in l)[:300] or (text[-1] if text else "?")
            results.append(step("gma build", ok, detail))

    print("ALL PASS" if all(results) else "NOT SHIPPABLE")
    return 0 if all(results) else 1


if __name__ == "__main__":
    with task_note.task("Running the full checks", 420) as result:  # a pop-up in the running game
        result.ok = main() == 0
    sys.exit(0 if result.ok else 1)
