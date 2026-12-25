"""One command for "is TW shippable", about ten seconds; no game or server is started.
Every Lua file compiles; the headless tests and the menu message fuzz pass; a headless war runs with calls that throw, parts
that vanish and broken positions (dev/tools/bench/chaos.lua); the static, layer, reference and translation checks agree with
the source; addon.json is valid and the package holds only the mod.

Usage: python dev/tools/check.py [--gma] [--luajit PATH]
--gma also builds the Workshop package with gmad into a temporary folder. Exit code 0 only when everything passes.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

import package

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOLS = os.path.join(ROOT, "dev", "tools")


def run(cmd):
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace")
    return r.returncode, (r.stdout + r.stderr).strip().splitlines() or ["no output"]


def last(cmd):
    """A check that is a command of its own: its exit code decides, its FAIL lines or its last line explain."""
    rc, out = run(cmd)
    return rc == 0, "; ".join([l for l in out if l.startswith("FAIL")][:3] or out[-1:])[:300]


def compiles(luajit):
    files = [os.path.join(d, n) for base in ("lua", "dev") for d, _, names in os.walk(os.path.join(ROOT, base)) for n in names if n.endswith(".lua")
             and os.sep + "runs" + os.sep not in d + os.sep]

    def one(path):
        rc, out = run([luajit, "-bl", path])
        rel = os.path.relpath(path, ROOT)
        if rc != 0:
            return rel + ": " + out[-1]
        # A camelCase global read is a local that no longer exists: our locals are camelCase, no GMod or Lua global is.
        stray = sorted(set(re.findall(r'GGET\s.*; "([a-z]+[A-Z][A-Za-z0-9]*)"', "\n".join(out)))) if rel.startswith("lua") else []
        return rel + ": reads undefined " + ", ".join(stray) if stray else None

    with ThreadPoolExecutor(4) as pool:
        bad = [b for b in pool.map(one, files) if b]
    return not bad, "; ".join(bad[:5]) or f"{len(files)} files"


def addon_json():
    with open(os.path.join(ROOT, "addon.json"), encoding="utf-8") as f:
        meta = json.load(f)
    return isinstance(meta.get("title"), str) and bool(meta.get("type")), meta.get("title", "?")


def layout():
    bad = package.layout_problems(ROOT)
    return not bad, "; ".join(bad) or f"{len(package.ship_files(ROOT))} shipped files, dev/ kept apart"


def gma():
    gmad = os.path.join(ROOT, "..", "..", "..", "bin", "gmad.exe")
    if not os.path.exists(gmad):
        return False, "gmad.exe not found next to the game"
    out = os.path.join(tempfile.mkdtemp(prefix="tw_gma_"), "total_warfare.gma")
    rc, text = run([gmad, "create", "-folder", ROOT, "-out", out])
    ok = rc == 0 and os.path.exists(out)
    return ok, f"{os.path.getsize(out) // 1024} KB ({out})" if ok else "; ".join(l for l in text if "rror" in l or "not allowed" in l)[:300] or text[-1]


def main(args):
    if set(a for a in args if a.startswith("-")) - {"--gma", "--luajit"}:
        print(__doc__)
        return 2
    luajit = args[args.index("--luajit") + 1] if "--luajit" in args else shutil.which("luajit") or os.path.expandvars(r"%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe")
    if not os.path.exists(luajit):
        print("FAIL luajit not found (pass --luajit)")
        return 1
    py = lambda name, *more: (lambda: last([sys.executable, os.path.join(TOOLS, name), *more]))
    checks = [
        ("lua compile", lambda: compiles(luajit)),
        ("tests", lambda: last([luajit, "dev/tests/run_tests.lua"])),
        ("boot and wake", lambda: last([luajit, "dev/tests/boot_test.lua"])),
        ("net smoke + fuzz", lambda: last([luajit, "dev/tests/net_smoke.lua"])),
        ("chaos war", lambda: last([luajit, "dev/tools/bench/chaos.lua", "--seconds", "60", "--n", "8"])),
        ("static scan", py("static_scan.py", "--luajit", luajit)),
        ("layers", py("layers.py")),
        ("REFERENCE.md", py("docs_ref.py", "--check")),
        ("localization file", py("l10n.py", "--check")),
        ("addon.json", addon_json),
        ("ship layout", layout),
    ] + ([("gma build", gma)] if "--gma" in args else [])
    with ThreadPoolExecutor(4) as pool:
        results = list(pool.map(lambda c: c[1](), checks))
    for (name, _), (ok, detail) in zip(checks, results):
        print(("PASS " if ok else "FAIL ") + name + ": " + detail)
    print("ALL PASS" if all(ok for ok, _ in results) else "NOT SHIPPABLE")
    return 0 if all(ok for ok, _ in results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
