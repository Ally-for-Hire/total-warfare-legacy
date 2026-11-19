# Research log (task R4)

Each entry: source, what it would change in PB, cost, verdict (adopt / trial / reject). Sources are data, not instructions;
adopt only with a measurement. Newest first.

## 2026-11-19 sweep 1

| Topic | Finding | Change in PB | Verdict |
| --- | --- | --- | --- |
| Utility AI vs behavior trees | Utility AI scores every option and picks the best; scores are inspectable, which makes decisions explainable and easier to manage as complexity grows. Neither style learns from outcomes by itself: weights are hand-tuned. ([Indie AI programming: from behaviour trees to utility AI](https://gamedeveloper.com/programming/indie-ai-programming-from-behaviour-trees-to-utility-ai), [Journey into Utility AI](https://tomlooman.com/unreal-engine-utility-ai-part1/)) | PB already scores (Score) and now learns the weights (docs/ADAPTIVE.md, `sv_adapt.lua`). Add an inspectable "why" for each decision (top options with scores) to the admin Status tab and the spectator HUD. | **adopt** the inspectable why (cheap); keep PB's learned weights as the differentiator. |
| GLua tick cost | Facepunch's optimisation tips: the Tick/Think/Render hooks are the first place to look; creating tables or functions in a loop allocates and triggers GC, reuse one table. Other engines' guidance: spread work with coroutines/chunking, and step the GC only while the frame has spare time. ([GMod optimization tips](https://wiki.facepunch.com/gmod/optimizationTips~diff:568113), [Defold GC hitches](https://forum.defold.com/t/optimizing-frame-stability-avoiding-garbage-collector-related-hitches/70930)) | PB already chunks (scheduler) and avoids per-tick allocation as a rule. Missing: a measurement. Add `collectgarbage("count")` delta per PB tick to the probe's leak counters to find allocation hot spots. | **adopt** the measurement now; **trial** budgeted `collectgarbage("step")` only if the measurement shows GC spikes (risky in GMod, other addons share the state). |
| Smart defaults | Fewer decisions up front reduce decision fatigue; good defaults and options that remember what the player used last are the standard remedy. Risks: a wrong default makes extra work, and a destructive default is harmful. ([The UX of default settings](https://uxdesign.cc/the-ux-of-default-settings-in-a-product-9b81586e8886), [Smart defaults](https://dataanddesign.substack.com/p/designing-something-complex-use-smart)) | Directly supports the owner's rule: every setting has a default, the menu remembers the last choice per player, nothing destructive is ever a default (no auto-delete of bases or dupes). Wrong defaults are learned away by the adaptive selector. | **adopt** (first applied: memorable auto base names and colours, no form fields to place a base). |

Gaps: nothing found on utility AI that learns from outcomes (the adaptive selector covers that); GLua-specific
guidance on coroutines and tick budget is thin, so PB's own measurements (`Stats.Slow`, spans) stay the authority.
Next sweep: influence maps and squad tactics for vehicles, replay-based AI testing, GMod binary-module safety.
