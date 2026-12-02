"""Publish Total Warfare to the Steam Workshop: gmad packs the addon (addon.json "ignore" decides what ships, the
same split as dev/tools/package.py), gmpublish uploads it with the icon in dev/workshop/.

Usage:
  python dev/tools/publish.py                                   build dist/total_warfare.gma, print the upload (dry run)
  python dev/tools/publish.py --upload --changes "what changed" upload; Steam must be running and signed in
The first upload creates the Workshop item and writes its id to dev/workshop/workshop_id.txt; later uploads update
that item. Before any upload: `python dev/tools/check.py --internal --gma` ends in ALL PASS (WORKSHOP.md, RELEASE.md).
"""
import argparse
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BIN = os.path.normpath(os.path.join(ROOT, "..", "..", "..", "bin"))  # GarrysMod/bin: gmad.exe, gmpublish.exe
WORKSHOP = os.path.join(ROOT, "dev", "workshop")
ICON = os.path.join(WORKSHOP, "icon.jpg")  # 512x512 JPEG
ID_FILE = os.path.join(WORKSHOP, "workshop_id.txt")
GMA = os.path.join(ROOT, "dist", "total_warfare.gma")


def build():
    """Packs the addon into GMA; exits with gmad's complaint on failure."""
    os.makedirs(os.path.dirname(GMA), exist_ok=True)
    result = subprocess.run([os.path.join(BIN, "gmad.exe"), "create", "-folder", ROOT, "-out", GMA], capture_output=True, text=True)
    if result.returncode != 0 or not os.path.exists(GMA):
        sys.exit("gmad failed:\n" + (result.stdout + result.stderr).strip())
    print(f"built {GMA} ({os.path.getsize(GMA) // 1024} KB)")


def item_id():
    """The Workshop id of the published item, or None before the first upload."""
    if not os.path.exists(ID_FILE):
        return None
    text = open(ID_FILE, encoding="utf-8").read().strip()
    return text if text.isdigit() else None


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--upload", action="store_true", help="really upload (default: dry run)")
    parser.add_argument("--changes", default="", help="change note for an update")
    args = parser.parse_args()
    build()
    item = item_id()
    publish = os.path.join(BIN, "gmpublish.exe")
    if item:
        command = [publish, "update", "-addon", GMA, "-id", item, "-changes", args.changes or "Update"]
    else:
        command = [publish, "create", "-addon", GMA, "-icon", ICON]
    if not args.upload:
        print("dry run, would run: " + subprocess.list2cmdline(command))
        return 0
    result = subprocess.run(command, capture_output=True, text=True)
    output = (result.stdout + result.stderr).strip()
    print(output)
    if result.returncode != 0:
        return 1
    if not item:
        found = re.search(r"UID:\s*(\d+)", output) or re.search(r"(\d{8,})", output)
        if found:
            with open(ID_FILE, "w", encoding="utf-8", newline="\n") as f:
                f.write(found.group(1) + "\n")
            print(f"Workshop id {found.group(1)} saved to {ID_FILE}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
