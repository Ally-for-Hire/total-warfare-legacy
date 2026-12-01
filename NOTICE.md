# Third-party notices

TW NPC Bases is released under the MIT License (see `LICENSE`). It needs ACF-3 and works with AdvDupe2 dupe files, and
bundles no third-party files. Two things are credited:

- **ACF-3** (https://github.com/ACF-Team/ACF-3), MIT License, Copyright (c) 2019 Stooberton. `lua/tw/sv_acf_guards.lua`
  holds a modified copy of one ACF-3 function (`Ballistics.PenetrateMapEntity`, with a retry limit added) and reproduces
  ACF-3's licence text beside it, as the licence requires.
- **AdvDupe2** (https://github.com/wiremod/advdupe2), Apache License 2.0, Copyright the AdvDupe2 authors.
  `lua/tw/sv_paste.lua`, `lua/tw/sv_paste_constraints.lua` and `lua/tw/sv_dupecodec.lua` are TW's code written following
  AdvDupe2's paste procedure and file format, so vehicles saved with AdvDupe2 come out the same. They are treated as
  derived from AdvDupe2 in part: each names the licence and says it was changed, as the licence asks.

This file ships in the release folder and zip. The Workshop package leaves .md files out (addon.json), so the notices
that must travel with the code are also comments in the Lua files named above, and the full text of all three
licences is in `lua/tw/licenses.lua`.
