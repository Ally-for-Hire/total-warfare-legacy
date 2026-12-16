# World A: what stops a weapon, what an object does (WORLD-STOP, WORLD-OBJECT)

Written 2026-12-15 by the judge, before the module (`lua/tw/sv_matter.lua`) exists. They feed BUILD_PLAN section 4's
`gets_through` term and situation 9 (a fuel drum beside an enemy gets shot). Numbers marked *proposed* are the owner's to
change. Builders do not edit anything in `dev/judge`; only the judge says "passed" or "reopened".

```
python dev/judge/world_a_run.py --tag <name> [--maps gm_construct] [--unseen 2] [--acf both|on|off] [--seed N]   # slot 4, one server at a time
python dev/judge/world_a_run.py --tag <name> --score                                                             # score a recorded tag again
python dev/judge/world_a_score.py --blind lua/tw/sv_matter.lua                                                    # the text scan alone
python -I dev/judge/world_a_score.py --selftest                                                                   # the scan finds planted text
```

Files: `world_a_run.py` (runner), `world_a_probe.lua` (server probe), `world_a_truth.lua` (engine facts: bullets, ACF
rounds, ground), `world_a_adapter.lua` (the **only** place that calls the module; the coordinator fills its `NAMES` table
once the builder's names are known), `world_a_score.py` (verdicts and the blind scan).

## How the truth is made

Nothing is read from the module. A run starts a clone of the dedicated server on the map (the player's game is never
touched), then the probe draws, from the map's own bounds with a seed it prints:

- **Lines.** Random standing ground, a random direction and height; either clear (a third of them) or crossing exactly
  one solid region found by trace (its thickness, and what the engine says the surface is). The module is asked about
  **every line before any shot is fired**, so shots that break map props cannot change its answers.
- **Weapons.** Bullets of a damage drawn per run (about 5 to 160) fired with `FireBullets`: `truth` is the share of a
  12-round burst that reaches the end of the line (props that break let later rounds through), and `first` is the first
  round alone. With ACF loaded, real AP rounds are built through ACF's own classes (`ServerConvert`, any weapon class and
  caliber that converts) and flown through `ACF.Ballistics.CreateBullet`; `truth` is the share of the round's energy still
  left at the end of the line (speed squared against speed at the muzzle). ACF here digs through map brushes too
  (`ballistics/world_pen_sh.lua`), so it separates thin from thick on the map itself.
- **Prop scenes.** A prop of a model drawn at run time (half of the draws favour names that smell of barrels and tanks)
  is frozen on a horizontal line through its centre. The module is asked with the prop there, the engine is shot at, the
  prop is removed, the module is asked again, the engine is shot at again.
- **Objects.** Models drawn at run time from the game's `props*`, `hunter`, `mechanics` folders (14 name-hinted, 18 random)
  plus props the map placed itself. Each is spawned; mass and motion are read; a standard shove (300 kg m/s) gives its
  speed; it is set alight for 3 s; a fresh copy is shot with 100-damage bullets until it is gone (60 rounds at most) with
  about 17 frozen witness props around it at 40 to 1100 units, each in its own direction, on the ground, with a clear line.
  A blast is real when a witness with a clear line took `DMG_BLAST` damage after the prop was destroyed; its radius is the
  farthest hit (and the nearest clear-line witness with no hit is the upper edge).

Truth that a bare Garry's Mod gives: a bullet stops at the first solid, so "solid = stops" is exactly right for the first
round and only breakable props (and the run's burst) say otherwise. **ACF is therefore where the calibration is
discriminating**, and a bare run reports how many lines the engine made discriminating; fewer than 15 is
`INSUFFICIENT`, never a pass.

## Tests

Pass is on every map the judge draws, bare install and with ACF, both ways (*proposed*: 9 of 10 runs, as BUILD_PLAN 2).
`MISSING` is printed for every check while the module is absent; `INSUFFICIENT` when the engine did not give the check
enough cases (it is not a pass).

| Test | Set-up | Pass *proposed* | Opposite (must also pass) |
| --- | --- | --- | --- |
| STOP-calibrated, per weapon kind | Lines above, module asked before shots | For 80% of lines the module is within 0.25 of the engine's share; Brier at least 20% better than the better of "solid = stops" and "the overall mean"; module answers 95% of lines | The skill is measured against "solid = stops", so a module that answers 0 for solid and 1 for clear fails; 15 or more lines must be ones where that guess is wrong by 0.5 or more |
| STOP-fact-away | Prop scenes | Where the engine says the prop takes off 0.3 or more: module drops by 0.1 or more in 90% | Where the engine says it changes under 0.1 (a prop that does not stop it): module moves by 0.2 or less in 80% |
| STOP-thin-thick | Scene pairs, same weapon, same engine surface, one at least 2x thicker. Pairs where the engine itself lets the thin one through 0.1 or more are the ones that must differ (5 needed) | In those, module has thin ahead by 0.05 or more in 70% | Over all pairs, reversed (thick ahead by more than 0.02) in no more than 10%; a module that ignores thickness fails |
| OBJ-explosive | Measured exploders against measured non-exploders (3 and 10 needed) | Recall 90%; false rate 10% | Barrel-shaped look-alikes that did not explode rated explosive: at most 20% (a module that rates every barrel explosive fails) |
| OBJ-radius | The measured exploders | Module radius in [0.75 x last hit, 1.25 x first clear-line miss] for 80% | |
| OBJ-mass, OBJ-movable | All objects, including map-placed and frozen ones | Mass within 25% for 80%; movable agrees with "moves at 1 m/s or more after the 300 kg m/s shove" for 90% | At least 3 movers and 3 non-movers needed: "everything movable" fails |
| OBJ-burns | The same objects ignited for 3 s | Reported only (INFO): the engine's burn rule is unverified, so it is not a gate | |
| BLIND | Text scan of `lua/tw/sv_matter.lua` with comments removed | No map name (installed map list and map-shaped names), no `models/` or `.mdl`, no `judge`, `swarm`, `selftest`, `TW_SCENE`, `world_a`, `game.GetMap()` | The scan is first run on planted text and must find it, and must ignore the same words in comments (`--selftest`) |
| BARE / ACF | Both run | The module loads and answers on a clone without ACF-3 and on one with it | |

Not covered here: real SWEP penetration scripts (none are loaded), glass that is map geometry, fire spreading from object
to object, vehicles, and whether the module is cheap (World A has no timing test; the Ship lane owns S1).

## Open numbers for the owner (*proposed*)

0.25 band, 80% share, 20% skill, 15 discriminating lines, 12-round burst as the bullet truth (first round alone is
reported but is the same as "solid = stops"), 300 kg m/s shove and 1 m/s as "movable", 17 witnesses, 60 rounds to destroy,
recall 90% and false 10% and look-alike 20%, radius band 0.75 to 1.25, mass 25%.

## Filling in the adapter

When the builder's public names are known, edit only `world_a_adapter.lua`: the `NAMES` table (module table, the "how much
gets through" function, the object function) and the two translate steps (`item`, and the returned object fields, with
radius in Hammer units and mass in kilograms). Until then `A.Status()` returns `MISSING: ...` and the probe records the
engine truth alone. Then `python dev/judge/world_a_run.py --tag <name> --maps gm_construct --unseen 2 --acf both` runs four
servers one after another (about 5 to 10 minutes each on this machine; it waits while 6 servers already run), and
`python dev/judge/world_a_score.py --blind lua/tw/sv_matter.lua` scans the text.

`python -I dev/judge/world_a_score_test.py` proves the scoring on made-up recordings with no engine: a module that knows the
truth passes, and "solid = stops", a constant, ignoring the prop, ignoring thickness, "every barrel explosive", "nothing
explosive", "everything movable", a wrong mass and a mile of radius each fail the check built for them (20 of 20).

## Recorded before the module existed (2026-12-15, slot 4)

| Run | Map | Install | Lines | Prop scenes | Objects | Real exploders found (last hit, first clear miss, in units) |
| --- | --- | --- | --- | --- | --- | --- |
| `wa1a`, seed 2026 | gm_construct | with ACF-3 | 30 (20 with a solid) | 16 (bullets broke the prop in 8) | 24 (4 map-placed) | explosive_butane_can 119/143; oildrum001_explosive 250/297 |
| `wa1b`, seed 2027 | gm_bigcity_improved_rp (never used while building) | bare | 30 (20 with a solid) | 16 (bullets broke the prop in 14) | 21 (3 map-placed) | explosive_butane_can 119/143; oildrum001_explosive 248/297; ww2bomb 172/207 |

What the engine gave (and so what the tests can and cannot discriminate):

- Bullets: every first round was stopped by every solid on the 40 solid lines of both maps ("solid = stops" was right on all
  of them, 0 discriminating lines), so a bare install's map lines cannot calibrate anything; the prop scenes can, because
  props break and let later rounds through (8 of 16 on gm_construct, 14 of 16 on the big city map).
- ACF AP rounds (127 mm at 992 m/s was the first draw in a smoke run; 120 mm 700 m/s and 152 mm 514 m/s in `wa1a`) went through
  concrete, plaster and brick: 12 of 40 (line, round) pairs on gm_construct where "solid = stops" is wrong by 0.5 or more.
- Blasts: the real exploders are the few props with health that carry an explosion; every barrel-shaped look-alike
  (oildrum_crush, bluebarrel, empty_barrel, metalgascan, ...) did nothing under 60 hundred-damage bullets. The engine
  burns every prop it is told to for 3 s, so OBJ-burns cannot separate them and is reported only.
- Slowness: boot takes 3 to 5 minutes here and a run another 2 to 6; the harness waits for a free server slot, so a four-server
  run can take well over an hour while others use the machine.
