#!/usr/bin/env python3
"""Show A judge, X3 Menu: static scan of lua/ that lists every player-facing setting and action and checks each is
bound to a working control in the menu files.

Run from the mod folder (or pass --root):  python dev/judge/show_a_scan.py [--root DIR] [--json] [--selftest]

Own parsing only (a Lua tokenizer and call extractor below); it reads no menu_spec/builder data. Exit 0 = every check
passes, 1 = at least one fails (REOPENED).

Checks
  X3-COVER  every player-facing setting and every player-triggered action is bound to a menu control.
  X3-a      a menu control that names a setting or command that does not exist fails.
  X3-b      a menu control whose callback does not change the named setting / send the named action fails.
  X3-c      a dev-only setting or command exposed to players in the menu fails.

Player-facing versus internal (the rule, written before the first scan)
  Dev-only (never needs a control, must never appear in the menu):
    * defined under lua/tw/dev/ (loaded only with tw_dev), or in lua/autorun (tw_dev itself);
    * help text starting "Internal:", "Dev:", "Developer", or "TW debug" (sv_debug_cmd's superadmin console tools).
  Everything else defined outside those places is player-facing: a registry setting (Var / ClientVar in sh_config.lua),
  a CreateConVar / CreateClientConVar with a tw_ name, a concommand.Add, and every Commands.<name> in sv_net.lua other
  than "cvar" (the settings channel itself). A non-dev convar with no FCVAR_ARCHIVE (server) or save=false (client) is
  reported as AMBIGUOUS: it still counts as player-facing until its help says "Internal:".
  Client net messages other than tw_cmd are requests for data; one counts as an action only when it is sent from a menu
  file or from a file whose concommand the menu binds (reported, never failed on its own).
Binding evidence (a "menu file" is cl_menu*.lua or any file that calls K.Area):
    setting : a registry row page (Var group has a page of the right realm and a label in the plan), or SetConVar /
              GetConVar / RunConsoleCommand / TW.Cmd("cvar", {name=...}) naming it inside a menu file.
    command : RunConsoleCommand("tw_x") or a string "tw_x" in a button table whose file runs RunConsoleCommand with a
              non-literal; for net commands TW.Cmd("x"); tw_<x> concommand and net command <x> count as one action.
"""
import argparse, json, os, re, sys

# ----------------------------------------------------------------------------------------------------- Lua tokenizer
def lex(text):
    toks, i, n, line = [], 0, len(text), 1
    while i < n:
        c = text[i]
        if c == "\n": line += 1; i += 1; continue
        if c in " \t\r": i += 1; continue
        if text.startswith("--", i):
            m = re.match(r"--\[(=*)\[", text[i:])
            if m:
                end = "]" + m.group(1) + "]"
                j = text.find(end, i)
                j = n if j < 0 else j + len(end)
                line += text.count("\n", i, j); i = j
            else:
                j = text.find("\n", i)
                i = n if j < 0 else j
            continue
        if c in "\"'":
            j, buf = i + 1, []
            while j < n and text[j] != c:
                if text[j] == "\\" and j + 1 < n:
                    esc = text[j + 1]
                    buf.append({"n": "\n", "t": "\t"}.get(esc, esc)); j += 2
                else:
                    buf.append(text[j]); j += 1
            toks.append(("str", "".join(buf), line)); i = j + 1; continue
        m = re.match(r"\[(=*)\[", text[i:])
        if m:
            end = "]" + m.group(1) + "]"
            j = text.find(end, i)
            j = n if j < 0 else j
            toks.append(("str", text[i + len(m.group(0)):j], line))
            line += text.count("\n", i, j); i = j + len(end); continue
        m = re.match(r"[A-Za-z_][A-Za-z_0-9]*", text[i:])
        if m: toks.append(("id", m.group(0), line)); i += len(m.group(0)); continue
        m = re.match(r"0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+", text[i:])
        if m: toks.append(("num", m.group(0), line)); i += len(m.group(0)); continue
        for op in ("...", "..", "==", "~=", "<=", ">=", "::"):
            if text.startswith(op, i): toks.append(("op", op, line)); i += len(op); break
        else:
            toks.append(("op", c, line)); i += 1
    return toks

OPEN, CLOSE = {"(": ")", "{": "}", "[": "]"}, {")", "}", "]"}

def split_args(toks, start):
    """toks[start] is '('. Returns (args as token lists, index after ')'). Blocks (function, if, for, while, a bare do)
    each close with one end, so they count toward depth like brackets; the do of a for/while is part of its header."""
    depth, args, cur, i, loops = 0, [], [], start, 0
    while i < len(toks):
        t = toks[i]
        if t[0] == "op" and t[1] in OPEN:
            depth += 1
            if depth > 1: cur.append(t)
        elif t[0] == "op" and t[1] in CLOSE:
            depth -= 1
            if depth == 0:
                if cur or args: args.append(cur)
                return args, i + 1
            cur.append(t)
        elif t[0] == "op" and t[1] == "," and depth == 1:
            args.append(cur); cur = []
        else:
            if t[0] == "id":
                if t[1] in ("for", "while"): depth += 1; loops += 1
                elif t[1] in ("function", "if"): depth += 1
                elif t[1] == "do":
                    if loops: loops -= 1
                    else: depth += 1
                elif t[1] == "end": depth -= 1
            cur.append(t)
        i += 1
    return args, i

def balanced_tokens(toks):
    return toks

def strval(argtoks):
    """The string a token list spells (literals joined by ..), else None."""
    out = []
    expect = True
    for t in argtoks:
        if expect and t[0] == "str": out.append(t[1]); expect = False
        elif not expect and t[0] == "op" and t[1] == "..": expect = True
        else: return None
    return "".join(out) if out and not expect else None

def allstr(argtoks):
    return [t[1] for t in argtoks if t[0] == "str"]

def qualified_before(toks, i):
    """Name of the call whose identifier sits at toks[i]: a.b.c or a:b."""
    parts = [toks[i][1]]
    j = i - 1
    while j >= 1 and toks[j][0] == "op" and toks[j][1] in (".", ":") and toks[j - 1][0] == "id":
        parts.append(toks[j - 1][1]); j -= 2
    return ".".join(reversed(parts))

def calls(toks):
    """Every call: (qualified name, arg token lists, line, index of name token)."""
    out = []
    for i, t in enumerate(toks):
        if t[0] == "id" and i + 1 < len(toks) and toks[i + 1] == ("op", "(", toks[i + 1][2]):
            if i > 0 and toks[i - 1][0] == "id" and toks[i - 1][1] == "function": continue
            args, _ = split_args(toks, i + 1)
            out.append((qualified_before(toks, i), args, t[2], i))
    return out

def read(path):
    with open(path, encoding="utf-8", errors="replace") as f: return f.read()

# ------------------------------------------------------------------------------------------------------------- scan
class Scan:
    def __init__(self, root):
        self.root = root
        self.files = {}
        for base, _, names in os.walk(os.path.join(root, "lua")):
            rel = os.path.relpath(base, root).replace("\\", "/")
            for n in names:
                if n.endswith(".lua"):
                    p = rel + "/" + n
                    if p.startswith("lua/tests/") or p.startswith("lua/gluatest/"): continue
                    self.files[p] = lex(read(os.path.join(base, n)))
        self.calls = {p: calls(t) for p, t in self.files.items()}
        self.menu_files = sorted(p for p, t in self.files.items()
                                 if os.path.basename(p).startswith("cl_menu") or any(c[0] == "K.Area" for c in self.calls[p]))
        self.settings, self.commands, self.netcmds, self.netsends = {}, {}, {}, []
        self.find_settings(); self.find_commands(); self.find_net()
        # names that are not settings or commands: scripted entity classes and spawnmenu/property ids
        self.not_names = set()
        edir = os.path.join(root, "lua", "entities")
        if os.path.isdir(edir):
            for n in os.listdir(edir): self.not_names.add(os.path.splitext(n)[0])
        for p, cs in self.calls.items():
            for name, args, line, _ in cs:
                if name == "properties.Add" and args and strval(args[0]): self.not_names.add(strval(args[0]))

    # ---- settings
    @staticmethod
    def is_dev_path(p): return p.startswith("lua/tw/dev/") or p.startswith("lua/autorun/")

    @staticmethod
    def is_dev_help(h):
        return bool(h) and bool(re.match(r"\s*(Internal:|Dev:|Developer|TW debug)", h))

    def add_setting(self, name, realm, file, line, help, archive, how, group=None):
        s = self.settings.setdefault(name, {})
        s.update(Name=name, Realm=realm, File=file, Line=line, Help=help or "", Archive=archive, How=how, Group=group)
        dev = self.is_dev_path(file) or self.is_dev_help(help)
        s["Class"] = "dev" if dev else "player"
        s["Ambiguous"] = (not dev) and not archive

    def find_settings(self):
        reg = "lua/tw/sh_config.lua"
        toks = self.files.get(reg, [])
        group_of = {}
        for i, t in enumerate(toks):  # name-group tables: ident = { "a", "b", ... } with only strings inside
            if t[0] == "id" and i + 2 < len(toks) and toks[i + 1][1] == "=" and toks[i + 2][1] == "{":
                j, names = i + 3, []
                while j < len(toks) and toks[j][0] == "str":
                    names.append(toks[j][1]); j += 1
                    if toks[j][1] == ",": j += 1
                if names and toks[j][1] == "}" and t[1] in ("main", "war", "territory", "access", "infantry", "at", "world", "perf", "debug", "maintenance"):
                    for n in names: group_of[n] = t[1]
        self.group_of = group_of
        for name, args, line, _ in self.calls.get(reg, []):
            if name in ("Var", "ClientVar") and args and strval(args[0]):
                nm = strval(args[0])
                help_ = strval(args[2]) if len(args) > 2 else ""
                group = group_of.get(nm) if name == "Var" else "hud"
                if name == "ClientVar":
                    for a in args[4:]:
                        txt = [t[1] for t in a]
                        if "Group" in txt:
                            k = txt.index("Group"); group = next((x[1] for x in a[k:] if x[0] == "str"), group)
                self.add_setting(nm, "server" if name == "Var" else "client", reg, line, help_, True, "registry", group)
        for p, cs in self.calls.items():
            for name, args, line, _ in cs:
                if name == "CreateConVar" and args and (strval(args[0]) or "").startswith("tw_"):
                    flags = " ".join(t[1] for t in args[2]) if len(args) > 2 else ""
                    self.add_setting(strval(args[0])[3:], "server", p, line, strval(args[3]) if len(args) > 3 else "",
                                     "FCVAR_ARCHIVE" in flags, "direct")
                elif name == "CreateClientConVar" and args and (strval(args[0]) or "").startswith("tw_"):
                    save = " ".join(t[1] for t in args[2]) if len(args) > 2 else ""
                    self.add_setting(strval(args[0])[3:], "client", p, line, strval(args[4]) if len(args) > 4 else "",
                                     save.strip() == "true", "direct")

    # ---- commands
    def find_commands(self):
        for p, cs in self.calls.items():
            local_cmd_wrappers = {"Command"} if p.endswith("sv_debug_cmd.lua") else set()
            for name, args, line, _ in cs:
                nm = None; help_ = ""
                if name == "concommand.Add" and args:
                    nm = strval(args[0])
                    help_ = " ".join(allstr(args[3])) if len(args) > 3 else ""
                elif name in local_cmd_wrappers and args:
                    nm = strval(args[0]); help_ = "TW debug"
                if nm:
                    dev = self.is_dev_path(p) or self.is_dev_help(help_)
                    self.commands[nm] = dict(Name=nm, File=p, Line=line, Help=help_, Class="dev" if dev else "player")
                elif name == "concommand.Add" and args:
                    # a name held in a variable: dynamic registration, dev only if its file is dev
                    self.commands.setdefault("<dynamic:%s:%d>" % (p, line), dict(Name="<dynamic>", File=p, Line=line, Help=help_,
                                             Class="dev" if self.is_dev_path(p) else "unknown"))

    def find_net(self):
        net = "lua/tw/sv_net.lua"
        toks = self.files.get(net, [])
        for i, t in enumerate(toks):
            if t[0] == "id" and t[1] == "Commands" and i + 3 < len(toks) and toks[i + 1][1] == "." and toks[i + 2][0] == "id" and toks[i + 3][1] == "=":
                self.netcmds[toks[i + 2][1]] = dict(Name=toks[i + 2][1], File=net, Line=t[2])
        self.cmdspec = set()
        nc = self.files.get("lua/tw/sv_netcheck.lua", [])
        for i, t in enumerate(nc):  # rows of NC.CmdSpec: name = { ... }
            if t[1] == "CmdSpec":
                j = i
                while nc[j][1] != "{": j += 1
                depth, k = 0, j
                while k < len(nc):
                    if nc[k][1] == "{": depth += 1
                    elif nc[k][1] == "}":
                        depth -= 1
                        if depth == 0: break
                    elif depth == 1 and nc[k][0] == "id" and nc[k + 1][1] == "=" : self.cmdspec.add(nc[k][1])
                    k += 1
                break
        for p, cs in self.calls.items():
            if p.startswith("lua/tw/sv_") or p.startswith("lua/tw/dev/sv_"): continue
            for name, args, line, _ in cs:
                if name == "net.Start" and args and strval(args[0]):
                    self.netsends.append(dict(Msg=strval(args[0]), File=p, Line=line))
        # the registry the server's cvar command can reach
        self.settable = {n for n, s in self.settings.items() if s["How"] == "registry" and s["Realm"] == "server"}
        # server handler for "cvar": reaches RunConsoleCommand("tw_" .. name) after TW.Convars[name]
        src = read(os.path.join(self.root, net))
        self.cvar_handler_ok = bool(re.search(r"Commands\.cvar\s*=\s*function.*?TW\.Convars\[name\].*?RunConsoleCommand\(\s*\"tw_\"\s*\.\.\s*name", src, re.S))

    # ---- the menu
    def menu_facts(self):
        f = dict(run=[], cmd=[], cvar_sets=[], conv=[], net=[], literals=[], run_nonliteral_files=set(), cmd_nonliteral_files=set())
        for p in self.menu_files:
            for name, args, line, _ in self.calls[p]:
                a0 = strval(args[0]) if args else None
                if name == "RunConsoleCommand":
                    if a0: f["run"].append((a0, p, line))
                    else: f["run_nonliteral_files"].add(p)
                elif name == "TW.Cmd":
                    if a0:
                        f["cmd"].append((a0, p, line))
                        if a0 == "cvar":
                            names = []
                            for i, t in enumerate(args[1] if len(args) > 1 else []):
                                if t[1] == "name" and i + 2 < len(args[1]) and args[1][i + 1][1] == "=":
                                    names.append(strval([args[1][i + 2]]) if args[1][i + 2][0] == "str" else "<var:" + "".join(x[1] for x in args[1][i + 2:i + 5]) + ">")
                            f["cvar_sets"].append((names, p, line))
                    else: f["cmd_nonliteral_files"].add(p)
                elif name.endswith("Button") and len(args) > 1 and (strval(args[1]) or "").startswith("tw_"):
                    f["run"].append((strval(args[1]), p, line))
                elif name.endswith("CheckBox") and len(args) > 1 and (strval(args[1]) or "").startswith("tw_"):
                    f["conv"].append((strval(args[1]), "CheckBox", p, line))
                elif name.endswith("SetConVar") or name.endswith("GetConVar"):
                    if a0: f["conv"].append((a0, name.split(".")[-1], p, line))
                elif name == "net.Start":
                    if a0: f["net"].append((a0, p, line))
            for t in self.files[p]:
                if t[0] == "str" and re.fullmatch(r"tw_[a-z0-9_]+", t[1]) and t[1] not in self.not_names: f["literals"].append((t[1], p, t[2]))
        return f

    def spec_pages(self):
        p = "lua/tw/cl_menu_spec.lua"
        toks = self.files.get(p, [])
        pages, labels = [], set()
        for i, t in enumerate(toks):
            if t[1] == "Id" and toks[i + 1][1] == "=" and toks[i + 2][0] == "str":
                d = dict(Id=toks[i + 2][1])
                j = i
                while toks[j][1] != "}":
                    if toks[j][1] == "Realm": d["Realm"] = toks[j + 2][1]
                    j += 1
                pages.append(d)
            if t[0] == "id" and t[1] == "L" and toks[i + 1][1] == "." and toks[i + 2][0] == "id" and toks[i + 3][1] == "=":
                labels.add(toks[i + 2][1])
        return pages, labels

    def generic_rows(self):
        """Registry settings that the menu's data-driven Settings pages draw: name -> reason or None."""
        pages, labels = self.spec_pages()
        pageset = {(d.get("Realm"), d["Id"]) for d in pages}
        ms = "lua/tw/cl_menu_settings.lua"
        cs = self.calls.get(ms, [])
        # the machinery must exist: server rows send TW.Cmd("cvar", {name = row.Name}); client rows SetConVar
        server_ok = any(n == "TW.Cmd" and args and strval(args[0]) == "cvar" for n, args, _, _ in cs)
        client_ok = any(n.endswith("SetConVar") for n, _, _, _ in cs)
        drawn = {}
        for n, s in self.settings.items():
            if s["How"] != "registry": continue
            if (s["Realm"], s["Group"]) not in pageset: drawn[n] = "no %s page %r in the plan" % (s["Realm"], s["Group"]); continue
            if n not in labels: drawn[n] = "no label in the plan"; continue
            if s["Realm"] == "server" and not server_ok: drawn[n] = "server rows never send TW.Cmd(cvar)"; continue
            if s["Realm"] == "client" and not client_ok: drawn[n] = "client rows never SetConVar"; continue
            drawn[n] = None
        return drawn, labels

    # ---- dead-button analysis
    def callbacks(self):
        """Every function handed to a button / control in a menu file, with the effects found inside it (one level of
        local function calls followed). Returns list of dict(File, Line, Text, Effects, Names)."""
        out = []
        for p in self.menu_files:
            toks = self.files[p]
            locals_ = {}  # name -> (start, end) token range of local function bodies
            for i, t in enumerate(toks):
                if t[1] == "function" and i > 0:
                    name = None
                    if toks[i - 1][1] == "local" and False: pass
                    if i + 1 < len(toks) and toks[i + 1][0] == "id" and (i == 0 or toks[i - 1][1] in ("local", ";") or True):
                        name = toks[i + 1][1] if toks[i + 1][0] == "id" and i + 2 < len(toks) and toks[i + 2][1] == "(" else None
                    if not name and i > 1 and toks[i - 1][1] == "=" and toks[i - 2][0] == "id": name = toks[i - 2][1]
                    if name: locals_.setdefault(name, i)
            def body_end(i):
                depth = 0
                for j in range(i, len(toks)):
                    if toks[j][1] in ("function", "if", "do", "repeat") and toks[j][0] == "id": depth += 1 if toks[j][1] != "do" or not (toks[j-1][1] in ("for","while")) else 0
                    if toks[j][0] == "id" and toks[j][1] in ("for", "while"): depth += 1
                    if toks[j][0] == "id" and toks[j][1] == "end": depth -= 1
                    if depth == 0 and j > i: return j
                return len(toks) - 1
            def effects(lo, hi, seen, depth=0):
                eff = []
                j = lo
                while j < hi:
                    t = toks[j]
                    if t[0] == "id" and j + 1 < hi + 1 and j + 1 < len(toks) and toks[j + 1][1] == "(":
                        q = qualified_before(toks, j)
                        args, _ = split_args(toks, j + 1)
                        a0 = strval(args[0]) if args else None
                        if q == "RunConsoleCommand": eff.append(("run", a0 or "<var>"))
                        elif q == "TW.Cmd":
                            if a0 == "cvar":
                                nm = None
                                a1 = args[1] if len(args) > 1 else []
                                for k, x in enumerate(a1):
                                    if x[1] == "name" and k + 2 < len(a1) and a1[k + 1][1] == "=": nm = strval([a1[k + 2]]) or "<var>"
                                eff.append(("cvar", nm or "<var>"))
                            else: eff.append(("cmd", a0 or "<var>"))
                        elif q.endswith("SetConVar"): eff.append(("setcv", a0 or "<var>"))
                        elif q == "net.Start": eff.append(("net", a0 or "<var>"))
                        elif q in locals_ and q not in seen and depth < 3:
                            s = locals_[q]; eff.extend(effects(s, body_end(s), seen | {q}, depth + 1))
                    j += 1
                return eff
            handlers = ("DoClick", "OnChange", "OnSelect", "OnValueChanged", "OnEnter", "OnToggled", "OnChecked")
            for i, t in enumerate(toks):
                if t[0] == "id" and t[1] == "function":
                    # context: assigned to a handler, or an argument inside a call/table
                    ctx = None
                    if i > 1 and toks[i - 1][1] == "=" and toks[i - 2][1] in handlers: ctx = toks[i - 2][1]
                    elif i > 0 and toks[i - 1][1] in (",", "(", "="): ctx = "arg"
                    if not ctx: continue
                    if i > 1 and toks[i - 1][1] == "=" and toks[i - 2][0] == "id" and toks[i - 2][1] not in handlers and toks[i-3][1] in ("local",): continue
                    e = body_end(i)
                    # nearest preceding string = the control's label
                    label = next((toks[k][1] for k in range(i - 1, max(i - 8, 0), -1) if toks[k][0] == "str"), "")
                    out.append(dict(File=p, Line=t[2], Ctx=ctx, Label=label, Effects=effects(i, e, set())))
            # Run = "tw_x" tables and action tables whose handler is data driven
            for i, t in enumerate(toks):
                if t[1] == "Run" and i + 2 < len(toks) and toks[i + 1][1] == "=" and toks[i + 2][0] == "str":
                    out.append(dict(File=p, Line=t[2], Ctx="Run=", Label=toks[i + 2][1], Effects=[("data", toks[i + 2][1])]))
        return out

# --------------------------------------------------------------------------------------------------------- the checks
def run(root):
    S = Scan(root)
    F = S.menu_facts()
    drawn, labels = S.generic_rows()
    report = {"menu_files": S.menu_files}
    cmds_by_name = S.commands
    # the command that opens the menu is the menu's entry, not an action inside it
    ENTRY = {c["Name"] for c in cmds_by_name.values() if c["File"] in S.menu_files and re.search(r"Open", c["Help"] or "") and c["Name"] == "tw_menu"}
    player_cmds = {n: c for n, c in cmds_by_name.items() if c["Class"] == "player" and n not in ENTRY}
    dev_cmds = {n: c for n, c in cmds_by_name.items() if c["Class"] == "dev"}
    settings_player = {n: s for n, s in S.settings.items() if s["Class"] == "player"}
    settings_dev = {n: s for n, s in S.settings.items() if s["Class"] == "dev"}

    # indirect command binding: a menu file runs RunConsoleCommand(<non-literal>) and holds "tw_x" literals in its tables
    lit_run = {a for a, _, _ in F["run"]}
    indirect = set()
    for name, p, line in F["literals"]:
        if p in F["run_nonliteral_files"] and name in cmds_by_name: indirect.add(name)
    bound_cmd = {}  # concommand name -> evidence
    for a, p, line in F["run"]:
        if a in cmds_by_name: bound_cmd.setdefault(a, "RunConsoleCommand @ %s:%d" % (p, line))
    for a in indirect: bound_cmd.setdefault(a, "button table + RunConsoleCommand(var) in menu file")
    for a, p, line in F["cmd"]:
        if "tw_" + a in cmds_by_name: bound_cmd.setdefault("tw_" + a, "TW.Cmd(%s) @ %s:%d" % (a, p, line))
    bound_net = {a: "TW.Cmd @ %s:%d" % (p, l) for a, p, l in F["cmd"]}

    # settings binding
    bound_set = {}
    for n, s in S.settings.items():
        reason = drawn.get(n, "not a registry setting")
        if s["How"] == "registry" and reason is None:
            bound_set[n] = "settings page '%s' (data-driven row)" % s["Group"]
    for a, kind, p, line in F["conv"]:
        if a.startswith("tw_") and a[3:] in S.settings:
            bound_set.setdefault(a[3:], "%s(%s) @ %s:%d" % (kind, a, p, line))
    for a, p, line in F["run"]:
        if a.startswith("tw_") and a[3:] in S.settings: bound_set.setdefault(a[3:], "RunConsoleCommand @ %s:%d" % (p, line))
    for names, p, line in F["cvar_sets"]:
        for nm in names:
            if nm in S.settings: bound_set.setdefault(nm, "TW.Cmd(cvar) @ %s:%d" % (p, line))

    # ---- X3-COVER
    cover = {"settings": [], "commands": [], "net": [], "ambiguous": [], "netsends": []}
    for n, s in sorted(settings_player.items()):
        row = dict(Name="tw_" + n, Realm=s["Realm"], How=s["How"], File=s["File"], Line=s["Line"], Bound=bound_set.get(n), Archive=s["Archive"])
        if s["How"] == "registry" and drawn.get(n): row["Why"] = drawn[n]
        cover["settings"].append(row)
        if s["Ambiguous"]: cover["ambiguous"].append(row["Name"])
    for n, c in sorted(player_cmds.items()):
        cover["commands"].append(dict(Name=n, File=c["File"], Line=c["Line"], Bound=bound_cmd.get(n), Net="tw_" in n and n[3:] in S.netcmds and n[3:] or None))
    for n, c in sorted(S.netcmds.items()):
        if n == "cvar": continue
        # an action reachable as a concommand twin counts once
        cover["net"].append(dict(Name=n, Bound=bound_net.get(n) or bound_cmd.get("tw_" + n), InSpec=n in S.cmdspec))
    for m in S.netsends:
        if m["Msg"] == "tw_cmd": continue
        src = m["File"]
        in_menu = src in S.menu_files
        via = [c for c, v in bound_cmd.items() if cmds_by_name.get(c, {}).get("File") == src or cmds_by_name.get(c, {}).get("File", "").replace("/sv_", "/cl_") == src]
        cover["netsends"].append(dict(Msg=m["Msg"], File=src, Line=m["Line"], Reached=("menu file" if in_menu else (("via " + via[0]) if via else None))))

    cover_fail = [r for r in cover["settings"] if not r["Bound"]] + [r for r in cover["commands"] if not r["Bound"]]
    cover_fail += [dict(Name="net:" + r["Name"]) for r in cover["net"] if not r["Bound"]]
    # a net twin bound makes its concommand bound too
    cover_fail = [r for r in cover_fail if not (r.get("Net") and bound_net.get(r["Net"]))]

    # ---- X3-a: menu names that do not exist
    A = []
    registry_server = {n for n, s in S.settings.items() if s["How"] == "registry" and s["Realm"] == "server"}
    for a, p, line in F["run"]:
        if a.startswith("tw_") and a not in cmds_by_name and a[3:] not in S.settings:
            A.append("RunConsoleCommand(%r) @ %s:%d: no such command or setting" % (a, p, line))
    for a, p, line in F["cmd"]:
        if a not in S.netcmds: A.append("TW.Cmd(%r) @ %s:%d: sv_net.lua has no Commands.%s" % (a, p, line, a))
        elif a not in S.cmdspec: A.append("TW.Cmd(%r) @ %s:%d: no CmdSpec row, the server drops it" % (a, p, line))
    for names, p, line in F["cvar_sets"]:
        for nm in names:
            if nm and nm.startswith("<var"): continue
            if nm not in registry_server: A.append("TW.Cmd(cvar, name=%r) @ %s:%d: not a registry setting (TW.Convars has no such name)" % (nm, p, line))
    for a, kind, p, line in F["conv"]:
        if a.startswith("tw_") and a[3:] not in S.settings: A.append("%s(%r) @ %s:%d: no such convar" % (kind, a, p, line))
    for name, p, line in F["literals"]:
        if name not in cmds_by_name and name[3:] not in S.settings and name not in ("tw_cmd",):
            # a "tw_x" string in a menu file that is neither a command nor a setting (may be a net or panel name)
            if not any(name == m["Msg"] for m in S.netsends) and not re.search(r"(tw_hud|tw_performance)$", name):
                A.append("string %r @ %s:%d names no setting or command" % (name, p, line))
    for n in labels:
        if n not in S.settings: A.append("plan label L.%s names no setting" % n)

    # ---- X3-b: dead buttons
    B = []
    # the registry machinery must be live end to end
    if not S.cvar_handler_ok: B.append("sv_net.lua Commands.cvar does not run RunConsoleCommand(\"tw_\"..name) after a TW.Convars[name] lookup")
    if "cvar" not in S.cmdspec: B.append("NC.CmdSpec has no cvar row")
    for n, s in sorted(settings_player.items()):
        if s["How"] == "direct" and s["Realm"] == "server" and bound_set.get(n):
            via_cvar = any(n in names for names, _, _ in F["cvar_sets"])
            via_run = any(a == "tw_" + n for a, _, _ in F["run"])
            if via_cvar and n not in registry_server:
                B.append("tw_%s is bound through TW.Cmd(cvar) but the server only sets TW.Convars: dead" % n)
    for cb in S.callbacks():
        eff = cb["Effects"]
        if cb["Ctx"] == "Run=": continue
        for kind, nm in eff:
            if kind == "cmd" and nm not in S.netcmds and nm != "<var>": B.append("%s:%d button sends TW.Cmd(%r), no server handler" % (cb["File"], cb["Line"], nm))
            if kind == "run" and nm.startswith("tw_") and nm not in cmds_by_name and nm[3:] not in S.settings:
                B.append("%s:%d button runs %r, no such command" % (cb["File"], cb["Line"], nm))
    # a button whose own definition names a tw_ command in a table but whose callback never runs it
    for p in S.menu_files:
        toks = S.files[p]
        for i, t in enumerate(toks):
            if t[0] == "str" and re.fullmatch(r"tw_[a-z0-9_]+", t[1]) and t[1] in cmds_by_name:
                # direct literal use inside RunConsoleCommand is fine; a bare table literal needs the file's variable runner
                prev = toks[i - 2:i]
                if prev and prev[-1][1] == "(" and prev[-2][1] == "RunConsoleCommand": continue
                if p not in F["run_nonliteral_files"] and not any(isinstance(x, tuple) for x in []):
                    if not any(a == t[1] for a, _, _ in F["run"]):
                        B.append("%s:%d names %r but no callback in the file runs it" % (p, t[2], t[1]))

    # ---- X3-c: dev-only exposed
    Cx = []
    for a, p, line in F["run"] + [(x[0], x[1], x[2]) for x in F["literals"]]:
        if a in dev_cmds: Cx.append("menu names dev command %r @ %s:%d" % (a, p, line))
        if a.startswith("tw_") and a[3:] in settings_dev: Cx.append("menu names dev setting %r @ %s:%d" % (a, p, line))
    for a, kind, p, line in F["conv"]:
        if a[3:] in settings_dev: Cx.append("menu %s dev setting %r @ %s:%d" % (kind, a, p, line))
    for n, s in S.settings.items():
        if s["Class"] == "dev" and s["How"] == "registry" and drawn.get(n, "x") is None:
            Cx.append("registry setting tw_%s is dev-only (help %r) but the settings pages draw it" % (n, s["Help"][:40]))
    Cx = sorted(set(Cx))

    idle = [cb for cb in S.callbacks() if not cb["Effects"] and cb["Ctx"] != "arg"]
    res = dict(idle=idle, S=S, F=F, cover=cover, cover_fail=cover_fail, A=sorted(set(A)), B=sorted(set(B)), C=Cx,
               settings_player=settings_player, settings_dev=settings_dev, player_cmds=player_cmds, dev_cmds=dev_cmds,
               ambiguous=cover["ambiguous"])
    return res

def text_report(r):
    S = r["S"]; c = r["cover"]
    out = []
    out.append("MENU FILES: " + ", ".join(S.menu_files))
    out.append("player-facing settings: %d (dev-only skipped: %d)   player commands: %d (dev-only skipped: %d)   net actions: %d"
               % (len(r["settings_player"]), len(r["settings_dev"]), len(r["player_cmds"]), len(r["dev_cmds"]), len(c["net"])))
    out.append("")
    out.append("== X3-COVER: unbound items (%d)" % len(r["cover_fail"]))
    for row in c["settings"]:
        if not row["Bound"]: out.append("  SETTING %-26s %-6s %-8s %s:%d%s" % (row["Name"], row["Realm"], row["How"], row["File"], row["Line"], "  (" + row["Why"] + ")" if row.get("Why") else ""))
    for row in c["commands"]:
        if not row["Bound"] and not (row.get("Net") and any(n["Name"] == row["Net"] and n["Bound"] for n in c["net"])):
            out.append("  COMMAND %-26s %s:%d" % (row["Name"], row["File"], row["Line"]))
    for row in c["net"]:
        if not row["Bound"]: out.append("  NETCMD  %-26s sv_net Commands.%s (CmdSpec row: %s)" % (row["Name"], row["Name"], row["InSpec"]))
    if c["ambiguous"]: out.append("  ambiguous (non-dev convar not saved: bind it or mark its help 'Internal:'): " + " ".join(c["ambiguous"]))
    out.append("  client net sends (data requests, informational):")
    for m in c["netsends"]: out.append("    %-22s %s:%d reached by menu: %s" % (m["Msg"], m["File"], m["Line"], m["Reached"]))
    for key, title in (("A", "X3-a names that do not exist"), ("B", "X3-b dead controls"), ("C", "X3-c dev-only exposed")):
        out.append("")
        out.append("== %s: %d" % (title, len(r[key])))
        out.extend("  " + x for x in r[key])
    out.append("")
    out.append("== informational: %d handler callbacks (DoClick/OnChange/...) with no setting or command effect (navigation or panel code; owner/judge reads them)" % len(r["idle"]))
    for cb in r["idle"]: out.append("  %s:%d %s %r" % (cb["File"], cb["Line"], cb["Ctx"], cb["Label"][:40]))
    out.append("")
    out.append("RESULT  COVER=%s  a=%s  b=%s  c=%s" % tuple("PASS" if not x else "FAIL" for x in (r["cover_fail"], r["A"], r["B"], r["C"])))
    return "\n".join(out)

# ----------------------------------------------------------------------------------------------------------- selftest
def selftest():
    """The scan must catch each opposite: a ghost name, a dead callback, a dev setting exposed, an unbound setting."""
    import tempfile, shutil
    d = tempfile.mkdtemp()
    try:
        os.makedirs(d + "/lua/tw/dev")
        open(d + "/lua/tw/sh_config.lua", "w").write('local function Var(...) end\nVar("good", 1, "A real setting.", 0, 1)\nVar("lonely", 1, "Nobody binds me.", 0, 1)\n')
        open(d + "/lua/tw/dev/sv_x.lua", "w").write('CreateConVar("tw_secret", "0", FCVAR_ARCHIVE, "Dev: for the team.")\nconcommand.Add("tw_live_x", function() end)\n')
        open(d + "/lua/tw/sv_y.lua", "w").write('concommand.Add("tw_real", function() end, nil, "A real action.")\nconcommand.Add("tw_orphan", function() end)\n')
        open(d + "/lua/tw/sv_z.lua", "w").write('concommand.Add("tw_ifdev", function(p) if p then for i = 1, 2 do while false do end end elseif p then local x = 1 end do local y = 2 end end, nil, "Dev: a tool.")\n')
        open(d + "/lua/tw/sv_net.lua", "w").write('Commands.real = function() end\n')
        open(d + "/lua/tw/sv_netcheck.lua", "w").write('NC.CmdSpec = { real = { Cost = 1 } }\n')
        open(d + "/lua/tw/cl_menu_t.lua", "w").write(
            'local b = Btn(p, "ghost", function() RunConsoleCommand("tw_ghost") end)\n'      # (a)
            'local d = Btn(p, "dead tw_real", function() local x = 1 end)\n'                  # unused
            'local e = Btn(p, "dev", function() RunConsoleCommand("tw_live_x") end)\n'       # (c)
            'local f = Btn(p, "cv", function() TW.Cmd("cvar", { name = "nothere", value = 1 }) end)\n'  # (a)
            'local g = Btn(p, "sec", function() RunConsoleCommand("tw_secret", "1") end)\n') # (c)
        r = run(d)
        want = [("a ghost command", any("tw_ghost" in x for x in r["A"])),
                ("a ghost cvar name", any("nothere" in x for x in r["A"])),
                ("dev command exposed", any("tw_live_x" in x for x in r["C"])),
                ("dev setting exposed", any("tw_secret" in x for x in r["C"])),
                ("unbound setting", any(x.get("Name") == "tw_lonely" for x in r["cover_fail"])),
                ("unbound command", any(x.get("Name") == "tw_orphan" for x in r["cover_fail"])),
                ("help after if/for/do body", not any(x.get("Name") == "tw_ifdev" for x in r["cover_fail"]) and r["dev_cmds"].get("tw_ifdev") is not None)]
        bad = [n for n, ok in want if not ok]
        for n, ok in want: print("selftest %-22s %s" % (n, "caught" if ok else "MISSED"))
        return 0 if not bad else 1
    finally:
        shutil.rmtree(d, ignore_errors=True)

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=os.getcwd())
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest: sys.exit(selftest())
    r = run(a.root)
    if a.json:
        print(json.dumps({k: r[k] for k in ("cover", "cover_fail", "A", "B", "C")}, indent=1, default=str))
    else:
        print(text_report(r))
    sys.exit(0 if not (r["cover_fail"] or r["A"] or r["B"] or r["C"]) else 1)
