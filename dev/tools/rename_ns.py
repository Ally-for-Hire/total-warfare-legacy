"""One-shot, Total Warfare phase 0: rename the PB namespace to TW across code, tests and tools.

  python dev/tools/rename_ns.py            dry run: counts per rule, every distinct token changed, files touched
  python dev/tools/rename_ns.py --apply    rewrite the files and move the renamed paths (git mv)

What changes (tracked .lua .py .sh .ps1 .js .json only; docs keep their history):
  PB, PB_x, PBState ...        -> TW, TW_x, TWState ...   (the global, hooks, NW keys, timers, fields)
  pb_x                         -> tw_x                    (cvars, commands, net names, entity classes, files, data dirs)
  pb/ (paths, includes)        -> tw/        [pb]  -> [tw]       "pb.key" (localization keys) -> "tw.key"
  autorun/pb_npc_bases.lua     -> autorun/tw_total_warfare.lua       pb_npc_bases.properties -> tw_total_warfare.properties
What stays: the literal pb_npc_bases (the addon's folder on disk and in error text until the folder is renamed), the
history in docs, and the owner's untracked files.
A file the owner has uncommitted edits in is written twice: its working copy and the index entry (from HEAD) each
renamed on their own, so the commit carries only the rename and the owner's edits stay unstaged.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
EXTS = (".lua", ".py", ".sh", ".ps1", ".js", ".json")
SKIP = ("dev/tools/rename_ns.py",)  # this file quotes the old names

RULES = [  # (name, compiled pattern, replacement)
    ("autorun file", re.compile(r"autorun/pb_npc_bases\.lua"), "autorun/tw_total_warfare.lua"),
    ("properties file", re.compile(r"pb_npc_bases\.properties"), "tw_total_warfare.properties"),
    ("PB global and prefixes", re.compile(r"\bPB(?![a-z])"), "TW"),
    ("pb_ names", re.compile(r"\bpb_(?!npc_bases)"), "tw_"),
    ("pb/ paths", re.compile(r"\bpb/"), "tw/"),
    ("[pb] log tag", re.compile(r"\[pb\]"), "[tw]"),
    ("pb. localization keys", re.compile(r"([\"'`])pb\.(?=[A-Za-z<])"), r"\1tw."),
    ("pb. in comments", re.compile(r"\bpb\.(?=<)"), "tw."),
]

MOVES = [  # (old, new): applied to the whole path, longest first
    ("lua/pb", "lua/tw"),
    ("lua/entities/pb_base", "lua/entities/tw_base"),
    ("lua/entities/pb_soldier.lua", "lua/entities/tw_soldier.lua"),
    ("lua/entities/pb_missile.lua", "lua/entities/tw_missile.lua"),
    ("materials/pb", "materials/tw"),
    ("lua/autorun/pb_npc_bases.lua", "lua/autorun/tw_total_warfare.lua"),
    ("resource/localization/en/pb_npc_bases.properties", "resource/localization/en/tw_total_warfare.properties"),
    ("dev/tools/pb_selftest_probe.lua", "dev/tools/tw_selftest_probe.lua"),
]


def git(*args, check=True, text=True, **kw):
    return subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=text, check=check, **kw)


def rewrite(text, stats, tokens):
    for name, pattern, repl in RULES:
        def sub(m, name=name, repl=repl):
            new = m.expand(repl)
            stats[name] = stats.get(name, 0) + 1
            tokens.setdefault(name, {})
            tokens[name][m.group(0) + " -> " + new] = tokens[name].get(m.group(0) + " -> " + new, 0) + 1
            return new
        text = pattern.sub(sub, text)
    return text


def moved(path):
    for old, new in MOVES:
        if path == old or path.startswith(old + "/"):
            return new + path[len(old):]
    base = os.path.basename(path)
    if base.startswith("pb_") and not path.startswith("lua/entities/"):
        return os.path.join(os.path.dirname(path), "tw_" + base[3:]).replace("\\", "/")
    return path


def main():
    apply = "--apply" in sys.argv
    files = [f for f in git("ls-files").stdout.splitlines() if f.endswith(EXTS) and f not in SKIP]
    dirty = set(git("diff", "--name-only").stdout.split())  # owner's uncommitted edits
    stats, tokens, touched = {}, {}, 0
    plan = []
    for f in files:
        path = os.path.join(ROOT, f)
        raw = open(path, "rb").read()
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            print("skip (not utf-8):", f)
            continue
        new = rewrite(text, stats, tokens)
        index_new = None
        if f in dirty:  # the committed version gets the rename on its own
            head = git("show", "HEAD:" + f, text=False).stdout.decode("utf-8")
            index_new = rewrite(head, {}, {})
        if new != text or moved(f) != f:
            touched += 1
            plan.append((f, text, new, index_new))
    print("files rewritten or moved: %d of %d" % (touched, len(files)))
    for name, n in sorted(stats.items(), key=lambda kv: -kv[1]):
        print("  %-26s %6d" % (name, n))
    print("distinct tokens changed (rule: old -> new, count):")
    for name, toks in tokens.items():
        for tok, n in sorted(toks.items(), key=lambda kv: -kv[1])[:60]:
            print("  [%s] %s  x%d" % (name, tok, n))
    if not apply:
        print("\ndry run: nothing written (use --apply)")
        return
    for f, text, new, index_new in plan:
        dest = moved(f)
        if index_new is not None:  # owner-modified: index gets HEAD renamed, the working copy keeps their edits
            blob = subprocess.run(["git", "-C", ROOT, "hash-object", "-w", "--stdin"], input=index_new.encode("utf-8"), capture_output=True, check=True).stdout.decode().strip()
            git("update-index", "--force-remove", f)
            git("update-index", "--add", "--cacheinfo", "100644,%s,%s" % (blob, dest))
            os.makedirs(os.path.dirname(os.path.join(ROOT, dest)), exist_ok=True)
            open(os.path.join(ROOT, dest), "w", encoding="utf-8", newline="").write(new)
            if dest != f:
                os.remove(os.path.join(ROOT, f))
            continue
        if dest != f:
            os.makedirs(os.path.dirname(os.path.join(ROOT, dest)), exist_ok=True)
            git("mv", f, dest)
        open(os.path.join(ROOT, dest), "w", encoding="utf-8", newline="").write(new)
    done = {moved(f) for f, _, _, _ in plan} | {f for f, _, _, _ in plan}
    for f in git("ls-files").stdout.splitlines():  # tracked files that only move (icon, localization file)
        dest = moved(f)
        if dest != f and f not in done and os.path.exists(os.path.join(ROOT, f)):
            os.makedirs(os.path.dirname(os.path.join(ROOT, dest)), exist_ok=True)
            git("mv", f, dest)
    # Whole directories and the entity folder's files moved with their contents above; clear empty old dirs.
    for old in ("lua/pb", "lua/entities/pb_base", "materials/pb"):
        for dirpath, dirnames, filenames in os.walk(os.path.join(ROOT, old), topdown=False):
            if not filenames and not dirnames:
                os.rmdir(dirpath)
    print("applied")


if __name__ == "__main__":
    main()
