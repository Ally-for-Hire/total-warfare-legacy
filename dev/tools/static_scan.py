"""Static cross-checks of the shipped Lua: names that only fail when their line runs.

Usage: python dev/tools/static_scan.py [--luajit PATH] [--self-test]

Checks (shipped files only: lua/ without lua/tw/dev, lua/tests, lua/gluatest):
  1. Every call into a TW module (`TW.Module.Fn(`, or through a file's `local X = TW.Module` alias) has a definition
     somewhere in lua/ (dev files may define; only shipped files are checked for calls).
  2. Every `TW.CV.Name` / `TW.ClientCV.Name` (and aliases) is a setting registered in sh_config.lua; every `TW.Net.Name`
     is a registered message name.
  3. Every TW_ hook that is listened for is fired somewhere. (Fired with no listener is allowed: extension points,
     dev/docs/EXTENDING.md.)
  4. Every TW_ networked or global name that is read is set somewhere, with the same type.
  5. No TW_ field on an entity is a flag (= true) in one place and a number in another: two features took the same name.
  6. With --luajit: no shipped file writes a global other than TW (bytecode listing, GSET).

A code-only stretch cannot run the game; these catch the misspelled function, setting, hook or networked name that a
test with mocks does not. --self-test seeds one fault of each kind in memory and requires every one to be reported.
Exit code 0 and a last line starting "static scan: ok" when clean.
"""
import collections
import glob
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SKIP = re.compile(r"lua[\\/](tests|gluatest)[\\/]|licenses\.lua$")
DEV = re.compile(r"tw[\\/]dev[\\/]")


def strip_comments(s):
    s = re.sub(r"--\[\[.*?\]\]", "", s, flags=re.S)
    out = []
    for line in s.split("\n"):
        i = line.find("--")
        if i >= 0 and line[:i].count('"') % 2 == 0 and line[:i].count("'") % 2 == 0:
            line = line[:i]
        out.append(line)
    return "\n".join(out)


def load():
    src = {}
    for f in glob.glob(os.path.join(ROOT, "lua", "**", "*.lua"), recursive=True):
        rel = os.path.relpath(f, ROOT)
        if not SKIP.search(rel):
            with open(f, encoding="utf-8", errors="replace") as h:
                src[rel] = strip_comments(h.read())
    return src


ALIAS_ONE = re.compile(r"\blocal\s+([A-Za-z_]\w*)\s*=\s*TW\.([A-Z]\w*)\s*(?:or\s*\{\s*\})?\s*$", re.M)
ALIAS_MANY = re.compile(r"\blocal\s+([\w\s,]+?)\s*=\s*((?:TW\.[A-Z]\w*\s*,\s*)*TW\.[A-Z]\w*)\s*$", re.M)
ALIAS_BACK = re.compile(r"^\s*TW\.([A-Z]\w*)\s*=\s*([A-Za-z_]\w*)\s*$", re.M)  # local Slabs = {} then TW.Slabs = Slabs
TARGET = r"(?:\bTW\.([A-Z]\w*)|(?<![\w.:])([A-Za-z_]\w*))\.([A-Za-z_]\w*)"


def aliases(s):
    al = {}
    for m in ALIAS_MANY.finditer(s):
        names = [x.strip() for x in m.group(1).split(",")]
        mods = [x.strip()[3:] for x in m.group(2).split(",")]
        if len(names) == len(mods):
            al.update(zip(names, mods))
    for m in ALIAS_ONE.finditer(s):
        al[m.group(1)] = m.group(2)
    for m in ALIAS_BACK.finditer(s):
        if m.group(2) != "TW":
            al[m.group(2)] = m.group(1)
    return al


def scan(src):
    """Returns (problems, counts)."""
    problems = []
    shipped = {f: s for f, s in src.items() if not DEV.search(f)}

    # 1. module calls
    defs = collections.defaultdict(set)
    uses = collections.defaultdict(list)
    for f, s in src.items():
        al = aliases(s)
        for i, line in enumerate(s.split("\n"), 1):
            for m in re.finditer(r"\bfunction\s+(?:TW\.([A-Z]\w*)|([A-Za-z_]\w*))[.:]([A-Za-z_]\w*)\s*\(", line):
                mod = m.group(1) or al.get(m.group(2))
                if mod:
                    defs[mod].add(m.group(3))
            if "=" in line:
                for m in re.finditer(TARGET, line.split("=")[0]):
                    mod = m.group(1) or al.get(m.group(2))
                    if mod:
                        defs[mod].add(m.group(3))
            if f in shipped:
                for m in re.finditer(TARGET + r"\s*\(", line):
                    mod = m.group(1) or al.get(m.group(2))
                    if mod:
                        uses[(mod, m.group(3))].append(f"{f}:{i}")
    for (mod, fn), where in sorted(uses.items()):
        if fn not in defs[mod]:
            problems.append(f"call to TW.{mod}.{fn} has no definition ({where[0]})")

    # 2. settings and net names
    cfg = next((s for f, s in src.items() if f.replace("\\", "/").endswith("tw/sh_config.lua")), "")
    server = set(re.findall(r"^\s*(\w+)\s*=\s*Var\(", cfg, flags=re.M))
    client = set(re.findall(r"^\s*(\w+)\s*=\s*ClientVar\(", cfg, flags=re.M))
    net_block = re.search(r"TW\.Net\s*=\s*\{(.*?)\n\}", cfg, flags=re.S)
    net = set(re.findall(r"(\w+)\s*=\s*\"tw_\w+\"", net_block.group(1))) if net_block else set()
    refs = 0
    for f, s in shipped.items():
        al = dict(re.findall(r"\blocal\s+(\w+)\s*=\s*TW\.(CV|ClientCV)\b\s*$", s, flags=re.M))
        for i, line in enumerate(s.split("\n"), 1):
            found = [("CV", m.group(1)) for m in re.finditer(r"\bTW\.CV\.(\w+)", line)]
            found += [("ClientCV", m.group(1)) for m in re.finditer(r"\bTW\.ClientCV\.(\w+)", line)]
            for a, kind in al.items():
                found += [(kind, m.group(1)) for m in re.finditer(r"(?<![\w.])" + re.escape(a) + r"\.(\w+)", line)]
            for kind, name in found:
                refs += 1
                if name not in (server if kind == "CV" else client):
                    problems.append(f"unknown {'server' if kind == 'CV' else 'client'} setting {name} ({f}:{i})")
            for m in re.finditer(r"\bTW\.Net\.(\w+)", line):
                if net and m.group(1) not in net:
                    problems.append(f"unknown net message name {m.group(1)} ({f}:{i})")

    # 3. hooks, 4. networked names
    fired, heard = collections.defaultdict(list), collections.defaultdict(list)
    setv, getv = collections.defaultdict(list), collections.defaultdict(list)
    for f, s in shipped.items():
        for i, line in enumerate(s.split("\n"), 1):
            for m in re.finditer(r"hook\.(?:Run|Call)\(\s*\"(TW_\w+)\"", line):
                fired[m.group(1)].append(f"{f}:{i}")
            for m in re.finditer(r"hook\.Add\(\s*\"(TW_\w+)\"", line):
                heard[m.group(1)].append(f"{f}:{i}")
            for m in re.finditer(r"Set((?:NW2?|Global2?)\w+)\(\s*\"(TW_\w+)\"", line):
                setv[m.group(2)].append((m.group(1), f"{f}:{i}"))
            for m in re.finditer(r"Get((?:NW2?|Global2?)\w+)\(\s*\"(TW_\w+)\"", line):
                getv[m.group(2)].append((m.group(1), f"{f}:{i}"))
    for name, where in sorted(heard.items()):
        if name not in fired:
            problems.append(f"hook {name} is listened for but never fired ({where[0]})")
    for name, reads in sorted(getv.items()):
        if name not in setv:
            problems.append(f"networked name {name} is read but never set ({reads[0][1]})")
        elif {t for t, _ in reads} != {t for t, _ in setv[name]}:
            problems.append(f"networked name {name} is set as {sorted({t for t, _ in setv[name]})} and read as {sorted({t for t, _ in reads})} ({reads[0][1]})")

    # 5. one name, two meanings (0 is true in Lua, so a counter switches the other feature's flag on)
    fields = collections.defaultdict(dict)
    for f, s in shipped.items():
        for i, line in enumerate(s.split("\n"), 1):
            for m in re.finditer(r"((?:[\w.]+\s*,\s*)*[\w.]+)\s*=(?!=)\s*([^;]*)", line.split("--")[0]):
                for left, right in zip(m.group(1).split(","), m.group(2).split(",")):
                    field, kind = re.search(r"\.(TW_\w+)\s*$", left), re.match(r"\s*(?:(true\b)|\d)", right)
                    if field and kind:
                        fields[field.group(1)].setdefault("a flag" if kind.group(1) else "a number", f"{f}:{i}")
    for name, kinds in sorted(fields.items()):
        if len(kinds) > 1:
            problems.append(f"field {name} is a flag ({kinds['a flag']}) and a number ({kinds['a number']})")

    counts = f"{len(uses)} module calls, {refs} setting references, {len(heard)} hooks, {len(getv)} networked names"
    return problems, counts


def global_writes(luajit):
    problems, files = [], 0
    for f in glob.glob(os.path.join(ROOT, "lua", "**", "*.lua"), recursive=True):
        rel = os.path.relpath(f, ROOT)
        if SKIP.search(rel) or DEV.search(rel):
            continue
        files += 1
        r = subprocess.run([luajit, "-bl", f], capture_output=True, text=True)
        names = set(re.findall(r"GSET\s+\d+\s+\d+\s+;\s*\"([^\"]+)\"", r.stdout))
        for n in sorted(names - {"TW"}):
            problems.append(f"{rel} writes the global {n}")
    return problems, files


def self_test(src):
    """Seeds one fault of each kind into a copy of the sources; every one must be reported."""
    seeded = dict(src)
    seeded[os.path.join("lua", "tw", "sv_seed.lua")] = "\n".join([
        "local Inf = TW.Infantry",
        "Inf.NoSuchFunctionAnywhere(1)",
        "local x = TW.CV.NoSuchSetting:GetBool()",
        "local y = TW.ClientCV.NoSuchClientSetting",
        "net.Start(TW.Net.NoSuchMessage)",
        'hook.Add("TW_NeverFiredAnywhere", "seed", function() end)',
        'local z = Entity(1):GetNW2Int("TW_NeverSetAnywhere", 0)',
        "a.TW_TwoMeanings, b = true, 1",
        "a.TW_TwoMeanings = 0",
    ])
    problems, _ = scan(seeded)
    want = ["NoSuchFunctionAnywhere", "NoSuchSetting", "NoSuchClientSetting", "NoSuchMessage", "TW_NeverFiredAnywhere", "TW_NeverSetAnywhere", "TW_TwoMeanings"]
    return [w for w in want if not any(w in p for p in problems)]


def main(argv):
    src = load()
    missed = self_test(src)
    if missed:
        print("static scan: FAILED its self-test, did not report: " + ", ".join(missed))
        return 1
    if "--self-test" in argv:
        print("static scan: self-test ok (seven seeded faults reported)")
        return 0
    problems, counts = scan(src)
    luajit = argv[argv.index("--luajit") + 1] if "--luajit" in argv else None
    if luajit:
        more, files = global_writes(luajit)
        problems += more
        counts += f", {files} files write no global but TW"
    for p in problems:
        print("  " + p)
    print(("static scan: ok, " + counts) if not problems else f"static scan: {len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
