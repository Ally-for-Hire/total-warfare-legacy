"""Generate dev/docs/REFERENCE.md from the source: every TW convar (name, default, range, help), console command (help) and
hook TW fires (where), so the reference cannot drift from the code.

Usage: python dev/tools/docs_ref.py            write dev/docs/REFERENCE.md
       python dev/tools/docs_ref.py --check    exit 1 if dev/docs/REFERENCE.md is out of date (dev/tools/check.py runs this)
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "dev", "docs", "REFERENCE.md")

STR = r'"((?:[^"\\]|\\.)*)"'
VAR = re.compile(r'\w+\s*=\s*Var\(\s*' + STR + r'\s*,\s*([^,]+?)\s*,\s*' + STR + r'(?:\s*,\s*([^,\)]+)\s*,\s*([^,\)]+))?(?:\s*,\s*\{[^}]*\})?\s*\)')
CVAR = re.compile(r'CreateConVar\(\s*' + STR + r'\s*,\s*' + STR + r'\s*,\s*[^,]+,\s*' + STR + r'(?:\s*,\s*([^,\)]+)\s*,\s*([^,\)]+))?')
CLCVAR = re.compile(r'CreateClientConVar\(\s*' + STR + r'\s*,\s*' + STR + r'\s*,\s*[^,]+,\s*[^,]+,\s*' + STR)
CLVAR = re.compile(r'\w+\s*=\s*ClientVar\(\s*' + STR + r'\s*,\s*([^,]+?)\s*,\s*' + STR)  # sh_config.lua: Key = ClientVar("name", default, "help", ...)
CMD = re.compile(r'concommand\.Add\(\s*' + STR)
CMD_HELP = re.compile(r'end,\s*nil,\s*' + STR + r'\s*\)')
HOOK = re.compile(r'hook\.Run\(\s*"(TW_[A-Za-z0-9_]+)"')


def sources():
    for base in ("lua",):
        for dirpath, _, names in os.walk(os.path.join(ROOT, base)):
            for n in sorted(names):
                if n.endswith(".lua"):
                    p = os.path.join(dirpath, n)
                    yield os.path.relpath(p, ROOT).replace("\\", "/"), open(p, encoding="utf-8").read()


def describe(text):
    """The file's opening comment, joined across lines up to its first sentence end (cut at ~150 characters)."""
    lines, started = [], False
    for line in text.splitlines()[:12]:
        t = line.strip()
        if t.startswith("--"):
            t = t.lstrip("-").strip()
            if t:
                lines.append(t)
                started = True
                if t.endswith(".") or ". " in t:
                    break
        elif started:
            break
    if not lines:
        return "(no description)"
    s = " ".join(lines)
    cut = s.find(". ")
    if 0 < cut < 150:
        s = s[:cut + 1]
    elif len(s) > 150:
        s = s[:147].rsplit(" ", 1)[0] + "..."
    return s


def modules():
    rows = []
    for rel, text in sources():
        parts = rel.split("/")
        if parts[1] == "entities" and len(parts) == 4:  # a folder entity: describe it once, by init.lua or shared.lua
            if parts[3] not in ("init.lua", "shared.lua"):
                continue
            if parts[3] == "shared.lua" and os.path.exists(os.path.join(ROOT, *parts[:3], "init.lua")):
                continue
            rel = "/".join(parts[:3]) + "/"
        rows.append((rel, describe(text)))
    return sorted(rows)


def build():
    server, client, cmds, hooks = {}, {}, {}, {}
    for rel, text in sources():
        for m in VAR.finditer(text):
            name = "tw_" + m.group(1)
            rng = f"{m.group(4).strip()} - {m.group(5).strip()}" if m.group(4) else ""
            server[name] = (m.group(2).strip().strip('"'), rng, m.group(3), rel)
        for m in CVAR.finditer(text):
            if m.group(1).startswith("tw_"):
                rng = f"{m.group(4).strip()} - {m.group(5).strip()}" if m.group(4) else ""
                server.setdefault(m.group(1), (m.group(2), rng, m.group(3), rel))
        for m in CLCVAR.finditer(text):
            if not m.group(3).startswith("Internal:"):  # engine-side state (tw_live_focus), not a setting
                client[m.group(1)] = (m.group(2), m.group(3), rel)
        for m in CLVAR.finditer(text):
            client["tw_" + m.group(1)] = (m.group(2).strip().strip('"'), m.group(3), rel)
        for m in CMD.finditer(text):
            name = m.group(1)
            # the help string is the next "end, nil, "..." )" after this concommand.Add
            inline = re.match(r'\s*,\s*[\w.:]+\s*,\s*nil\s*,\s*' + STR, text[m.end():])  # concommand.Add("x", Fn, nil, "help")
            h = CMD_HELP.search(text, m.end())
            nxt = CMD.search(text, m.end())
            helptext = inline.group(1) if inline else (h.group(1) if h and (not nxt or h.start() < nxt.start()) else "")
            cmds.setdefault(name, (helptext, rel))
        for m in re.finditer(r'TW\.Ask\(\s*' + STR + r'\s*,\s*' + STR, text):  # a player's request (sh_common.lua)
            cmds.setdefault(m.group(1), (m.group(2), rel))
        for m in HOOK.finditer(text):
            hooks.setdefault(m.group(1), set()).add(rel)
        # Superadmin debug commands register through Command("name", "usage", fn) (sv_debug_cmd.lua) or Dbg.Command (elsewhere).
        for m in re.finditer(r'^(?:Dbg\.)?Command\(\s*' + STR + r'\s*,\s*' + STR, text, re.M):
            usage = m.group(2).strip()
            cmds.setdefault(m.group(1), ("Debug (superadmins): " + m.group(1) + (" " + usage if usage else ""), rel))

    def esc(s):
        return s.replace("|", "\\|").replace('\\"', '"')

    out = ["# Reference", "", "Generated by `python dev/tools/docs_ref.py` from the source (do not edit by hand; `dev/tools/check.py` fails",
           "when it is out of date).", ""]
    out += ["## Server settings (convars)", "", "| Convar | Default | Range | What it does | File |", "|---|---|---|---|---|"]
    for k in sorted(server):
        d, r, h, f = server[k]
        out.append(f"| `{k}` | {esc(d)} | {r} | {esc(h)} | {f} |")
    out += ["", "## Client settings", "", "| Convar | Default | What it does | File |", "|---|---|---|---|"]
    for k in sorted(client):
        d, h, f = client[k]
        out.append(f"| `{k}` | {esc(d)} | {esc(h)} | {f} |")
    out += ["", "## Console commands", "", "| Command | What it does | File |", "|---|---|---|"]
    for k in sorted(cmds):
        h, f = cmds[k]
        out.append(f"| `{k}` | {esc(h) or '(no help text)'} | {f} |")
    out += ["", "## Hooks TW fires", "", "Other addons can listen with `hook.Add(\"<name>\", ...)`.", "", "| Hook | Fired in |", "|---|---|"]
    for k in sorted(hooks):
        out.append(f"| `{k}` | {', '.join(sorted(hooks[k]))} |")
    out += ["", "## Modules", "", "Each file's own first comment line (dev/docs/ARCHITECTURE.md has how they fit together).", "",
            "| File | What it is |", "|---|---|"]
    for rel, d in modules():
        out.append(f"| `{rel}` | {esc(d)} |")
    KNOWN.update(server); KNOWN.update(client); KNOWN.update(cmds)
    return "\n".join(out) + "\n"


KNOWN = {}


def readme_drift():
    """`tw_...` names README.md and GUIDE.md use that are no convar or command (a `tw_war_*` family is fine when one exists)."""
    text = "".join(open(os.path.join(ROOT, f), encoding="utf-8").read() for f in ("README.md", "GUIDE.md"))
    ents = {f.split(".")[0] for f in os.listdir(os.path.join(ROOT, "lua", "entities"))}  # entity classes
    bad = []
    for m in re.finditer(r'`(tw_[a-z0-9_]+)(\*?)', text):
        name, star = m.group(1), m.group(2)
        ok = any(k.startswith(name) for k in KNOWN) if star else name in KNOWN
        if not ok and name not in ents and name not in bad:
            bad.append(name)
    return bad


def main():
    text = build()
    if "--check" in sys.argv:
        bad = readme_drift()
        if bad:
            print("README.md or GUIDE.md names unknown settings/commands: " + ", ".join(bad))
            return 1
        cur = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
        if cur.replace("\r\n", "\n") != text:
            print("dev/docs/REFERENCE.md is out of date: run python dev/tools/docs_ref.py")
            return 1
        print("dev/docs/REFERENCE.md is current")
        return 0
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print(f"wrote {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
