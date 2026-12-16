# vehsolve: vehicle designs solved from what is inside them

Offline tool, not loaded by the game. A rewrite of `dev/tools/vehgen` (which drew one fixed turret and hull and only
changed their numbers).

## Order of work in the solver

0. **Ammunition mix** (required, not yet built): job and doctrine give a mix (APFSDS/AP, HEAT, HE ...) in real ACF crates
   switched by the gun's Round Select input; crates and ready rounds are contents the solver must find room for.
1. **Problem**: a country (money, people, what a crew is worth, enemy) and a job give requirements and priorities.
2. **Contents**: everything that must be inside has a real size: breech and its swing, recoil, each person, rounds,
   loading machine. An **arrangement** is one way of placing them. Side view first (along and up), then across.
3. **Armour**: the skin is solved around the contents. Each face's thickness follows from the angle a shot can arrive
   from (the protected arc), so cheek angle, slope and side thickness are results. The lightest skin wins.
4. **Choice**: every arrangement and means of armour is solved and scored by the designer's priorities. The winner and
   the runner-up are reported.
5. **Composition** (compose.lua): armoured core, thin rear box sharing the roof line, hump and mantlet for the gun, then
   hatches, sights, smoke and stowage on solved faces. check.lua fails any part not joined to the core.
6. **Mantlet** (mantlet.lua, owner: "a major design concern"): rectangular from the front, at least 1.5 times the gun
   body's width (asserted), in a recess in the face. Side profile is chosen among real ones: flat slab, block with
   clearance chamfers (corners that would strike hull roof or roof sights), long wedge, cast drum with a chin. `above`
   (how much shooting comes from higher up) is what pays for a sloped or round top; that weight is Claude's judgement.
   Not yet counted in the turret's choice of layout and armour.
7. Next: hull and running gear on the same core.

Owner rules for shape: every bevel is there for a purpose, and angles have a cost (square cheapest, none free).
armour.lua `Price` charges each plate and each joint by length and by how far from square; `Simplify` removes any front
face that costs more to make than the weight it saves. No cosmetic chamfers, no low bumps, and a part behind another
continues its lines or is not there. The threat arc (where it gets shot from) is what brings cheeks and leaning sides.
From above, length is never less than width (compose.lua carries the sides back; solve.lua asserts it).

Drawings are slices of the solved solid. Nothing is placed except on a solved face, so nothing can float.

Variety comes from the brief, never from a name: `builds` (the armour method a factory has, which fixes the angles it makes:
cast, welded, angled array, flat modules, shallow wedge; armour.lua), and kit.lua's choices from needs (add-on armour for the
expected shot, rail, rivers, endurance, escorting infantry, lasers, roof gun). Today each of the six briefs lists one method.
`draw.py <json> <png> board` draws all of them on one sheet.

Whole vehicles (briefs.lua): the mount (turret solved as above, remote station, or truck) sits on a hull (hull.lua) laid out
from what it carries: troops or a never-lose-a-crew brief put the engine in front and a door behind. Load sets track width
and wheel count (gear.lua), `roads` gives tyres, truck.lua is the unarmoured frame vehicle. Hull weights and the glacis
choice are rough estimates.

Owner rule 2026-12-08: "everything should affect as many things as it can." A requirement is never one part's business:
needs.lua turns it into shared pressures, size.lua solves weight, power, engine, fuel, length, track and width together,
deck.lua shows the choices outside. Gate: `luajit dev/tools/vehsolve/ripple.lua` changes one requirement at a time and
counts what moved (1.6 facts per requirement before coupling, 7.9 after). A new requirement is added there and must move
several things. Weak today: rail and low money.

Shapes cut each other (owner: "too many hard simple shapes"): shell.lua intersects side, section and plan outlines; the
side lean is shared with the turret; a tall engine raises the deck and the turret rear lifts to clear it; skirts, fenders
and wheel arches follow the track or tyre.

Layered armour (layers.lua; owner: a 99A or T-90 is a small turret with the protection stacked outside): a small base
shell takes composite blocks, reactive tiles on faces and roof, and side blocks following its lean.

Proportions and lines (owner: stubby, "lots of straight up lines", prototype look): low hulls with a falling front deck,
turret length at least 1.22 widths, roofs that run down to nose and tail, bustle sides folded under, leaning sides.

Run: `luajit dev/tools/vehsolve/solve.lua <out.json>` then `python dev/tools/vehsolve/draw.py <out.json> <out.png>`.
