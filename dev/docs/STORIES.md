# Stories: the battle overhaul for watching

Owner (2026-12-11): "give the battles a super overhaul so i can just sit back and watch awesome procedural stories
unfold", then "i want red dead redemption 2 but BETTER levels of depth to the stories told". Rules that bind it: no
adaptive difficulty, nothing spawns or vanishes in view, units are physically real, no 2D screen text, everything is
doable from the TW menu, no prints unless debug is on. Everything is shown in the world: by the camera, by what soldiers
do, and by what they say over the radio and in voice.

## What the research says (ideas, not citations: the search tool returned unsourced summaries)

Stories come from three things, not from randomness: someone to care about (a name, a history, a friend), loss that
sticks (scars, ruins, a body that stays), and a fight with an arc (contact, escalation, a lull, a culmination, a
reversal). Dwarf Fortress keeps a record and memories per fighter; Shadow of Mordor turns a nobody who wins into somebody
and brings survivors back changed; RimWorld has people go down before they die and break when someone they loved dies;
Men of War keeps ruins and lets the last man take a dead man's weapon; Antistasi grows a small ambush into a desperate
fight; real battles break on isolation, flanking and shock more than on losses, and panic spreads.

Red Dead Redemption 2 adds what those leave out: **depth through time**. A person is not an event. A person has a
want, a fear, someone he is loyal to, a way he changes after what he has been through, and the audience is shown it by
small things (what he does in the quiet, who he stands next to, what he stops doing) before it matters, and again after.
"Better" for TW means all of that is generated from the war itself, so no two wars give the same people or ending, and
the camera is the storyteller.

## What TW already has (do not rebuild)

Commanders with names and temperament (sv_nemesis), a chronicle of places, ruins and hulks (sv_memory), rout and last
stand by squad nerve (sv_morale), down-and-aid (sv_wounded, sv_medic), side events (sv_events), set pieces (sv_stage*),
radio talk (sv_banter, sv_voice), the battle cam's list of moments (Cam.Moment). The strategic layer, combined arms and
the camera's flying belong to other threads; this design only gives them people and tales to look at.

## The model: a soldier is a character with an arc

**Character** (sv_folk.lua, built): name, buddy, record. It grows into five things that change over time, each a number
or a link that events move, never a script:

1. **Temperament** (set once, from the dice and the squad's role): bold, steady or fearful. It decides how he takes
   what happens to him.
2. **Bonds**: a buddy, a mentor (the officer or veteran of his squad), a rival (the man who took a kill he went for). A
   bond grows with time spent under fire together and with rescues, and drops with distance and loss.
3. **Wants and fears**: a want (protect his buddy, avenge, be rid of armour, go home) and a fear learned from what hurt
   him (tanks, mortars, buildings). A fear shows: he hangs back from that thing, takes cover sooner, says so on the radio.
4. **Stage of his arc**: fresh, blooded, hardened, haunted, broken or heroic. The stage changes only at events (a first
   kill, a buddy's death, a rescue, surviving a wipe, a long quiet) and changes how he fights: a haunted man hesitates, a
   hardened one holds, a broken one breaks first. Stage feeds the same nerve system (sv_morale), per man, equally for
   every side. It is never a lever on the war's balance.
5. **Consequences that carry forward**: grief lowers his nerve for minutes of game time; a revenge target he has marked is
   sought when he can (never teleported to); a scar shows or a limp appears; a deed puts his name on the officers' lips.
   The record is kept after he dies; the dead are remembered on the radio.

## The story shapes (what the camera is looking for)

A story is a short chain of beats on one or two characters: **setup, escalation, turn, payoff, aftermath**. Each detector
watches the characters' states, not fixed times:

- **Last stand of the friends**: a buddy pair whose squad is gone; one is downed; the other will not leave. The pair is
  set up earlier in quiet; then the fall, the refusal, the rescue or both falling; the aftermath is a grave he returns to.
- **The coward's turn**: a fearful man who froze earlier, in front of his buddy, is put where the buddy is down; he acts
  or he does not. Either payoff changes his stage and how others speak to him.
- **Vengeance**: a man whose buddy died marks the killer (a man, a tank crew); the camera follows the hunt over minutes and
  the payoff is real, or he dies trying.
- **The veteran's last day**: a long-lived man with a record is shown calm in the lull, gives a younger man a task, and
  falls or holds; the young man inherits the role.
- **The tank and the infantry**: a man afraid of tanks (learned) meets one with only a launcher; payoff either way.
- **The hold**: a post held against odds across a lull and a second attack, with who is hurt and who runs shown over time.

A story is told only when its setup was shown first: foreshadowing is a rule, not luck. A beat with no earlier setup is
filed as an event, not a story.

## The quiet between

RDR2's weight comes from the quiet. TW already has lulls; give the camera something in them: men eating, cleaning
weapons, a man sitting with a friend's helmet, an officer walking the line and talking to named men, a wounded man being
carried back, the radio's low talk about who is missing. These are real behaviours with real animations and spoken lines
(voice), chosen from the characters' stages and bonds, never text on screen. They are also the setup beats the stories
need.

## The camera as storyteller

The battle cam (other thread) gets three new kinds of target through Cam.Moment: **a character** (follow this man through
a beat), **a bond** (frame these two), **a place with a past** (return to the post that was held). A story gets a
beginning (the setup, from a distance, with the radio), a middle (close in on the turn), an end (hold on the aftermath,
then leave). The camera does not cut mid-beat to a higher-scored event while a story it chose is in its turn, unless a
bigger one starts. That is a Cam rule, offered to the camera thread as a hook, not changed by me.

## Order of work (each slice loads on its own and is checked headless first)

1. **Folk and first tales** (built, live 2026-12-11): names, buddies, records, last man, tank killers, rescue, as camera
   moments. Seen live: last-man tales fire far too often (15 in 12 minutes), so the rate and threshold must follow the
   buddy bond, not only the squad's size. Tank and rescue tales not yet seen live.
2. **Bonds and stages**: bond strength grows under fire together; stage changes at events; stage feeds nerve. Spoken lines
   for stage changes (sv_voice). Headless: every transition has a check, and stages are reached only through events.
3. **Setups and the quiet**: lull behaviours and the radio's low talk, each filed as a setup beat on the characters
   involved.
4. **Story detectors**: last stand of the friends, vengeance, the coward's turn, over the beats of 2 and 3, with the rule
   that a story needs its setup.
5. **Camera hooks**: character, bond and place targets and the do-not-cut rule, agreed with the camera thread before any
   change to their files.
6. **After a war**: the chronicle (sh_memory) keeps the stories, and the next war's officers can speak of the remembered
   dead (a name on a post's marker).

## Rules that keep it honest

- No effect without a real thing behind it; no fake smoke, no spawn in view, no on-screen text.
- Same for every side; nothing here changes the strength of a side or its supplies.
- Bounded: a character record has a fixed size, the roster of remembered characters is capped, every detector has a rate.
- Each rule has a check that fails when the rule is broken on purpose (as dev/tests/tales_test.lua does).
- The research is ideas, not citations; the quality bar is the owner's eyes, so each slice ends with a look in the game.

## Left to check live

Whether the camera really goes to a tale, whether names read well on the radio, how often a story is told, and whether a
man's stage changes are legible by how he moves and what he says alone. None of this can be judged headless.
