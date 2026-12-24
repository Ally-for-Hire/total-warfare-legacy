"""Build the shippable mod: only what players need, nothing from dev/.

Usage: python dev/tools/package.py [--out DIR]
Writes DIR/<folder name>/ (a drop-in addon folder) and DIR/<folder name>.zip; DIR defaults to dist/ in the repo
(gitignored). The Workshop upload (gmad, `python dev/tools/check.py --gma`) uses addon.json "ignore", which check.py
keeps in step with SHIP and DEV below.
"""
import os
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
NAME = os.path.basename(ROOT)  # the addon's folder name ("Total Warfare"); the package keeps it

# Top-level entries that ship, and the ones that never do. Every top-level entry must be in one of them (check.py).
SHIP = ("addon.json", "lua", "materials", "resource", "README.md", "GUIDE.md", "CHANGELOG.md", "NOTICE.md", "LICENSE")
DEV = ("dev", "dist", "CLAUDE.md", ".gitignore", ".gitattributes", ".git", ".codegraph")
# Inside shipped folders: GLuaTest specs and its extension must sit under lua/ to be found, but are dev-only.
DEV_INSIDE = ("lua/tests", "lua/gluatest", "lua/tw/dev")
# addon.json "ignore" must contain these so a Workshop upload matches the package.
# "*.md" and "LICENSE": gmad's whitelist refuses them (the licence texts ship in lua/tw/licenses.lua instead).
GMAD_IGNORE = ("dev/*", "dist/*", "lua/tests/*", "lua/gluatest/*", "lua/tw/dev/*", ".gitignore", ".gitattributes", "*.md", "LICENSE", ".codegraph/*")


def ship_files(root=ROOT):
    """Repo-relative paths of every file that ships."""
    out = []
    for top in SHIP:
        p = os.path.join(root, top)
        if os.path.isfile(p):
            out.append(top)
            continue
        for dirpath, dirs, names in os.walk(p):
            rel = os.path.relpath(dirpath, root).replace("\\", "/")
            dirs[:] = [d for d in dirs if (rel + "/" + d) not in DEV_INSIDE and d != "__pycache__"]
            out.extend(rel + "/" + n for n in names)
    return sorted(out)


def layout_problems(root=ROOT):
    """Top-level entries that are neither shipped nor dev, and addon.json ignore patterns that are missing."""
    import json
    bad = [e for e in os.listdir(root) if e not in SHIP and e not in DEV]
    with open(os.path.join(root, "addon.json"), encoding="utf-8") as f:
        ignore = json.load(f).get("ignore", [])
    bad += ["addon.json ignore lacks " + g for g in GMAD_IGNORE if g not in ignore]
    return bad


def main(argv):
    out = os.path.abspath(argv[argv.index("--out") + 1]) if "--out" in argv else os.path.join(ROOT, "dist")
    bad = layout_problems()
    if bad:
        print("package: refused, layout problems: " + "; ".join(bad))
        return 1
    dst = os.path.join(out, NAME)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    files = ship_files()
    for rel in files:
        os.makedirs(os.path.dirname(os.path.join(dst, rel)) or dst, exist_ok=True)
        shutil.copy2(os.path.join(ROOT, rel), os.path.join(dst, rel))
    zpath = os.path.join(out, NAME + ".zip")
    with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
        for rel in files:
            z.write(os.path.join(dst, rel), NAME + "/" + rel)
    size = sum(os.path.getsize(os.path.join(dst, r)) for r in files)
    print(f"package: {len(files)} files, {size / 1024:.0f} KB -> {dst} and {zpath}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
