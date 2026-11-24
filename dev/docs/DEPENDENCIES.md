# Dependency audit

Every place PB code reaches outside itself, as of commit `757d047` (task 0.7, read-only; no code changed).
Hard dependencies: GMod, ACF-3, and what ACF-3 requires (CFW, Wire). AdvDupe2 is **avoided** (owner decision
2026-11-19; see dev/STATE.md 0.8). This list drives the Phase 2 driver split: every row below becomes a call inside
one driver file (`acf_aio`, `acf_events`, `paste`, `hl2_npc`).

Guard legend: **exists** = checks the function/table exists first; **pcall** = wrapped in `pcall`;
**pump** = covered only by the unit pump's `pcall` (`sv_unit.lua:796`; 5 errors kill the unit);
**none** = no protection at that line. "If missing" is what happens today, read from the code.

## ACF-3: All-In-One controller (`acf_controller`) methods and fields

| Where | What is called | Guard | If missing or renamed |
| --- | --- | --- | --- |
| `sv_unit.lua:98-99` | `T.KeyStates`, `T.ActionStates` tables written | pump | units cannot steer or fire; errors then death after 5 |
| `sv_unit.lua:102` | `Ctrl:AnalyzeCams()` | pump | activation errors |
| `sv_unit.lua:104-108` | `Turret/Engine/Gearbox:TriggerInput("Active"/"Gear")` over `T.Turrets/Engines/Gearbox*` | pump (IsValid per part) | unit never activates |
| `sv_unit.lua:458` | `Ctrl:LaseTarget(T)` | pump | error each tick |
| `sv_unit.lua:562-573` | `ProcessTurrets`, `ProcessGuns`, `ProcessGuidance` (guarded by `IsValid(T.GuidanceComputer)`), `ProcessDrivetrain`, `ProcessDrivetrainLowFreq` | pump | all units die after 5 errors, then production re-spawns them: **churn risk** (Phase 6 breaker) |
| `sv_unit.lua:624, 627` | `Ctrl:RegroupWeapons()`, `Ctrl:AnalyzeCams()` | pump | same |
| `sv_unit.lua:747-749` | deactivate: `TriggerInput("Active", false)`; `pcall(Ctrl.ProcessGuns)` | partly pcall | leftover fire timers if it fails |

## ACF-3: hooks, globals, entity flags, class names

| Where | What | Guard | If missing or renamed |
| --- | --- | --- | --- |
| `sv_factions.lua:223-245` | wraps `ACF_PreFireWeapon` id `ACF_CheckPlayerContraptionLethals`, as patch-registry entry `acf_lethal` (re-verified every 15 s by `PB_PatchWatch`, restored on ShutDown, off with `pb_compat_patches 0`) | exists (`Tbl and Tbl[id]`); the wrapper body has **none** | not found: no wrap, ACF blocks all PB fire (fails safe: no shooting). Wrapper error would break ACF's own hook chain: needs a pcall in Phase 2 |
| `sv_unit_health.lua:122` | `ACF_OnDamageEntity` `PB_Attribution`: names the hitter (`LastBy`: PB vehicle, squad, or player by `PB.DamageCredit`) and provokes | none | no toll, kill credit, aggro or unseen-hit reaction from ACF hits |
| `sv_infantry_targets.lua:103`, `sv_resupply.lua:173`, `sv_factions.lua:268` | `ACF_OnDamageEntity`: AT damage score, depot pause, soldier damage scaling mark | none | AT squads unscored; depots repair under fire; ACF hits on soldiers unscaled |
| `sv_factions.lua:250` | `ACF_PreDamageEntity` (safe zones) | none | safe zones stop working |
| `pb_base/shared.lua:10`, `pb_zone/shared.lua:10` | `ENT.ACF_InvisibleToBallistics = true` | n/a (a flag ACF reads) | shells hit the HQ (harmless) |
| `sv_unit.lua:384` | `ACF.Gravity` | exists + default 600 | uses 600 |
| `sv_vehicles.lua:318-320` | `ACF.Contraption.CostSystem.CalcCostsFromContraption` | exists + pcall | price estimated without ACF cost |
| `sv_net.lua:46` | `ACF ~= nil` (reported to the menu) | exists | menu shows ACF missing |
| `sv_unit.lua:151` | classes `acf_ammo`, `acf_crew`, `acf_engine`, `acf_fueltank` via `Con.entsbyclass` | exists (`ByClass`) | no key parts tracked |
| `sv_vehicles.lua:142, 169, 266` | classes `acf_baseplate`, `acf_controller` | exists (class compare) | dupe rejected "no AIO controller" |
| `sv_vehicles.lua:316` | `Con.entsbyclass.acf_crew` | exists | crew count 0 |
| `sv_packs.lua` (whole file) | reads `data_static/acf_public_dupes/*/pack.txt` with the `GAME` path | exists (file.Exists) | empty library |

## Contraption Framework (CFW)

CFW is its own Workshop addon (3154971187, source github.com/ACF-Team/CFW; Steam updates it). ACF-3 only ships an ACF
extension for it (`lua/cfw/extensions/acf_extensions_sv.lua`) and registers its proxies (`acf_turret` -> rotator).
PB reads three contraption fields: `ents`, `entsbyclass` (acf_ammo, acf_crew, acf_engine, acf_fueltank,
acf_controller) and ACF's `ACF_AllCrewKilled`. Checked against CFW main 93f524d (2026-11-19: transform proxies,
parenting tracking, families): a transform proxy (a turret's rotator) is no longer in any contraption and GetParent
resolves through it, which PB does not depend on (it never reads rotators; ghost travel moves only parentless parts).
The fields PB reads are pinned in the engine by `lua/tests/pb/cfw_contract.lua` (GLuaTest, `python dev/tools/gluatest_ds.py`):
a CFW update that changes them fails there instead of silently, since every PB read is guarded.

| Where (function) | What | Guard | If missing |
| --- | --- | --- | --- |
| `sv_factions.lua` fire check | `Ent:CFW_GetContraption()`, `Con.ACF_AllCrewKilled` | exists | returns false: fire blocked |
| `sv_unit_spawn.lua` `Unit:RefreshParts`, `sv_unit.lua` `Unit:Slow` | `self.Ctrl:CFW_GetContraption()`, `Con.entsbyclass`, `Con.ACF_AllCrewKilled` | pump | errors, unit dies |
| `sv_unit.lua` line-of-sight filter | `Hit:CFW_GetContraption()` | exists | filter skipped |
| `sv_vehicles.lua` vehicle profile | `Ctrl:CFW_GetContraption()`, `Con.ents` | exists | profile without contraption data |
| `sv_intel.lua`, `sv_infantry_targets.lua`, `sv_insert.lua`, `sv_live.lua` | `CFW_GetContraption()`, `CFW.Contraptions`, `Con.ents` | exists / pcall | target or seat skipped |

## Advanced Duplicator 2 (fallback paste only)

PB reads dupe files with its own codec (`PB.Codec.Decode`, `sv_dupecodec.lua`) and pastes with its own incremental
paster (`sv_paste.lua`); neither needs AdvDupe2 or a player. AdvDupe2's player-less paste is an opt-in fallback only
(`V.AllowAD2Fallback`, off by default; tools and tests) and the forced `ad2` mode of admin test spawns.

| Where | What | Guard | If missing |
| --- | --- | --- | --- |
| `sv_vehicles.lua` `V.Decode` | `PB.Codec.Decode(Raw)`, then shape check (an `acf_controller` must exist) | nil + message | dupe rejected with a message |
| `sv_vehicles.lua` `V.Spawn` mode `ad2`, and the fallback when `V.AllowAD2Fallback` | `AdvDupe2.duplicator.Paste` presence, then `pcall(AdvDupe2.duplicator.Paste, nil, ...)` player-less | exists + pcall | "Advanced Duplicator 2 is not installed": only that path is lost; PB's own paste still spawns |
| `sv_net.lua` (menu snapshot) | `HasAD2 = AdvDupe2 ~= nil` | exists | the Systems page shows AdvDupe2 as optional when absent (only pb_enlist needs it; PB pastes vehicles itself) |

## GMod duplicator (engine library, always present)

| Where | What | Guard | If missing |
| --- | --- | --- | --- |
| `pb_base/init.lua:106, 109` | `duplicator.StoreEntityModifier`, `RegisterEntityModifier("PB_BaseConfig")` | none (core GMod) | base config lost on dupe copy |

## HL2 NPC classes

| Where | What | Guard | If missing |
| --- | --- | --- | --- |
| `sv_infantry.lua:21-23` | class names `npc_combine_s`, `npc_citizen`, `npc_metropolice`, weapon names | `ents.Create` result checked at `sv_infantry.lua:99-100`; squad tick has `pcall` (`:269`) | squad not spawned |
| `sv_infantry.lua` (relationships) | `NPC:AddEntityRelationship` etc. | pcall via squad tick | squad stops thinking |

## Wiremod

No direct calls (`WireLib` has no hits). Reached only through ACF.

## Findings that feed later phases

1. Every ACF controller call is guarded only by the unit pump; nothing checks that a method exists. A single ACF
   rename kills every unit and production keeps replacing them (needs the circuit breaker, Phase 6).
2. The wrapped `ACF_PreFireWeapon` function and the three damage hooks run unprotected inside ACF's hook chain.
3. Paste mutates `Player` metatable functions and a global hook; both belong in the paste driver and disappear
   once PB spawns entities itself without a player.
4. CFW calls at `sv_unit.lua:148` and `:592` lack existence checks, while the same call elsewhere has them.

## Required component: ACF SWEPs (owner decision 2026-11-19)

ACF-3-SWEPs (github.com/ACF-Team/ACF-3-SWEPs; Workshop copy also seen as item 2923573966) supplies the infantry
anti-armour weapons (`weapon_acf_bazooka`, `weapon_acf3r_smaw`, `weapon_acf_fim92`, `weapon_acf_panzerschreck`, rifles, MGs...).
- Detection: `PB.Infantry.HasSweps()` (`weapons.Get("weapon_acf_bazooka")`); shown in the menu snapshot (`HasSweps`) and
  as a console warning at map start when missing.
- Fallback when missing (safe by design): infantry keep HL2 weapons and cannot hurt armour; nothing errors.
- The pack's weapons are not NPC-aware (no `NPCShoot_Primary`): PB must drive them (give the weapon, call the attack
  from the unit brain). Feasibility is measured by the `--swep-bench` probe job; results in dev/docs/SWEPS.md.
- Custom NPC SWEPs with guided munitions (anti-armour, anti-air) are planned as a separate small addon, also required.
- Test clones load it from `gmodds/addons_stage/acf3_sweps` (newest upstream, 3f90fc5 2026-10-25).

## GLuaTest (development only, never required)

`lua/tests/pb` and `lua/gluatest/extensions/pb.lua` are a GLuaTest suite (github.com/CFC-Servers/GLuaTest) for PB's
engine-facing contracts; `python dev/tools/gluatest_ds.py` runs it on a swarm clone. Both folders are excluded from the
Workshop package: GLuaTest runs every suite it finds at map start (`gluatest_server_enable 1` by default), and PB's
spawns bases and props. Newer GLuaTest versions send a usage ping unless `gluatest_http_hello 0`.
