# Third-party notices

PB NPC Bases needs ACF-3 and works with AdvDupe2 dupe files. It bundles no third-party files. Two things are credited:

- **ACF-3** (https://github.com/ACF-Team/ACF-3), MIT License, Copyright (c) 2019 Stooberton. `lua/pb/sv_acf_guards.lua`
  holds a modified copy of one ACF-3 function (`Ballistics.PenetrateMapEntity`, with a retry limit added) and reproduces
  ACF-3's licence text beside it, as the licence requires.
- **AdvDupe2** (https://github.com/wiremod/advdupe2). `lua/pb/sv_paste.lua`, `lua/pb/sv_paste_constraints.lua` and
  `lua/pb/sv_dupecodec.lua` are PB's own code written to follow AdvDupe2's paste procedure and read its file format, so
  vehicles saved with AdvDupe2 come out the same. No AdvDupe2 source is included.

This file ships in the release folder and zip. The Workshop package leaves .md files out (addon.json), so the notices
that must travel with the code are also comments in the Lua files named above.
