# Total Warfare style guide: Half-Life 2, refined

One rule: **if it could not appear in a screenshot of a standalone Half-Life 2 game, it does not ship.** Nothing may feel
like GMod; it feels ported. Reasons and sources: `TOTAL_WARFARE.md` sections 6, 6.1, 6.2. This file is the checklist every
new screen, sound and effect is built and reviewed against. Looks are unverified until the owner sends a real-client
screenshot; headless tests cannot judge them.

## Identity (never touched)
HEV amber (255, 208, 64) and its typeface; Combine cold blue; the lambda; concrete and grit; dispatch voices. Everything else
may be refined.

## Colour meaning (fixed)
| Colour | Means |
| --- | --- |
| Amber (255, 208, 64) | information, the player's own gear |
| White | focus: the thing under the crosshair |
| Red | warning or a real stop |
| Blue, orange | physical roles only (never decoration) |
| Faction colour | identity of a side (sh_factions.lua `Color`), never replaces the meanings above |

## Shape and type
- Every panel, HUD element and menu is a rounded black box with a thin amber outline. No stock Derma widget anywhere.
- Angular brackets and ticks are reserved for marking things **in the world**. Brackets use the oriented bounding box, not a
  screen rectangle.
- Menus use solid colours (fill Color(10, 8, 4), dim segments Color(78, 64, 20)), never translucent boxes.
- Fonts: the client scheme's `HudNumbers` / `HudNumbersGlow` for digits (guard with `pcall(surface.SetFont, name)`), otherwise
  Trebuchet MS. Create every font used: an unknown font throws every frame.
- One HUD size convar scales every element and font together. Accessibility (text size, colour-blind palette, reduced motion,
  subtitles for dispatch) is part of the finish.

## Behaviour
- **Show, don't tell.** A physical thing in the world beats a number; numbers appear for the aimed thing only.
- **Restraint.** The idle view is almost empty. Hold-until-change: only what changed is computed, networked and shown.
- **Nothing is decoration.** Every mark sits at a real coordinate.
- **Motion has a job:** ease-out arrivals, brackets snapping in from a larger box (0.22 s), one soft pulse on the current
  step, a select tick when aim lands on a new target. Nothing moves that has not changed.
- Sound on every state change, from stock sounds.
- The HUD recedes; status is diegetic first (the suit, the Overwatch display, a radio).

## Stock assets only (verified to exist)
Materials: `sprites/physbeam`, `effects/bluelaser1`, `models/wireframe`, `sprites/laserbeam`, `cable/redlaser`.
Sounds: `common/wpn_moveselect`, `common/wpn_select`, `common/wpn_hudoff`, `items/suitchargeok1`, `player/suit_denydevice`.
No fvox files. No downloads: it must look native on every server.

## Ported, not modded
One locked signature set on every surface a player can open: menu, errors, loading, lists, settings. No "[TW]" console tone,
no GMod vocabulary in player-facing text (say squad, sector, dispatch; not entity, addon, convar). Brands in the world are
diegetic and invented (posters, ration tickets, graffiti).

## Rejected, do not repeat
Invented geometry; blurry sprites and soft rings; the stock halo glow (use corner brackets); long fading arms; clutter on
aim; toggles that also switch off active feedback; screen-aligned bounding rectangles; translucent menu boxes.

## Recipes
Oriented-box brackets clipped against the near plane; `render.DrawBeam` width scaled by distance; aim-to-inspect by
screen-space segment test; replace the stock crosshair via `HUDShouldDraw` with a convar to restore it; reuse a ring of
Color objects; clear aim state whenever the plan changes.

## Per-phase audit
Phase 5 checks every screen against: "could this be a screenshot of a standalone Half-Life 2 game?"
