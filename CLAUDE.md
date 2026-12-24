# Total Warfare: operating rules

The first Total Warfare, kept small while the sequels are made (owner, 2026-12-24): fix what breaks, improve what the owner
asks for, add nothing unasked, keep it quick to check.
Known defects: `dev/STATE.md`. How it is built: `dev/docs/ARCHITECTURE.md`; adding to it: `dev/docs/EXTENDING.md`; every convar,
command, hook and file: `dev/docs/REFERENCE.md` (generated); upload: `dev/docs/RELEASE.md`.

## Check

`python dev/tools/check.py` (about 15 s) is the whole gate. Run it after a change; it must end in ALL PASS. A red check is
information: find its cause, never call it known and move on. After changing convars, commands or menu text, regenerate first:
`python dev/tools/docs_ref.py`, `python dev/tools/l10n.py`. Do not grow the suite past a few seconds.

## Rules

- This checkout is the addon the owner plays. Every save of a Lua file runs at once in a running game, so write each change to
  a file in one step. A new file loads only after `lua/autorun/tw_total_warfare.lua` lists it.
- Players get `lua/` (without `lua/tw/dev/`), `materials/`, `resource/`, `addon.json`, README, CHANGELOG and the licences. A new
  top-level entry goes into `SHIP` or `DEV` in `dev/tools/package.py`.
- Never guess an API: read the installed source of GMod, ACF-3 or CFW first. Say *verified* (with output) or *unverified*.
- The only hard dependency is GMod. ACF-3, SProps and the rest are optional; third-party calls go in their driver, behind the
  Guard, with results type-checked. No new AdvDupe2 calls.
- Values from players, dupes, saves, convars and other addons are hostile: validate and bound them.
- Legacy behaviour stays behind dev commands. Wrecks block and are destructible, the director may change balance, Ways are on.
- No long server wars; test offline. Never launch the game or kill a program you did not start.
- Branches: work goes on `dev`, and `master` takes it when the check passes. One commit is one change a stranger can follow, with
  a plain title. The history before 2026-12-24 is condensed; every original commit is on `archive/full-history`.
- Do not publish to the Workshop: the owner does. Stage files by name, never `git add -A`.
- Style: tabs, PascalCase file-level locals, camelCase inside functions, short comments that state the invariant, shared helpers
  from `lua/tw/sh_common.lua` instead of copies.
- `codegraph_explore` before Grep in this repo; `codegraph sync` refreshes the index.
