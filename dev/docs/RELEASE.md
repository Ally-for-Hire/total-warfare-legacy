# Release checklist

What an upload needs, in order. The page text is [WORKSHOP.md](WORKSHOP.md), the audit is [SECURITY.md](SECURITY.md), the tools
for looking inside a running game are in [LIVE.md](LIVE.md). Only the owner publishes.

## Before upload

1. Go through the live checklist below and fix what it finds.
2. `python dev/tools/check.py --gma` ends in ALL PASS, then `python dev/tools/package.py` for a drop-in copy in `dist/`.
3. Start a map with only the packaged folder installed and place two bases.
4. Confirm the Workshop names of the items the page asks for (ACF-3, Wiremod, Primitive, prop2mesh, Tank Track Tool) and that the
   ACF-3 on the Workshop has the All-In-One controller (`acf_controller`).
5. Screenshots, trailer, page text.
6. `python dev/tools/publish.py --upload` (dry run without the flag). The first upload creates the item and saves its id to
   `dev/workshop/workshop_id.txt`; later ones need `--changes "..."`.

## Live checklist

### 1. A war

- [ ] The addon loads with no Lua error, and nothing happens until the first base.
- [ ] The tool says that the first base of a side loads models. Click: the base stands, and its army comes the way that side comes.
- [ ] A second side: they find each other and fight. Nobody freezes, slides or stands in the ground.
- [ ] A base that is shot at: its flag sinks, it smokes, then burns, then goes up. The enemies near it cheer, its own side leaves.
- [ ] Throw in another side against the winner: it meets a full army.
- [ ] Reload removes a base. A preset starts and ends. `tw_enabled 0` leaves nothing behind.
- [ ] Save the game mid-war and load it; change map and come back.

### 2. The player

- [ ] E on a soldier joins his side and his squad follows; E again holds; middle mouse sends, and calls back.
- [ ] They keep up, keep out of your line of fire, shoot whoever shoots you, and do not block doors.
- [ ] Zombies and antlions follow too.
- [ ] Die with and without soldiers: you come back beside them, or at the base.
- [ ] A kill shows in the kill feed with the right name.
- [ ] Dressed like you: right model, shirt in the side's colour, nobody in a T-pose.

### 3. With ACF-3

- [ ] Vehicles arrive whole (hull, shell, tracks), drive, shoot, take damage and die. They fly their side's flag.
- [ ] `tw_ai_insert`, `tw_ai_recall`, `tw_mine`, `tw_satchel`, `tw_enlist`.
- [ ] Soldiers ride on your vehicle and get off when they stop following.
- [ ] `tw_compat_patches 0`, wait 15 s, then 1: the five patches come off and go back.

### 4. A server with two players

- [ ] A player who is not an admin can join a side and lead, but cannot place a base or press a fix button.
- [ ] Both see the same kills, flags and shirts.
- [ ] A dupe that holds a `tw_base` pastes a base only for an admin.

### 5. Without the optional addons

- [ ] No ACF-3: soldier wars run, and no error appears.
- [ ] ACF-3 without Primitive or prop2mesh: a war starts, and Alerts names what is missing.
