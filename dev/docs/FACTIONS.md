# Factions, unit types and research: a war you can read by watching

Owner request (2026-11-24), in their words: "like the video game squad ... different vehicle types, and doctrines, and
explicitly different ways they are played, with different looking vehicles ... somewhat decorated", "very obvious to the
players without directly telling them. i want them to be able to infer the doctrines of the sides by watching them and
seeing their vehicles", "tie it into a research tree so vehicles get better over time. they start as pretty bad and
pretty inefficient, and get better. like in starcraft where you build your army's size strength AND unit types, as well
as speed of production", "i want to see this and find ideas for my own vehicle based on performance", "all combined with
dynamic infantry combat ... squad combat, starcraft buildup".

Design pass, not started. Proposed as BF16 (with dev/docs/ARSENAL.md, which is its vehicle-design layer). It belongs
inside the living war (BF0): research and production are things a side builds. Nothing here was run in the game.

## Three layers (Squad's split)

| Layer | Decides | Data |
| --- | --- | --- |
| **Faction** | identity and look: name, palette, camo, insignia, detail kit, which unit types it may field | `Factions[id]` |
| **Unit type** | how it fights: class quotas and price factors, general doctrine, vehicle taste, design bounds, research bias, squad kinds | `UnitTypes[id]` |
| **Vehicle class** | one vehicle's job and behaviour | existing roles plus new ones below |

A side = one faction + one unit type, drawn at war start so the two sides differ in both (as `PickDoctrine` already
skips doctrines in use). The existing `Gen.Doctrines` become a field of the unit type, not a separate draw.

Unit types (first set; each is a real trade, as in Squad):

| Unit type | Fields | Gives up | General doctrine | Research bias |
| --- | --- | --- | --- | --- |
| Armored | few MBTs, logistics | variety, numbers, infantry | standard, mass before assault | Armour, Firepower |
| Mechanized | APC and IFV with mounted squads | speed | prober | Infantry, Armour |
| Motorized | many trucks, technicals, light vehicles | protection | raider | Industry, Mobility |
| Support | SPG, mortars, AA, forts, mines | assault power | holds, strikes | Support, Industry |
| Light infantry | squads with AT, few cheap vehicles | armour | hunter (ambush) | Infantry |
| Combined arms | some of everything | any strength | standard | even |

Vehicle classes: MBT, LT, IFV, SPG, AA, Transport exist (README "Vehicles and types"). New: **Logistics** (carries
supply, builds and feeds forward posts: the physical carrier BF0 needs), **APC** (delivers a squad under armour, then
supports from behind it), **Technical** (cheap, fast, open gun; raids, scouts, flees armour). Each new class is a role
entry with its own Score weights and tool set (dev/docs/BRAIN.md), not an `if kind ==` branch.

## Readable without being told

Rule: **every doctrine parameter must have a tell a watcher can see or hear in the world.** A parameter with no tell is
either given one or removed. The HUD and chat never name the doctrine during a round.

| What differs | The tell |
| --- | --- |
| Class quotas | what drives past: columns of trucks and technicals, or three tanks and a fuel truck |
| Design genes (ARSENAL.md) | silhouette: thick glacis, side skirts, ERA tiles, bustle boxes, bare thin flanks |
| Ammo mix | what hits you: tracer colour and sound of darts against HEAT flashes |
| General doctrine | where and how they come: raids on empty zones, slow massed pushes, ambushes on roads |
| Research state | new classes appear; liveries go from primer to full camo; buildings rise at the base |
| Unit type | insignia shape on every hull (one symbol per unit type, per faction style) |
| Veterans (BF11) | kill rings on the barrel, a name on the turret |

Owner decision (2026-11-24): the doctrine and unit-type labels are available "only for explicit debug". `sv_commander.lua`
tells players each general's doctrine today (`DoctrineText`, checked by doctrine_test): that line moves behind the debug
tools (`pb_debug`, superadmin "PB Debug") and the end-of-round debrief. PLAN.md "Legibility for players" still holds: the
plan stays visible in the world; only the label is withheld.

## Research: a side starts bad and builds up (StarCraft's three axes)

A side grows in **size** (army cap, squads), **strength** (designs, ammo, crew skill) and **reach** (classes unlocked,
production speed). Research is the one system that moves all three. It adds no new mechanism: a node is an Order the
general buys with supply and time (Score through `PB.Adapt`, context = unit type), and its effect is a bound on
something that already exists.

| Branch | Tier 0 (start) | Tier 1 | Tier 2 | Tier 3 | Bounds what |
| --- | --- | --- | --- | --- | --- |
| Industry | slow builds, small cap | faster builds | larger cap, second production line | forward production | `pb_spawn_interval`, slots (sv_quota), income |
| Armour | RHA only, same thickness all round | facing genes open | NERA, liners | DU, ERA | genome ranges (ARSENAL.md) |
| Firepower | plain AP, HE | HEAT | APFSDS | guided missiles, heavier classes | ammo gene, roster |
| Mobility | Transport, Technical | LT, APC | IFV | MBT with escorts | roster (class unlocks) |
| Crew | Recruit | Regular | Veteran | Ace | the existing difficulty tier per base |
| Infantry | rifle squads | AT soldier, smoke | mounted infantry, engineers | guided AT, AA | squad kinds (sv_infantry) |
| Support | none | mortars, mines | SPG barrage, forts | AA, counter-battery | sv_strike, sv_fort |

- **Starting bad is real, not cosmetic.** Tier 0 designs are a chassis with its armour flattened to uniform RHA and
  basic ammo: heavy for their protection, so cost-inefficient. Research does not add free stats; it opens better
  choices, and the arsenal's evolution (ARSENAL.md stage 2) finds them. A late design is better because it was
  designed with more options and more evidence.
- **Order is the doctrine.** The unit type biases which branch is bought first (prior); what the enemy fields moves it
  (the threat table, PLAN.md "A counter for everything"): seeing ERA pushes Firepower toward darts.
- **Physical (owner rule 2026-11-23).** Each branch is a building at the base (BF0). Research runs while it stands and
  is staffed; a raid that wrecks it pauses the branch. Players can scout an enemy base and read its tech from its
  buildings.
- **Pace.** Tier 3 in about one long round; the campaign (BF7) carries a share over, so a war has an arc across maps.
- **Stable wars.** Tier 0 on both sides is symmetric, so early fights are even; a side that falls behind gets the
  existing comeback rules, not hidden bonuses.

## Looks: livery, applied in the same transform as the design genes

Run at decode time on the design's copy of the dupe (ARSENAL.md A7), so it costs nothing per tick.

1. **Paint.** Colour modifier per plate from the faction palette: base, darker lower hull and running gear, accent on
   turret roof. Research tier sets the finish: primer and bare steel at tier 0, single colour at 1, camo at 2+.
2. **Camo.** A material on large flat plates; textures ship in `materials/pb/`. Unverified: which material and colour
   modifiers `primitive_shape` and `sent_prop2mesh` keep through PB's paster. Read the entity code first.
3. **Markings.** Insignia (unit-type symbol), hull numbers, kill rings, drawn **client-side** at anchor points the
   transform finds from plate facings (turret sides, glacis, rear). No entities, nothing for ACF to hit, culled by the
   existing render LOD (sv_unit_render). Anchors are sent once per design.
4. **Fittings (owner 2026-11-24: "all components the tank would realistically have (like squad)"; "p2m stops
   nothin").** Not a few props: the full outfit a real vehicle of that class carries, as one `sent_prop2mesh` per vehicle
   (no ACF cost entry; stops no shells by the owner's word, so it is never armour). Placed at anchors the transform finds
   (roof, glacis, fenders, bustle, engine deck, rear plate, barrel), chosen per class and faction with a seeded random:
   - **Gun:** barrel sleeve, bore evacuator, muzzle reference, mantlet cover, coaxial MG port.
   - **Sights and sensors:** gunner's sight housing, commander's independent sight, periscope ring, wind sensor, laser
     warning heads, driver's vision blocks.
   - **Turret roof:** hatches with rims, commander's and loader's MG on mounts, smoke launcher banks, antennas with
     bases, bustle rack with packs and tarps, ammo boxes.
   - **Hull:** headlights with guards, tail lights, tow hooks and cable, tool rack (shovel, pick, bar), fenders and
     mudflaps, stowage bins, jerrycans, spare track links and road wheel, engine deck grilles, exhausts.
   - **Faction pieces:** one side carries rear fuel drums, an unditching log and a snorkel tube; the other a bustle
     basket, crew coolers and ID panels. Research tier adds to it (nets, slat screens, kill rings).
   Mesh budget and paste cost per vehicle are unmeasured: measure in the bench before choosing how many pieces a kit gets.

### Placement is solved and checked, never typed (owner 2026-11-24: "clipping and floating stuff since ai can't really think geometrically")

The first livery preview placed fittings at hand-written coordinates and several floated. The rule since: **no part of a
generated vehicle is positioned by a literal coordinate.** Every part is placed by a constraint and passes a validator,
or it is left off.

1. **Anchors come from the geometry.** The transform derives mounting surfaces from the plates themselves (facing,
   extent, free area): roof, glacis, fender, bustle rear, turret side. A part names an anchor kind, not a position.
2. **Seat by contact.** The part starts off the surface and is moved along its mounting direction until its first
   contact with what is already there (rays from its footprint against the vehicle's convexes). Groups (a basket and
   what is in it) seat as one.
3. **Validate, then keep or drop.** A kept part must (a) touch a surface within 0.1 u, (b) overlap no other part's
   volume by more than a tolerance, (c) stay inside the vehicle's legal envelope and clear of the gun's sweep at every
   traverse and elevation, the hatches and the tracks. A part that fails is dropped, never nudged by hand.
4. **Same check for everything generated:** armour plates (no gaps, no overlaps: already checked for the mitred plates),
   components inside the hull (inside the armour, not intersecting each other, crew scan boxes clear), wheels and track.
5. **It is a test.** The headless suite runs the validator over every generated vehicle and fails on any floating or
   intersecting part; the count is shown in debug.

## Learn from them: the design ledger

Every design keeps a record (extends the enlisted-design tally, sv_campaign `DesignTally`): built, lost, cost
destroyed per cost lost, mean life, and what killed it by facing and round type. Shown in the end-of-round debrief and
on the war map's faction card after the round, with the genome in plain words ("front 1.4x, DU; sides thin; 70%
darts"). A player may spawn one frozen, unarmed display copy of any design at their side's base to walk around
(`pb_design_show`, rate-limited, removed with the round). That is the loop the owner asked for: watch, infer, check the
debrief, take the idea home.

## Tasks (after ARSENAL.md A1-A3; top first)

| # | Task | Check |
| --- | --- | --- |
| F1 | `Factions` and `UnitTypes` tables (pure data, validated); two of each to start; a side draws one of each, differing from the other side | test: two sides never share a unit type while another is free |
| F2 | Unit type feeds class quotas and price factors into Produce, and carries the general doctrine and taste | general_sim: Motorized fields more, cheaper vehicles than Armored at equal income |
| F3 | Doctrine label only in explicit debug and the debrief (owner 2026-11-24) | doctrine_test updated to the new rule |
| F4 | Research state per side; nodes as bounded Orders; effects as bounds on roster, genome ranges, tier, spawn interval | test: tier 0 roster holds only tier 0 classes; a bought node widens exactly its bound |
| F5 | General buys research (Adapt, unit-type prior, threat-table nudge) | general_sim: two unit types reach different trees; seeing ERA raises Firepower |
| F6 | Tier 0 design: uniform RHA, basic ammo (needs ARSENAL A4-A6) | test: tier 0 genome of a chassis has one thickness scale and no special materials |
| F7 | Paint and camo pass in the transform, finish by research tier | fixture: every external plate gets a palette colour; tier 0 gets primer |
| F8 | Marking anchors + client draw | test: anchors on a box hull land on turret sides and glacis; live look queued |
| F9 | Fittings kit per class and faction, one prop2mesh | paste_test: kit adds one entity; bench: paste cost |
| F10 | Design ledger, debrief card, `pb_design_show` | design_test extended; net_smoke for the new command |
| F11 | Classes Logistics, APC, Technical as role entries | brain_test: each has a tool set and distinct Score weights |
| F12 | Research buildings (with BF0) | BF0's design decides placement |

Live checklist additions (RELEASE.md, owner's call): a watcher names both unit types within ten minutes without the HUD;
tier 0 vehicles lose to tier 2 at equal points; decoration stops no shells.
