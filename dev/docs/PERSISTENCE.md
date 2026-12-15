# Battlefield persistence

Owner (2026-12-08): "i really want corpses/wrecks to stay but can visually degrade into nothing. i want there to be
obvious damage and etc and an actual effect on the map. without lag".

## One rule

Everything left behind goes down one ladder, and only ever down. A step happens out of view, or as a gradual fade.
Nothing is removed in front of the player. Each rung has a count limit; the oldest steps down first.

| Rung | Body | Wreck | Cost |
| --- | --- | --- | --- |
| 1 fresh | ragdoll falling | burning, turret thrown | physics while it moves |
| 2 settled | frozen ragdoll | charred, its own meshes | frozen ragdoll ~0.075 ms, mostly its shadow (measured) |
| 3 remains | a few static pieces on a stain | stripped, rusted, settled into the ground | static prop ~0.0013 ms (measured, crates) |
| 4 ground | blood stain | burn and debris field | one mesh per texture |
| gone | the mark thins over its last 96 places | same | none |

Starting limits (unmeasured as a set): bodies 20 on rung 2 and 150 on rung 3; wrecks 8 on rung 2 and 24 on rung 3;
ground marks 512.

## Stages

1. Ground marks (cl_scars.lua). Fade before they are dropped; a change rebuilds only its own texture, one a frame.
2. Bodies (cl_drama.lua): rung 3, swapped only while unseen.
3. Wrecks (sv_acf_wreck.lua, sv_acf_wreck_burn.lua, sv_wreck_shape.lua): built (STATE row 862). Fresh wrecks (8),
   then stripped rusting shells (24), then gone; each step only where `TW.HumanSees` says nobody is looking, one
   wreck per 4 s. Hard ceiling 48, where the farthest goes. Rung 4 (a burn field left behind) is not built.
4. More visible damage: larger craters, thrown debris, vehicle ruts. More than 512 marks needs the snapshot to send
   changes only; today it sends every mark each time (sv_memory.lua `PUBLISH_GAP` 2 s).
