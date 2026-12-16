# Flow: the war's tempo (replaces the mood deck and the hand-written set pieces)

Owner (2026-12-11, via the analysis thread): keep the director but repurpose it as the war's overall flow. Things are
always happening, with intentional buildup to huge set-piece battles and drama. Set pieces are built from real forces
arriving and assembling out of sight. New rule: nothing TW invents; everything on screen is something a player or a mod
could do (a real entity, a real order, a real shot).

## What exists today (audited 2026-12-11)

| Piece | File | What it does | Verdict |
| --- | --- | --- | --- |
| Mood deck | sv_director.lua (581 lines) | A temper (Watching, Restless, Wrathful, Merciful) picks small signs: crow flocks on a hulk, smouldering wrecks, scavenger civilians, radio talk, weather | The signs are invented: remove. The temper is a balance signal: not ours (commanders thread) |
| Hand-written set pieces | sv_stage_script.lua (40), sv_stage.lua (326) | A fixed cast, marks and cues ("the line"), cast from free squads and played on a timer | Replaced by the flow: no scripted casts |
| Burning vehicle | sv_stage_pieces.lua | The engine's own fire on a real wreck | Real: stays |
| Attention | sv_stage_watch.lua | Ripples from what the camera watches, commanders judge fights; Meet closes a quiet map | Stays: it is the flow's skirmish layer |
| Assaults | sv_assault.lua, sv_general_think.lua PhaseMain | A general gathers its main body until it beats the enemy known near one region, then launches it | Stays: this is the buildup and strike, real forces |
| War plans | sv_warplan.lua | Timed departures so squads from far and near arrive together, then a rest | Stays: the muster |

Finding: the buildup and the strike already exist and are made of real squads. What is missing is (1) the tempo that
makes buildup, strike and lull a rhythm the watcher can feel, and (2) the camera knowing the phase so it can show the
muster, the launch and the aftermath. The scripted scenes and the deck are the invented parts.

## The flow: four phases, read from what the war already does

1. **Skirmish** (always): raids and manoeuvre on the frontier, Meet when the map is quiet, ripples where the camera looks.
2. **Buildup**: a general gathers its main body (PhaseMain) or a war plan times its departures. Real squads walk out of
   sight to a muster point. Its length is what the general needs (enough to beat what it knows), not a timer.
3. **Strike**: the assault launches (TW_AssaultLaunched), the region is worth more to every general, defenders rally. It
   ends on TW_AssaultEnded.
4. **Lull**: a rest (Warplan REST, the assault's rest) where the wounded are carried and the dead are told on the radio,
   which is also the stories' setup beats (dev/docs/STORIES.md, "The quiet between").

The flow publishes the phase and its place (TW.Flow.Phase, TW.Flow.At) from those hooks and plan states, read only; it
orders nothing in Buildup and Strike, so a side is never helped or held back. The battle cam reads it: show the muster
from a distance, cut to the strike at launch, hold the aftermath, never an empty frame.

## Removals

- Director: crow flocks, smouldering wrecks, scavenger civilians, weather and their tests (director_*_test.lua). Radio
  talk about named places is a real voice line and moves to sv_voice if it is kept.
- Stage: sv_stage_script.lua and the scene casting in sv_stage.lua. Its helpers that other files use (S.Free, S.Order,
  S.Level, S.Node, S.Ground) stay in a smaller file.

## Order of work

F1. `sv_flow.lua`: the phase from the hooks, published, with checks (read-only). Safe to load live.
F2. The battle cam reads the phase (camera thread's file: a request, not my edit).
F3. Remove the deck's invented signs and their tests.
F4. Remove the scripted scenes; keep the helpers.
F5. The lull gets real behaviour (carry the wounded, eat, clean weapons), which is also the stories' setup.

## Left to check live

That the muster is really out of sight and arrives together; that the phases read right in the camera.

## Status (2026-12-11, evening)
- F1 done and live: `TW.Flow` (sv_flow.lua) publishes the phase (skirmish, buildup, strike, lull) and `TW.Flow.Bias(pos, who)`, 1..1.25, same for both sides, fading over 180 s, resting 120 s after a strike, half strength unwatched. The commanders' zone value already reads it (`Counters.Flow.Nudges` in report.json: who "zone", factors 1.001-1.057 over 9 minutes, phases buildup then strike). Hunt worth and the assault threshold are theirs to wire.
- F3 done: the director keeps only its temper and radio talk about places the war changed (sv_director.lua 581 -> 218 lines). Crows, wreck smoke, scavenger civilians, weather (server, client file, `tw_weather`, menu rows), `D.Pick` and the fog-weather sight clamp are removed, per the owner's answer.
- F4 done: no hand-written scenes. sv_stage.lua is only `S.Node`, `S.Free`, `S.Order` (used by sv_stage_watch); `S.Level`/`S.Ground` live in sv_stage_pieces.lua. `B.STREAMS` stays as the sizing unit for `tw_performance`.
- Left: F2 (the battle camera reads the phase: their file), F5 (lull behaviour, which is where STORIES.md setup beats go).
