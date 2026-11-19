# Dependency audit

Every place PB code reaches outside itself, as of commit `757d047` (task 0.7, read-only; no code changed).
Hard dependencies: GMod, ACF-3, and what ACF-3 requires (CFW, Wire). AdvDupe2 is **avoided** (owner decision
2026-11-19; see STATE.md 0.8). This list drives the Phase 2 driver split: every row below becomes a call inside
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
| `sv_factions.lua:155-177` | wraps `ACF_PreFireWeapon` id `ACF_CheckPlayerContraptionLethals`, re-checked every 15 s (`PB_WrapLethalWatch`) | exists (`Tbl and Tbl[id]`); the wrapper body has **none** | not found: no wrap, ACF blocks all PB fire (fails safe: no shooting). Wrapper error would break ACF's own hook chain: needs a pcall in Phase 2 |
| `sv_factions.lua:112` | `ACF_OnDamageEntity` (aggro) | none | no aggro tracking |
| `sv_unit.lua:720` | `ACF_OnDamageEntity` (attribution) | none | no kill credit |
| `sv_factions.lua:182` | `ACF_PreDamageEntity` (safe zones) | none | safe zones stop working |
| `pb_base/shared.lua:10`, `pb_zone/shared.lua:10` | `ENT.ACF_InvisibleToBallistics = true` | n/a (a flag ACF reads) | shells hit the HQ (harmless) |
| `sv_unit.lua:384` | `ACF.Gravity` | exists + default 600 | uses 600 |
| `sv_vehicles.lua:318-320` | `ACF.Contraption.CostSystem.CalcCostsFromContraption` | exists + pcall | price estimated without ACF cost |
| `sv_net.lua:46` | `ACF ~= nil` (reported to the menu) | exists | menu shows ACF missing |
| `sv_unit.lua:151` | classes `acf_ammo`, `acf_crew`, `acf_engine`, `acf_fueltank` via `Con.entsbyclass` | exists (`ByClass`) | no key parts tracked |
| `sv_vehicles.lua:142, 169, 266` | classes `acf_baseplate`, `acf_controller` | exists (class compare) | dupe rejected "no AIO controller" |
| `sv_vehicles.lua:316` | `Con.entsbyclass.acf_crew` | exists | crew count 0 |
| `sv_packs.lua` (whole file) | reads `data_static/acf_public_dupes/*/pack.txt` with the `GAME` path | exists (file.Exists) | empty library |

## Contraption Framework (CFW)

| Where | What | Guard | If missing |
| --- | --- | --- | --- |
| `sv_factions.lua:165` | `Ent:CFW_GetContraption()` | exists | returns false: fire blocked |
| `sv_unit.lua:148` | `self.Ctrl:CFW_GetContraption()` | pump | errors, unit dies |
| `sv_unit.lua:311` | `Hit:CFW_GetContraption()` (line-of-sight filter) | exists | filter skipped |
| `sv_unit.lua:592-593` | `Ctrl:CFW_GetContraption()`, `Con.ACF_AllCrewKilled` | pump | errors, unit dies |
| `sv_vehicles.lua:294` | `Ctrl:CFW_GetContraption()` | exists | profile without contraption data |

## Advanced Duplicator 2 (to be replaced by PB's own paste driver, task 0.8 then Phase 2)

| Where | What | Guard | If missing |
| --- | --- | --- | --- |
| `sv_vehicles.lua:155` | `AdvDupe2.Decode`, `AdvDupe2.duplicator.Paste` presence | exists | "Advanced Duplicator 2 is not installed": vehicles cannot spawn |
| `sv_vehicles.lua:162, 165` | `pcall(AdvDupe2.Decode, Raw)`, then shape check | pcall + checks | dupe rejected with a message |
| `sv_vehicles.lua:181-219` | `PickOwner` needs a real player (bots count); `PlayerCheckLimit` hook; `Meta.AddCleanup/AddCount` swapped for no-ops and restored; `Ply.AdvDupe2` table created | pcall around Paste; restore runs after it | **no player online: nothing spawns (run t01/t05 defect)**; mutation of player metatable is a global side effect (rule: leave nothing changed) |
| `sv_vehicles.lua:213, 215` | `Ply.AdvDupe2 = ...`; `pcall(AdvDupe2.duplicator.Paste, ...)` | pcall | paste fails, vehicle skipped |
| `sv_net.lua:46` | `AdvDupe2 ~= nil` | exists | menu shows AD2 missing |
| `sv_vehicles.lua:3`, `sv_persist.lua:4` | comments mentioning AD2 | n/a | n/a |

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
  from the unit brain). Feasibility is measured by the `--swep-bench` probe job; results in docs/SWEPS.md.
- Custom NPC SWEPs with guided munitions (anti-armour, anti-air) are planned as a separate small addon, also required.
- Test clones load it from `gmodds/addons_stage/acf3_sweps` (newest upstream, 3f90fc5 2026-10-25).
