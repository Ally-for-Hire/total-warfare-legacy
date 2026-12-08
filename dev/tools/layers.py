"""Total Warfare layers: which layer each lua/tw file belongs to, and the rule that keeps the engine mod-agnostic.

  python dev/tools/layers.py            check (exit 1 on failure)
  python dev/tools/layers.py --write    rewrite dev/tools/layers_baseline.json from the current counts (only to LOWER it)
  python dev/tools/layers.py --list     files per layer

Layers (lua/tw, still one flat folder: the physical move into folders happens when the engine is clean):
  core       config, logging, patches, migration, timers: no mod knowledge
  engine     the war: sectors, regions, assaults, generals, factions, intel, economy, net, debug
  terrain    the world's ground: nav graph, vehicle lanes, Ways, field, spatial grid, ground queries, sectors, regions
  story      what the war leaves behind and tells: memory, chronicle, director, ambience, banter (server and client)
  acf        the ACF vehicle provider: the Unit objects, paste/dupes, driving, guards, library
  soldier    the infantry provider (tw_soldier engine and its brains)
  ui         client files of the engine
Rule: core, engine, terrain and story files name no mod. Every file is listed in exactly one layer; a file's count of the
words ACF and CFW (any case) may only fall below dev/tools/layers_baseline.json, and a file the baseline does not list
must have none. The end state is an empty baseline: the engine folder contains no "ACF".
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "lua", "tw")
BASE = os.path.join(ROOT, "dev", "tools", "layers_baseline.json")

ACF = [
    "licenses", "sv_acf_clans", "sv_foundry", "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_toolkit", "sv_form", "sv_designer", "sv_pack", "sh_marks", "cl_marks", "sv_acf_compat", "sv_arsenal", "sv_acf_damage", "sv_acf_provider", "sv_acf_guards", "sv_acf_ledger", "sv_acf_netcheck", "sv_acf_memory", "sv_chips", "sv_dupecodec", "sv_paste", "sv_paste_constraints", "sv_packs", "sv_vehicles",
    "sv_carry", "sv_insert", "sv_escort", "sv_unit", "sv_unit_drive", "sv_unit_health",
    "sv_unit_render", "sv_unit_rescue", "sv_unit_route", "sv_unit_sense", "sv_unit_spawn", "sv_unit_stall", "sv_unit_tactics",
]
SOLDIER = [
    "sv_soldier_provider", "sv_spawnmenu_provider",
    "sv_infantry", "sv_infantry_aim", "sv_infantry_at", "sv_infantry_brain", "sv_infantry_cover", "sv_infantry_missile",
    "sv_infantry_ride", "sv_infantry_swep", "sv_infantry_targets", "sv_infantry_warmup", "sv_infection", "sv_medic",
]
CORE = ["sh_config", "sh_debuglog", "sh_arch", "sh_factions", "sv_faction_files", "sv_patches", "sv_migrate", "sv_tick", "sv_governor", "sv_persist", "sv_brain",
        "sv_adapt", "sv_debug", "sv_debug_cmd", "sv_debug_overlay",
        "sv_truth", "sv_know", "sv_know_grid", "sv_know_players", "cl_know", "sv_rules", "sv_apply"]  # the foundations, levels 1-6 (dev/FOUNDATIONS.md)
ENGINE = [
    "sh_doctrine", "sv_assault", "sv_campaign", "sv_caps", "sv_carrier", "sv_commander", "sv_contract", "sv_drop",
    "sv_emplace", "sv_events", "sv_expand", "sv_factions", "sv_farfight", "sv_foreign", "sv_fort", "sv_works", "sv_structure", "sv_kits", "sv_colony", "sv_colony_road", "sv_colony_run", "sv_general",
    "sv_general_think", "sv_grief", "sv_intel", "sv_ledger", "sv_legion", "sv_net", "sv_netcheck", "sv_problems",
    "sv_providers", "sv_quota", "sv_resupply", "sv_strike", "sv_supply", "sv_trials", "sv_war",
    "sv_war_place", "sv_watch",
]
TERRAIN = ["sv_nav", "sv_vnav", "sv_graph", "sv_route", "sv_world", "sv_ways", "sv_ways_block", "sv_ways_path", "sv_ways_follow", "sv_field",
           "sv_grid", "sv_ground", "sv_sectors", "sv_regions", "sv_placer", "sv_reading"]
STORY = ["sh_contracts", "sh_memory", "sv_memory", "sv_memory_ruins", "sv_voice", "cl_memory", "cl_chronicle", "sv_director", "sv_ambience", "cl_ambience", "cl_weather", "sv_banter"]
UI = ["cl_debug", "cl_hud", "cl_menu", "cl_menu_kit", "cl_menu_spec", "cl_menu_command", "cl_menu_forces", "cl_menu_factions",
      "cl_menu_garage", "cl_menu_battlefield", "cl_menu_settings", "cl_menu_world", "cl_menu_systems", "cl_plate_debris", "cl_style",
      "cl_territory", "cl_warmap"]
LAYERS = {"core": CORE, "engine": ENGINE, "terrain": TERRAIN, "story": STORY, "acf": ACF, "soldier": SOLDIER, "ui": UI}
CLEAN = ("core", "engine", "terrain", "story")  # the layers that name no mod
ORDER = ("core", "engine", "terrain", "story", "acf", "soldier", "ui")


def layer_of(name):
    """The layer of file Name (e.g. sv_nav.lua), or None when no layer lists it."""
    stem = name[:-4]
    for layer, names in LAYERS.items():
        if stem in names:
            return layer
    return None


def listing_problems(names):
    """Files no layer lists, files two layers list, and listed names with no file."""
    bad = []
    seen = {}
    for layer in ORDER:
        for stem in LAYERS[layer]:
            if stem in seen:
                bad.append("%s is listed in both %s and %s" % (stem, seen[stem], layer))
            seen[stem] = layer
    bad += ["%s is in no layer" % n for n in sorted(names) if n[:-4] not in seen]
    bad += ["layer lists name a missing file: " + s for s in sorted(seen) if s + ".lua" not in names]
    return bad


def counts():
    out = {}
    for name in sorted(os.listdir(SRC)):
        if name.endswith(".lua") and layer_of(name) in CLEAN:
            text = open(os.path.join(SRC, name), encoding="utf-8", errors="replace").read()
            n = len(re.findall("acf|cfw", text, re.I))
            if n:
                out[name] = n
    return out


def main():
    got = counts()
    if "--list" in sys.argv:
        for layer in ORDER:
            print(layer, [n for n in sorted(os.listdir(SRC)) if n.endswith(".lua") and layer_of(n) == layer])
        return 0
    if "--write" in sys.argv:
        json.dump(got, open(BASE, "w"), indent=1, sort_keys=True)
        print("baseline written: %d files, %d mentions" % (len(got), sum(got.values())))
        return 0
    base = json.load(open(BASE)) if os.path.exists(BASE) else {}
    bad = ["%s: %d mentions of ACF, baseline %d" % (n, c, base.get(n, 0)) for n, c in got.items() if c > base.get(n, 0)]
    bad += listing_problems({n for n in os.listdir(SRC) if n.endswith(".lua")})
    left = sum(got.values())
    print(("PASS" if not bad else "FAIL") + " layers: core, engine, terrain and story hold %d ACF mentions in %d files (baseline %d); %s"
          % (left, len(got), sum(base.values()), "; ".join(bad[:5]) if bad else "none grew"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
