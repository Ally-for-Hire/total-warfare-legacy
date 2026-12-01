"""Total Warfare layers: which layer each lua/tw file belongs to, and the rule that keeps the engine mod-agnostic.

  python dev/tools/layers.py            check (exit 1 on failure)
  python dev/tools/layers.py --write    rewrite dev/tools/layers_baseline.json from the current counts (only to LOWER it)
  python dev/tools/layers.py --list     files per layer

Layers (lua/tw, still one flat folder: the physical move into folders happens when the engine is clean):
  core       config, logging, patches, migration, timers: no mod knowledge
  engine     the war: sectors, regions, assaults, generals, factions, intel, economy, net, debug
  acf        the ACF vehicle provider: the Unit objects, paste/dupes, driving, guards, library
  soldier    the infantry provider (tw_soldier engine and its brains)
  ui         client files
Rule: core and engine files name no mod. Every file must be listed; a file's count of the words ACF and CFW (any case) may only
fall below dev/tools/layers_baseline.json, and a file the baseline does not list must have none. The end state is an
empty baseline: the engine folder contains no "ACF".
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "lua", "tw")
BASE = os.path.join(ROOT, "dev", "tools", "layers_baseline.json")

ACF = [
    "licenses", "sv_acf_clans", "sv_foundry", "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sh_marks", "cl_marks", "sv_acf_compat", "sv_arsenal", "sv_acf_damage", "sv_acf_provider", "sv_acf_guards", "sv_acf_ledger", "sv_acf_netcheck", "sv_chips", "sv_dupecodec", "sv_paste", "sv_paste_constraints", "sv_packs", "sv_vehicles",
    "sv_vnav", "sv_carry", "sv_ground", "sv_insert", "sv_escort", "sv_field", "sv_unit", "sv_unit_drive", "sv_unit_health",
    "sv_unit_render", "sv_unit_rescue", "sv_unit_route", "sv_unit_sense", "sv_unit_spawn", "sv_unit_stall", "sv_unit_tactics",
]
SOLDIER = [
    "sv_soldier_provider", "sv_spawnmenu_provider",
    "sv_infantry", "sv_infantry_aim", "sv_infantry_at", "sv_infantry_brain", "sv_infantry_cover", "sv_infantry_missile",
    "sv_infantry_ride", "sv_infantry_swep", "sv_infantry_targets", "sv_infantry_warmup", "sv_infection", "sv_medic",
]
CORE = ["sh_config", "sh_debuglog", "sh_arch", "sh_factions", "sv_faction_files", "sv_patches", "sv_migrate", "sv_tick", "sv_governor", "sv_persist", "sv_brain",
        "sv_adapt", "sv_debug", "sv_debug_cmd", "sv_debug_overlay"]
LAYERS = {"acf": set(ACF), "soldier": set(SOLDIER), "core": set(CORE)}


def layer_of(name):
    stem = name[:-4]
    if name.startswith("cl_"):
        return "ui"
    for layer, names in LAYERS.items():
        if stem in names:
            return layer
    return "engine"


def counts():
    out = {}
    for name in sorted(os.listdir(SRC)):
        if name.endswith(".lua") and layer_of(name) in ("core", "engine"):
            text = open(os.path.join(SRC, name), encoding="utf-8", errors="replace").read()
            n = len(re.findall("acf|cfw", text, re.I))
            if n:
                out[name] = n
    return out


def main():
    got = counts()
    if "--list" in sys.argv:
        for layer in ("core", "engine", "acf", "soldier", "ui"):
            print(layer, [n for n in sorted(os.listdir(SRC)) if n.endswith(".lua") and layer_of(n) == layer])
        return 0
    if "--write" in sys.argv:
        json.dump(got, open(BASE, "w"), indent=1, sort_keys=True)
        print("baseline written: %d files, %d mentions" % (len(got), sum(got.values())))
        return 0
    base = json.load(open(BASE)) if os.path.exists(BASE) else {}
    bad = ["%s: %d mentions of ACF, baseline %d" % (n, c, base.get(n, 0)) for n, c in got.items() if c > base.get(n, 0)]
    names = {n for n in os.listdir(SRC) if n.endswith(".lua")}
    stale = [n for n in LAYERS["acf"] | LAYERS["soldier"] | LAYERS["core"] if n + ".lua" not in names]
    bad += ["layer lists name a missing file: " + n for n in sorted(stale)]
    left = sum(got.values())
    print(("PASS" if not bad else "FAIL") + " layers: engine+core hold %d ACF mentions in %d files (baseline %d); %s"
          % (left, len(got), sum(base.values()), "; ".join(bad[:5]) if bad else "none grew"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
