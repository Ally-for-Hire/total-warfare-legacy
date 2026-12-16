# Building A: F2 "Built by hand"

Written 2026-12-15 by the judge, before the builder's code was used. It binds the code. Requirement id: **F2** (BUILD_PLAN section 5,
"Building and fortification": "Watched from start to finish, every piece is brought and fixed by someone, and stopping them stops the
work"; does not count: timers, pieces fading or rising in). Rules from section 2 used here: interrupt it, count the pieces, look away,
was it used, blind to the test, take the fact away. Numbers marked *proposed* are the owner's to change. Builders do not edit this
folder; only the judge may say passed or reopened.

```
TW_SCENE_SLOT=3 python dev/judge/build_a_run.py --tag <name> [--scenes 10] [--secs 240] [--width 2]   # stage, run, score
python dev/judge/build_a_run.py --tag <name> --score                                                     # score a recording again
python dev/judge/build_a_score.py --selftest                                                             # the scorer against made-up traces
python dev/judge/build_a_score.py --blind                                                                # text scan of the shipped Lua
```

Files: `build_a_run.py` (picks maps as `run.py` does, never ones building used; at most two servers; replaces a map that cannot
stage), `build_a_scene.lua` (runs in the clone, writes engine facts), `build_a_score.py` (all judging, plus `--selftest` and
`--blind`). The seed is printed; give it back with `--seed` to replay a scene. Results: `dev/judge/runs/<tag>/<map>/ba_<part>.json`
and `build_a_verdicts.json`.

## What is staged and what counts as a piece

Each map runs three parts one after another on one server. In each the judge fields two `tw_base` entities on flat open ground chosen
at run time from the mod's own walkable points (side A 400 points, a crew of seven riflemen by `TW.Infantry.SpawnSquad`; side B, 2200 to
4200 u away, 0 points and no men, only there so A has an enemy to face). Nothing else is set: no cvar, no `TW.WatchAll`, no hook into
the mod.

| Part | Player | Length | Purpose |
| --- | --- | --- | --- |
| main | a bot player stands 450 u behind the base, flagged FL_NOTARGET (a watcher, not a target: a side-less player is an enemy to every side under tw_hunt_players, and drew the squad home) | `--secs` (240 s *proposed*; the demo below used 120) | the unhindered job, and the opposite of "builds nothing" |
| unwatched | none on the server | the same | look away |
| interrupt | the same bot | until a piece has been carried 5 m, then 20 s, then 40 s | shoot the carrier, then every man of the side |

Which of main and unwatched runs first comes from the seed.

**A piece** is any `prop_physics`, `prop_dynamic` or `prop_physics_multiplayer` that was not in the world when the part began **and that the
mod claims as a work** (its network bool `TW_Fort`, set by `TW.Works`, read at every sample and never used to judge behaviour, only to tell a
fort piece from a thrown grenade, a vehicle part or an ammunition crate). Mines are pieces too. Every other new prop is counted and its
model printed in the count check, with how many sat frozen for 20 s: a builder that leaves its pieces unclaimed shows up there, and the
owner decides whether that is a fault (see questions). The claim has to be made from the piece's first appearance: a piece that only
becomes a work once fixed cannot be told from a grenade while it is carried, so it would fail interrupt with "no carrier". **A man** is a `tw_soldier`; his side is the base nearest to where he first stood. **Frozen** is
the physics object's `IsMotionEnabled() == false` (no physics object counts as frozen). **Living** is health above 0 and not downed.
**A depot** is any entity whose class name holds depot, cache, stockpile, supplydrop or yard, and a side's forward post: a forward post
stocks supply of its own (sv_fort.lua F.Depot), and is a plain prop the class rule cannot see, so it is the one entry the scene takes
from the mod's works register (kind `post`, side by its owner), as the Building B judge does. Sampled five times a second from the
engine. No other mod flag, list, log or convar is read to decide anything; the other mod value read is `works_cover`, printed as
information.

## F2 tests

| Test | Set-up | Pass *proposed* | Opposite (must also pass) | Measured by |
| --- | --- | --- | --- | --- |
| F2 brought | main | Every piece: (a) first stood within 500 u of a base or depot of its side (horizontal); (b) a living man of its side within 150 u of it at first sight; (c) every moment it moved, a living man of its side within 150 u of it at both ends of the step; (d) never faster than 400 u/s between samples (no jump); (e) came to rest at least 100 u from where it first stood (it did not appear at its slot) | A part in which no piece appears fails (a build that never builds); a piece must move to count (e) | Prop positions, soldier positions and health |
| F2 risen | main | No piece first seen with its lowest point more than 30 u under the ground at its middle (ground by a world-only trace; a 4 u bury and a slope pass); no frozen piece climbs 10 u or more by itself while no man is near | A piece set on the ground from above passes | Prop bounds, world trace, motion state |
| F2 fixed by someone | main | Every piece that ends frozen was loose for a time first (not frozen on its first sample), and a living man of its side stood within 160 u of it, moving under 60 u/s, for at least 3 s in the 30 s before the freeze, and one was still within 160 u at the freeze | At least 3 pieces get fixed in the part: a build that fixes nothing fails; a fixing that nobody works at fails | Motion state over time, soldier positions and health |
| F2 count the pieces | main | Every piece seen is exactly one of: fixed (frozen at the end), loose, lost. A loss has a cause: damage to it within 3 s, or a living man within 150 u. An appearance has a cause: a man of its side beside it. The mod's own register of cover is printed beside the world's count (information) | A part with no piece fails | Entities in the world, damage hook, soldier positions |
| F2 interrupt | interrupt | When a piece is 5 m or more from where it first stood and moving, the judge kills the man nearest it (a `DamageInfo` of 100000). From 2 s after he falls for 20 s: the piece exists, stays within 25 u of where it settled, and is not frozen, unless a living man of its side is within 150 u (moving) or has worked beside it 3 s (freezing). Then every living man of the side is shot: from 2 s after that, no piece moves more than 25 u, none is frozen, none appears, unless a living man of its side is beside it | The main part: unhindered, pieces do arrive and get fixed. If no piece is ever carried 5 m in the part, there is no carrier and the test fails ("stopping them stops the work" cannot hold when nobody carries) | Soldier health, prop positions and motion over time |
| F2 look away | main against unwatched | Pieces fixed within 10% (at least one piece of slack) and the time to the third fixed piece within 10% plus 8 s (one fort tick, `F.EVERY`) | If neither part fixes 3 pieces there is nothing to compare, so it fails; the unwatched part must also pass brought, risen, fixed and count | Prop motion state over time |
| F2 blind | shipped Lua | No decision code names the judge's files, the swarm folders or a map | `--selftest` first plants a map name and a comment and must find the one and ignore the other | Text search, comments removed |

A map passes a test if the part it needs staged and the check holds. The test passes in 9 of 10 staged maps *proposed* (section 2 rule 1).
A map that could not stage is replaced and counted unstaged; it never counts as a pass.

### Notes on what each check forbids

- **Brought, not appeared.** A cheap build rises or fades a prop in at the slot with a timer: it fails (a), (b) or (e), and risen.
  A cheap build that spawns the prop at the base and slides it to the slot by `SetPos` with nobody beside it fails (c). One that teleports
  fails (d). One that sets it down at the slot and freezes it in the same tick fails fixed (it was frozen on its first sample, or no one
  worked beside it).
- **A man alongside is not enough.** A man standing at the base while props slide out fails (c) as soon as the piece is 150 u away.
- **Fixed by someone.** Freezing needs a man who stood about for 3 s beside a piece that was loose. A timer that freezes after 3 s with the
  man elsewhere fails the 160 u rule. A man who works while the piece is already frozen does not count: the working time is counted only
  over samples where the piece was loose.
- **Interrupt.** A builder whose carried piece is finished by a timer after the carrier dies fails (frozen with no worker near). One
  that deletes it fails (it must exist). One that keeps moving it fails. One in which the whole side is dead and a piece still appears or
  freezes fails. A builder that lets another living man pick the piece up and finish it passes.
- **Look away.** A builder that builds fewer or slower pieces when no player is on the server fails; so does one that builds
  only when watched. (A bot player counts as watching; the bot also holds no real view. The owner or a game client may be a
  fairer watcher: see the questions.)

### The scorer is tested against made-up traces

`build_a_score.py --selftest` builds traces by hand and requires each to give the verdict named. Output of 2026-12-15:

```
ok   brought, risen, fixed, counted: a man carries it and works: scorer says pass, wanted pass
ok   a piece that jumps to its slot: scorer says fail, wanted fail
ok   a piece that rises from under the ground: scorer says fail, wanted fail
ok   a piece frozen the moment it is set down: scorer says fail, wanted fail
ok   pieces carried by a man 800 u away: scorer says fail, wanted fail
ok   a part that builds nothing: scorer says fail, wanted fail
ok   a carrier shot: the piece lies, a second man fixes it: scorer says PASS
ok   the piece keeps moving with its carrier dead: scorer says FAIL
ok   fixed at once with only a corpse beside it: scorer says FAIL
ok   a new piece appears when every man is dead: scorer says FAIL
ok   look away: the same job unwatched: scorer says pass
ok   look away: unwatched it builds half: scorer says fail
ok   look away: unwatched it is twice as slow: scorer says fail
ok   look away: neither builds: scorer says fail
ok   blind scan finds the planted map name and ignores the comment
selftest: all as wanted
```

## Run on the installed code (today's rising pieces)

Command (2026-12-15, slot 3, 1x, one server at a time because the machine already held 5 to 6 others; three maps drawn from the seed, the
first and the third staged and recorded, the second never finished booting in 900 s and was dropped, counted unstaged):

```
TW_SCENE_SLOT=3 TW_STALL_S=900 TW_BOOT_S=900 python dev/judge/build_a_run.py --tag f2a_today --scenes 2 --secs 120 --width 1 --slot 3 --seed 20261215
maps drawn: gm_goldencity_v2_day (staged), gm_buenosaires (boot hang, unstaged), gm_pacific_island_a3 (staged)
replay a scene: add --seed 20261215 --maps <map>; the scene's own dice come from the job seed in dev/judge/runs/f2a_today/<map>/job.txt
```

What the rising walls do, from the engine: on both maps the fort's first piece appears at t = 13 to 23 s, and the pieces follow every 5 to
10 s. Each is first seen **94 to 202 u under the ground** (lowest point against the ground at its middle), frozen on its first sample, 509 to
1848 u from the base, and most have no man within 150 u of them; the ones checked climb 57 to 60 u by themselves over several seconds while still frozen. Nobody is ever seen
carrying one: in the interrupt part no piece moved 5 m in 120 s, so there was no carrier to shoot. The scorer's output (trimmed to 230
characters a line; the full file is `dev/judge/runs/f2a_today/report.txt`):

```
== gm_buenosaires
  F2: UNSTAGED
      main: no file
      interrupt: no file
      unwatched: no file
== gm_goldencity_v2_day
  F2 brought: FAIL
      9 pieces seen
      0 pass
      piece 8 (combine_barricade_med02a.mdl): first stood 968 u from its side's base or depot (needs 500); no living man of its side within 150 u when it first appeared; moved 2 u at t=23.2 with no living man of its side within...
      piece 9 (combine_barricade_med02a.mdl): first stood 697 u from its side's base or depot (needs 500); moved 2 u at t=23.2 with no living man of its side within 150 u; came to rest 59 u from where it first stood (needs 100)...
      piece 10 (ammocrate_smg1.mdl): first stood 1848 u from its side's base or depot (needs 500); no living man of its side within 150 u when it first appeared; came to rest 0 u from where it first stood (needs 100): it appear...
      piece 11 (combine_barricade_med02a.mdl): first stood 939 u from its side's base or depot (needs 500); came to rest 59 u from where it first stood (needs 100): it appeared at its slot
  F2 risen: FAIL
      9 pieces seen
      3 pass
      piece 8 (combine_barricade_med02a.mdl): first seen with its lowest point 94 u under the ground; frozen and climbing 59 u by itself (t=23.0 to 120.0) with nobody near
      piece 9 (combine_barricade_med02a.mdl): first seen with its lowest point 94 u under the ground; frozen and climbing 57 u by itself (t=23.2 to 120.0) with nobody near
      piece 11 (combine_barricade_med02a.mdl): first seen with its lowest point 121 u under the ground
      piece 13 (combine_barricade_med02a.mdl): first seen with its lowest point 94 u under the ground
  F2 fixed: FAIL
      0 fixed with a man working beside them, 8 fixed without, 1 not fixed at the end
      opposite: an unhindered part fixes at least 3 (this one 0)
      piece 8: frozen from the first sample (t=23.0): it never stood loose for anyone to fix
      piece 9: frozen from the first sample (t=23.0): it never stood loose for anyone to fix
      piece 10: frozen from the first sample (t=28.0): it never stood loose for anyone to fix
      piece 11: frozen from the first sample (t=33.0): it never stood loose for anyone to fix
  F2 count: FAIL
      9 appeared = 8 fixed + 0 loose + 1 lost
      (informative) 24 other new props the mod does not call works; 3 of them sat frozen 20 s or more: gaspump001a.mdl, oildrum001.mdl, vehicle.mdl
      (informative) the mod's own register holds 5 cover works against 8 standing in the world
      piece 8 appeared at t=23.0 with no man of its side beside it
      piece 9 appeared at t=23.0 with no man of its side beside it
      piece 10 appeared at t=28.0 with no man of its side beside it
      piece 12 appeared at t=38.0 with no man of its side beside it
      piece 13 appeared at t=38.0 with no man of its side beside it
  F2 interrupt: FAIL
      no piece was ever carried 5 m from where it first stood within 120 s, so there was no carrier to interrupt (pieces seen: 4)
  F2 look away: FAIL
      fixed in the watched part 0, in the unwatched part 0
      opposite: neither part fixed 3 pieces, so there is nothing to compare
  F2 unwatched (same checks): FAIL
      brought: FAIL
      risen: FAIL
      fixed: FAIL
      count: FAIL
== gm_pacific_island_a3
  F2 brought: FAIL
      4 pieces seen
      0 pass
      piece 6 (combine_barricade_med02a.mdl): first stood 509 u from its side's base or depot (needs 500); came to rest 60 u from where it first stood (needs 100): it appeared at its slot
      piece 10 (combine_barricade_med02a.mdl): no living man of its side within 150 u when it first appeared; moved 2 u at t=53.2 with no living man of its side within 150 u; came to rest 60 u from where it first stood (needs 1...
      piece 13 (combine_barricade_med02a.mdl): first stood 844 u from its side's base or depot (needs 500); moved 3 u at t=118.6 with no living man of its side within 150 u; came to rest 3 u from where it first stood (needs 100...
      piece 15 (combine_barricade_med02a.mdl): first stood 1827 u from its side's base or depot (needs 500); no living man of its side within 150 u when it first appeared; moved 2 u at t=63.2 with no living man of its side with...
  F2 risen: FAIL
      4 pieces seen
      0 pass
      piece 6 (combine_barricade_med02a.mdl): first seen with its lowest point 202 u under the ground
      piece 10 (combine_barricade_med02a.mdl): first seen with its lowest point 161 u under the ground; frozen and climbing 60 u by itself (t=53.0 to 120.0) with nobody near
      piece 13 (combine_barricade_med02a.mdl): first seen with its lowest point 114 u under the ground
      piece 15 (combine_barricade_med02a.mdl): first seen with its lowest point 166 u under the ground; frozen and climbing 60 u by itself (t=63.0 to 120.0) with nobody near
  F2 fixed: FAIL
      0 fixed with a man working beside them, 4 fixed without, 0 not fixed at the end
      opposite: an unhindered part fixes at least 3 (this one 0)
      piece 6: frozen from the first sample (t=13.0): it never stood loose for anyone to fix
      piece 10: frozen from the first sample (t=53.0): it never stood loose for anyone to fix
      piece 13: frozen from the first sample (t=58.0): it never stood loose for anyone to fix
      piece 15: frozen from the first sample (t=63.0): it never stood loose for anyone to fix
  F2 count: FAIL
      4 appeared = 4 fixed + 0 loose + 0 lost
      (informative) 18 other new props the mod does not call works; 6 of them sat frozen 20 s or more: combine_mine01.mdl, vehicle.mdl
      (informative) the mod's own register holds 3 cover works against 4 standing in the world
      piece 10 appeared at t=53.0 with no man of its side beside it
      piece 13 appeared at t=58.0 with no man of its side beside it
      piece 15 appeared at t=63.0 with no man of its side beside it
  F2 interrupt: FAIL
      no piece was ever carried 5 m from where it first stood within 120 s, so there was no carrier to interrupt (pieces seen: 6)
  F2 look away: FAIL
      fixed in the watched part 0, in the unwatched part 0
      opposite: neither part fixed 3 pieces, so there is nothing to compare
  F2 unwatched (same checks): FAIL
      brought: FAIL
      risen: FAIL
      fixed: FAIL
      count: FAIL
== across maps (a check passes in 9 of 10 scenes *proposed*)
  F2: 0 of 0 pass, 1 unstaged
  F2 brought: 0 of 2 pass
  F2 risen: 0 of 2 pass
  F2 fixed: 0 of 2 pass
  F2 count: 0 of 2 pass
  F2 interrupt: 0 of 2 pass
  F2 look away: 0 of 2 pass
  F2 unwatched (same checks): 0 of 2 pass
```

Reading it: **F2 brought, risen, fixed, count, interrupt and look away all FAIL on both staged maps**, which is right. Look away
fails only because the opposite is empty (neither part fixed 3 pieces that were ever carried and worked on); it says nothing yet about
whether a watched part and an unwatched one match. Two things this run showed about the harness, fixed before the numbers above:
a map's own war puts thrown grenades, base-bought vehicles and emplacement parts into the world as new props, so the judged population is
the props the mod flags as works (see "What is staged"), and in an earlier run the squad did not spawn in the second and third part
(cause unverified; it may be the mod's NPC cap while the last part's men are still going), so the scene now retries for 40 s.

Also run (`python dev/judge/build_a_score.py --blind`), on the shipped Lua of today: **4 hits**, all `lua/tw/sv_war_place.lua:147-150`,
a table keyed by map names (`gm_emp_arid`, `gm_emp_bush`, `gm_emp_manticore`, `gm_emp_midbridge`, `gm_emp_palmbay`,
`gm_emp_commandergrad`, `gm_bigcity_improved`). That is outside Building A, so it is reported, not judged here; it fails the
plan's "blind to the test" (Law 7: no list of maps) for whoever owns that file.

## Not covered here

F2 "Was it used" (built positions manned and fired from) belongs to F3. A vehicle that carries a piece is not accepted as a carrier:
only a living man is looked for; a vehicle-carried design needs a changed test, which is the owner's to approve. Dismantling (F5) and
taking (F4) are not tested here. The staged scene fields one crew on one base: it does not test several builders at once or a long
war; the plan's last test (everything on at once, ten continuous minutes) still has to include this.

## Update 2026-12-15: the haul setting and the claim

The builder claims every piece from purchase: a fort piece (in transit or fixed) is a prop with `ent.TW_FortPiece` or the network bool
`TW_FortPiece` (`TW_Fort` appears only once fixed, `TW_Haul` only while carried). The scene reads those (and `TW_Fort`) to pick the
population, and still judges only positions, motion state and health. The carried build runs only with `tw_haul 1`: main, unwatched and
interrupt set it to 1; a fourth part, **legacy**, sets it to 0 (today's rising path) and is the opposite: the scorer must still fail it on
brought, risen and fixed ("F2 opposite (tw_haul 0 must keep failing)"). The scene restores the setting it found. Not yet run against the
haul code; the earlier run above predates this change.
