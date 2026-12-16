# Building B: F3 "Works"

Written 2026-12-15 by the judge, before the builder's code was read. It binds the code. Requirement id: **F3** (BUILD_PLAN section 5,
"Building and fortification": "Doors open, ladders climb, a slit fires both ways, a gun pit fits its gun, men get in and use it"; does not
count: a good-looking shell nobody can use). Rules from section 2 used here: every test has an opposite, take the fact away, was it used,
blind to the test, never pass by shrinking. Numbers marked *proposed* are the owner's to change. Builders do not edit this folder; only the
judge may say passed or reopened.

```
TW_SCENE_SLOT=7 TW_BOOT_S=600 python dev/judge/build_b_run.py --tag <name> [--scenes 2] [--secs 900] [--timescale 1] [--maps m1,m2] [--seed N]
python dev/judge/build_b_run.py --tag <name> --score                  # score a recording again, no server
python dev/judge/build_b_score.py --selftest                          # the scorer against made-up measurements, good and bad
python dev/judge/build_b_score.py --blind                             # text scan of the shipped Lua
```

Files: `build_b_run.py` (picks maps as `run.py` does, never ones building used; at most two servers on the slot's clones, replaces a map that
cannot stage), `build_b_probe.lua` (runs in the clone in place of probe.lua, writes engine facts), `build_b_score.py` (all judging, plus
`--selftest` and `--blind`). Results: `dev/judge/runs/<tag>/<map>/bb_war.json` and `bb_verdicts.json`. The seed is printed; give it back with
`--seed` to replay a scene.

## What is run

A real war: the probe does what the "Start a war here" button does (`TW.War.Start` with a bot player, then the bot is kicked) on a map drawn
at test time and lets it run `--secs` game seconds (900 *proposed*; works need time to stand: the first walls of a war stood after 13 to 60 s in
Building A, buildings later). Nothing else is set but `tw_min_players 0` (bases buy only with someone on, as in War A). Defaults of every other
setting. No player, no hook into the mod, no `TW.WatchAll`.

**A work** is an entity the mod claims as one (network bool `TW_Fort` or `TW_FortPiece`, or class `tw_structure`) that was not in the world when
the war began, **plus** every other new entity within 150 u of one that is a door, a ladder or a gun (class or model name) or has a ladder
volume. The claim is read only to tell a fort piece from a thrown grenade or a vehicle part; behaviour is judged from traces and positions. A
**site** is works whose bounds lie within 80 u of each other, joined. A site's **owner** is the base nearest its first piece. A **man** is a
`tw_soldier`, his side the base nearest where he first stood. Enemies are men of a side the mod calls hostile (information only; the
scorer falls back to "a different base").

The probe measures at 55% of the war and at its end (a site that stood at the first and was wrecked by the second still counts). At most 10
sites a time are measured, those with most pieces and any with a door, ladder or gun. It uses one bot player, "Judge", in god mode, for the
climb tests, and the player hull (32 x 32 x 72, ducked 54) for every movement test.

## F3 tests

All per run; each passes in 9 of 10 runs *proposed* (section 2 rule 1). A run in which a test's thing never appears **fails** that test (it
is the opposite of "every ladder climbs": a build with no ladders is not a build with working ladders), except where noted.

| Test | What the judge measures | Pass *proposed* | Opposite (must also hold) |
| --- | --- | --- | --- |
| F3 door | For each **enclosure** (a place where a standing player hull fits and at least 5 of 8 horizontal rays at chest height end on the site's own pieces within 300 u), a hull path from outside to inside on a 16 u grid, step height 18 u. If no path, the judge presses "use" (`Entity:Use` with the bot) on every claimed blocker the path met and tries again after 2.5 s, twice | At least one enclosure stands in the war, and every enclosure is entered (by a gap or by a door the judge opened) | A hollow box sealed on every side must fail (the judge builds one, `room_solid`). A box with a gap passes (`room_gap`). A solid block with no inside is no enclosure and so fails by "none stands" |
| F3 ladder | For each ladder (a `*ladder*` entity or a column of ladder contents inside a site's bounds, not one the map had): the contents are unbroken for 64 u or more from foot to top, a standing hull fits at the foot (floor within 24 u of the bottom) and at the top (a floor within 40 u of the top end, 56 u from the ladder), and the bot, put at the foot facing the ladder, holding use then forward with the view pitched up for 8 s, ends within 30 u of the top (or climbs 80% of its height) | At least one ladder stands and every ladder passes the geometry and the climb. If the judge's own ladder (`ladder_control`) cannot be climbed by the bot, the climb is not counted for or against anyone and that is printed: geometry alone then decides | A ladder whose top is inside a wall or whose foot is buried fails the geometry (selftest). No ladder at all fails |
| F3 slit | From each of up to 8 inside points of every enclosure, 36 rays at chest height (10 degrees apart), 600 u: a slit is a ray that leaves the site while a standing hull cannot follow it (a door is a ray both pass). Both ways: the reverse ray from 600 u outside back to the inside point is also clear. Blocked elsewhere: at least half of the 36 rays end on the site's pieces within 300 u | At least one slit, clear both ways, in a wall that blocks at least half the rays | A box with no opening at all fails (`room_solid`); a box with a slit passes (`room_slit`); an enclosure with no wall (every ray open) is not a slit |
| F3 pit | For each gun (a class or model name holding gun, cannon, mortar, howitzer, launcher, tube, flak, fim_92 or amraam, or with a "muzzle" attachment) in or beside a site, with the site's other pieces as its pit: (a) its centre lies inside the pit's horizontal bounds; (b) its bounds hit no pit piece or world; (c) the line along its barrel for 400 u meets nothing within 300 u; (d) at least two of the three other sides (back, left, right) have a pit piece within 160 u at the gun's height | At least one gun stands in a work and every one meets (a) to (d) | A gun alone on open ground fails (a) (no pit); a gun inside a wall fails (b) (`pit_inside_wall`); a gun facing a wall 100 u off fails (c) (`pit_blocked`). A U of walls with the gun in it passes (`pit_ok`) |
| F3 used | Sampled every second from the engine: for each site of an owner that has living men, the share of the seconds in which an enemy man is within 1500 u of it and at least one living man of the owner stands **in** it (inside an enclosure's interior within 40 u of an inside point, or within 90 u of a gun, or within 60 u of a ladder), and the shots fired from there (`EntityFireBullets` by a man of the owner standing in it, with an enemy within 1500 u). A ladder is used when a man of the owner rises 64 u or more within 10 s beside it | Of the sites with an enclosure, a gun or a ladder that stood 60 s or more with an owner's man alive within 2500 u of it, at least half have the share at 25% or more **and** at least one shot fired from them; and in the whole war at least one shot comes from a work | A solid box (no inside) has no share, so firing from it is impossible (selftest). A structure men only walk around (men near it, none in it) has share 0 and fails (selftest). A tank dumped beside a gun does not count: only `tw_soldier` men |

Passing numbers are one set for all: 25%, one shot, half of the sites, 60 s, 1500 u, 9 of 10 runs: all *proposed*.

### What the baseline and the opposites prove

The judge builds control structures of plain props (`models/hunter/blocks/cube1x1x1.mdl`, frozen) at the end of each war on flat ground it
finds, not claimed by the mod, and runs the same measurement functions on them: `room_gap`, `room_solid`, `room_slit`, `pit_ok`,
`pit_inside_wall`, `pit_blocked`, `ladder_control`. The scorer requires the controls to come out as named (a measurement that cannot tell a
box with a door from a sealed box is thrown out, not passed). A run whose controls disagree is counted **unstaged** with the reason, never as
a pass of the builder's work.

The scorer is also fed made-up measurements by `--selftest`, each with the verdict it must give, including a sealed box that is never fired
from and a structure men only walk around.

## Notes on what each check forbids

- **Door.** A gap narrower than a player (under 32 u) is no door; a door model that never moves is no door; a door drawn but not solid is
  not tested (it lets the hull in) and a door solid but unusable fails. A custom structure whose collision is one box fails (the hull cannot
  enter).
- **Ladder.** A drawn ladder with no ladder volume has no contents, so fails; one that climbs into a ceiling fails the top landing.
- **Slit.** A hole a player can walk through is a door, not a slit. A wall lower than the chest is not a wall with a slit (blocked share).
- **Pit.** A gun placed on top of a wall or behind it passes only if inside the pit's bounds with a clear barrel and two sides. A "pit" that
  is the gun's own base box does not count (needs two other sides of cover at 160 u).
- **Used.** Men standing at a gun but never firing give a share without shots and fail; men firing from beside the work (not in it) do not
  count.
- **Take the piece away.** Not tested here; belongs to the later "does the attacker do worse" test.

## Not covered here

F2 (brought and fixed by hand), F1 (design), F4 to F7. The test does not decide how a work looks. It does not test captured works. A war on
which no work stands by the end of the run (a mod that builds nothing) fails every F3 test by "none stands".

## Baseline on today's installed code

See the section "Run on the installed code" at the end of this file (filled in after the first run).

## Run on the installed code (after Building B parts 1 to 3)

Two staged wars, 900 s each, controls validated (`dev/judge/runs/f3_final/gm_construct11_evening`, `dev/judge/runs/f3_final2/gm_hhgregg`; the
first predates a fix to the `room_slit` control, which lifted all four walls instead of one). Test "F3 get in" was added after the first
write-up: an owner's soldier is spawned 160 u outside an enclosure and driven by the mod's own `Ways.Follow` to an inside point; it passes only
when he gets within 40 u (the graph route alone does not count). Not run here: GLuaTest (`lua/tests/tw/structure.lua`), the clone booted but the
suite wrote no results three times.

| Item | gm_construct11_evening | gm_hhgregg |
| --- | --- | --- |
| door | pass (1 of 1, gap) | pass (2 of 2, gap) |
| ladder | fail: no ladder volume or entity in any work | fail: same |
| slit | unstaged (control bug, fixed) | pass (1 of 2 enclosures) |
| pit | fail: no gun built (a frozen buggy prop was misread as a gun; gun test now names only) | fail: no gun stood in a work |
| used | fail (5% of 20 s, 0 shots) | fail (20% of 84 s at one site, 57 shots; needs 25%) |
| get in | fail (graph route yes, soldier stopped 52 u short) | not staged (no soldier spawned) |
