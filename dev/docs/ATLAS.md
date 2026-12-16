# The atlas: a history the map never lived

Every map is a place someone built and nobody ever lived in (`dev/VISION.md`). The atlas gives it a past: it reads the
map's real shape, finds the places that matter, writes the war that was fought over them, shows it as a survey sheet with
a timeline, and hands what that war left (commanders, grudges, place names) to the war being fought now.

## Open it

`tw_atlas`, or Map page, "This map's war before you". The sheet plays its years from the arrival; drag the timeline,
scroll, or use the arrow keys; hover a place for its story, newest first (what does not fit is counted: "and N more").
`tw_atlas 0` turns it off at once (the sheet says so, no commander or place name is taken from it); `1` brings it back.

Walking into a place projects its name, how often it was fought over, who holds it and one remembered line into the
world ahead of you (`cl_holo.lua`, never a screen overlay), once in seven minutes a place. It stands where it was
thrown and comes round in front again when left behind. `tw_atlas_banner 0` hides it.

## Pieces

| File | What it does |
| --- | --- |
| `lua/tw/sh_atlas.lua` | Pure. Height grid to places, territories, adjacency; the view and its wire form. |
| `lua/tw/sv_atlas_history.lua` | Pure. Houses, commanders and years: claims, battles, deaths, rebirths, pacts, betrayals, renamings. |
| `lua/tw/sv_atlas.lua` | Engine side: survey, build job, kept file, inheritance, live events, sending. |
| `lua/tw/cl_atlas_draw.lua` | The painter, over a four-call canvas. |
| `lua/tw/cl_atlas.lua` | The screen. |
| `dev/tools/bsp_survey.py` | The survey read straight from a `.bsp`: no game needed. |
| `dev/tools/atlas_preview.lua` | The painter writing an SVG: the screen, without the game. |

## How a map is read

The only input is what can be seen from the sky over a player spawn: a height and a water flag for up to 96 x 96 cells.

- **One cost of walking.** A step costs its length, far more up a face a person cannot climb, and six times more over
  water. A roof is very far away and a lake is a long way round without either being named.
- **Places** are the strongest features of the ground (high, at the foot of something tall, pinched between walls, by
  water, sunk, open), then open ground farthest from all of them, so no corner belongs to nobody.
- **Territory** is the ground nearest each place by that walking cost. Places touch where their territories do.
- **Value** is how often a place lies on the shortest way between two others, plus its size. **Defence** follows its kind.

Names, history and places are seeded from the map's name. The houses are whoever is fighting when the history is first
written (else TW's own three, `A.DefaultHouses`), and are kept in the map's file: every player and every later start of
that server sees the same past. Another server that wrote it with other sides fighting has another past.

## What the history does to the live war

Only a side whose name is one of the history's houses inherits; a faction that was not in it starts with no past.
While the map is still being surveyed an empty side gets no commanders yet (`A.Pending`), so the history's are not
beaten to their seats. The survey starts 6 s after the map loads and runs inside TW's tick budget: 7 s on gm_construct,
26 s on gm_flatgrass with a war booting beside it.

| Inherited | Where the live war reads it |
| --- | --- |
| Officers (name, nature, scars, strength, the chief) | `sv_nemesis.lua` `Roster`; a side nobody has led yet starts with them, one with people keeps its own |
| Grudges, by house name | `sv_nemesis_tactics.lua` `N.Apply`: the chief's heat against a hostile side sets the general's orders |
| The fallen and the story lines | the commanders menu (`sv_nemesis_net.lua`, `cl_nemesis_menu.lua`) |
| Place names | commanders' stories (`sv_nemesis.lua` `PlaceName`), squad leaders' words (`sv_reason.lua`), who killed whom where (`sv_acquaint.lua`) |
| What a place means to a side | a leader's "why" (`sv_reason_words.lua` `W.Past`) |
| Who holds the ground | which side greets a newly arrived player (`sv_arrive.lua` `HolderAt`) |

Ground taken and assaults thrown back are added to the sheet as "now" and kept between sessions
(`data/tw_bases/atlas/<map>.json`: the houses and at most 60 events; the history itself is recomputed). The same thing
told of the same place twice running is kept once.

## Without the game

```
python dev/tools/bsp_survey.py ../../maps/gm_construct.bsp construct.txt
luajit dev/tools/atlas_preview.lua construct.txt gm_construct atlas.svg 9
luajit dev/tools/atlas_e2e.lua construct.txt gm_construct
```

The preview runs the same Lua as the game, and `bsp_survey.py` traces the map the way `Survey()` in `sv_atlas.lua`
does (same coarse pass, same grid). Keep the two in step. **Given the same ground, map name and houses, the offline and
engine histories are identical line for line** (checked 2026-12-14: gm_construct and gm_flatgrass from their `.bsp`
files, gm_grandurbanjungle from the engine's own grid). The houses are the input to watch: a server that wrote its past with other sides fighting needs them handed to the preview (7th argument,
`"Blue:army,Red:army,Combine:combine"`, in the order its kept file lists them). The `.bsp`
survey cannot see static props (their collision shapes are in the model files, not the map), so on a prop-heavy map the
ground itself differs: 234 of 9216 cells on gm_grandurbanjungle, all of them higher in the engine, 103 offline events
against 116.

| Map | Survey and writing, in game (headless, war booting beside it) | Grid, places, events |
| --- | --- | --- |
| gm_construct | 6.6 to 7.0 s | 63x96, 10, 113 |
| gm_flatgrass | 13.9 to 26.4 s | 96x96, 13, 131 (with Blue, Red, Combine) |
| gm_grandurbanjungle | 14.6 to 26.3 s | 96x96, 13, 116 |

## Not done, or not yet seen

- The sheet, the projected place marker and how the history reads have never been seen on a real client.
- The walker's marker has run only against a stand-in engine (`atlas_e2e.lua`); no headless server has a human to walk.
- A faction that was not one of the history's houses when it was first written gets no past.
