"""Scope-aware rename of Lua locals to the owner's naming scheme (dev/docs/EXTENDING.md "Naming").

  SCREAMING_SNAKE  constants                         (kept)
  PascalCase       state outside the current scope:  (kept) file-level locals, fields, globals, functions
  camelCase        variables in scope:               locals declared inside a function, parameters, loop variables

Only identifiers that resolve to a local or parameter declared inside a function are renamed; local functions,
file-level locals, fields (after . or :), table-constructor keys, globals, strings and comments are untouched.
A rename that would hit a Lua keyword, a global the file uses, or another local in the same function is skipped and
reported. Proof of safety: LuaJIT keeps local names only as debug info, so the instruction listing (`luajit -bl`, names and
comments removed) of the old and the new file must be identical; this tool checks that for every file it writes and
refuses to write otherwise.

Usage: python dev/tools/rename_locals.py [--check] FILE_OR_DIR...
"""
import os
import re
import subprocess
import sys
import tempfile

KEYWORDS = {"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if", "in", "local",
            "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"}
# Globals a camelCase local must never shadow (Lua + GMod libraries), besides the globals the file itself uses.
RESERVED = {"self", "table", "string", "math", "ents", "player", "util", "hook", "timer", "net", "file", "game", "bit",
            "type", "next", "pairs", "ipairs", "select", "error", "print", "tostring", "tonumber", "unpack", "vgui",
            "draw", "surface", "render", "cam", "gui", "input", "system", "engine", "physenv", "constraint", "coroutine",
            "debug", "os", "io", "jit", "concommand", "cvars", "list", "sound", "team", "undo", "cleanup", "duplicator",
            "navmesh", "ai", "scripted_ents", "weapons", "effects", "language", "steamworks", "http", "sql", "usermessage",
            "baseclass", "include", "require", "assert", "pcall", "xpcall", "rawget", "rawset", "rawequal", "setmetatable",
            "getmetatable", "collectgarbage", "load", "loadstring", "dofile", "module", "package", "color", "vector",
            "angle", "entity", "matrix", "frame", "panel", "msg", "msgn", "isstring", "isnumber", "istable", "isvalid"}
# In-function all-caps locals that really are constants (kept SCREAMING).
KEEP_CAPS = {"KMH", "ROW", "MU", "ACF", "SENT", "DRAG", "ETA"}
# Readable camelCase names for locals whose plain lowercase form would hide a global or keyword (list, type, ents...).
ALT = {"List": "items", "Type": "kind", "Msg": "message", "Next": "nextOne", "Self": "me", "Panel": "pnl",
       "Row": "rowPanel", "Bit": "bits", "Entity": "ent", "Min": "minimum", "Max": "maximum", "Random": "rnd",
       "Input": "inputValue", "Repeat": "repeats", "Ents": "entList", "Player": "ply", "OS": "osName", "At": "atTime",
       "Table": "tbl", "String": "str", "Error": "err", "File": "fileName", "Timer": "timerName", "Hook": "hookName",
       "Select": "selection", "End": "finish", "Then": "thenValue", "Function": "fn", "Not": "negated", "And": "both",
       "In": "inside", "Local": "localValue", "Return": "result", "Break": "stop", "Until": "untilTime"}
VALUE_END = {"NAME", "NUMBER", "STRING"}
VALUE_END_TEXT = {")", "]", "}", "end", "nil", "true", "false", "..."}
STMT_KW = {"local", "return", "if", "for", "while", "do", "end", "else", "elseif", "until", "repeat", "break", "goto"}


def tokenize(src):
    toks, i, n = [], 0, len(src)
    long_open = re.compile(r"\[(=*)\[")
    while i < n:
        c = src[i]
        if c in " \t\r\n":
            i += 1
            continue
        if src.startswith("--", i):
            m = long_open.match(src, i + 2)
            if m:
                close = "]" + m.group(1) + "]"
                j = src.find(close, m.end())
                i = n if j < 0 else j + len(close)
            else:
                j = src.find("\n", i)
                i = n if j < 0 else j
            continue
        m = long_open.match(src, i)
        if m:
            close = "]" + m.group(1) + "]"
            j = src.find(close, m.end())
            j = n if j < 0 else j + len(close)
            toks.append(("STRING", src[i:j], i, j))
            i = j
            continue
        if c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            toks.append(("STRING", src[i:j + 1], i, j + 1))
            i = j + 1
            continue
        if c.isalpha() or c == "_":
            j = i
            while j < n and (src[j].isalnum() or src[j] == "_"):
                j += 1
            w = src[i:j]
            toks.append(("KW" if w in KEYWORDS else "NAME", w, i, j))
            i = j
            continue
        if c.isdigit() or (c == "." and i + 1 < n and src[i + 1].isdigit()):
            m = re.compile(r"0[xX][0-9a-fA-F]+|(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?").match(src, i)
            j = m.end()
            toks.append(("NUMBER", src[i:j], i, j))
            i = j
            continue
        for op in ("...", "..", "==", "~=", "<=", ">=", "::"):
            if src.startswith(op, i):
                toks.append(("OP", op, i, i + len(op)))
                i += len(op)
                break
        else:
            toks.append(("OP", c, i, i + 1))
            i += 1
    return toks


def camel(name):
    if not name[:1].isupper():
        return None
    if "_" in name.strip("_") and name.upper() == name:
        return None  # SCREAMING_SNAKE constant
    if name.upper() == name:
        # In-function all-caps names are variables (T0, ID, NPC, BP, CX) unless listed as constants.
        return None if name in KEEP_CAPS else name.lower()
    k = 0
    while k < len(name) and name[k].isupper():
        k += 1
    if k == 1:
        return name[0].lower() + name[1:]
    return name[:k - 1].lower() + name[k - 1:]  # HPRatio -> hpRatio


class Decl:
    __slots__ = ("name", "in_func", "is_func", "new", "func_id")

    def __init__(self, name, in_func, is_func, func_id):
        self.name, self.in_func, self.is_func, self.func_id, self.new = name, in_func, is_func, func_id, None


def analyse(toks):
    """Resolves every NAME token: returns {token index: Decl} for locals, and the set of global names used."""
    scopes = [{}]          # each: name -> Decl
    func_depth = [0]       # functions open
    func_ids = [0]         # id of the innermost open function (0 = file level)
    next_func = [1]
    kinds = []             # block kinds parallel to scopes[1:]: "func", "block", "repeat"
    pending = []           # [ (names, decls, bracket_depth, block_depth) ] locals waiting for their statement end
    brackets = []          # open brackets: "(", "[", "{"
    saved_brackets = []    # the enclosing expression's brackets while inside a function body
    refs, globals_used = {}, set()
    pending_for = []       # [ (decls, block_depth) ] loop variables waiting for their `do`
    after_until = []       # repeat scopes to close at the end of the until expression

    def declare(name, is_func=False):
        d = Decl(name, func_depth[0] > 0, is_func, func_ids[-1])
        scopes[-1][name] = d
        return d

    def resolve(name):
        for s in reversed(scopes):
            if name in s:
                return s[name]
        return None

    def starts_statement(k):
        typ, text = toks[k][0], toks[k][1]
        if text == ";" or text == "::":
            return True
        if typ == "KW" and text in STMT_KW:
            return True
        prev = toks[k - 1] if k > 0 else None
        prev_ends = prev is not None and (prev[0] in VALUE_END or prev[1] in VALUE_END_TEXT)
        if prev_ends and (typ == "NAME" or text == "function"):
            return True
        return False

    def flush(k, final=False):
        while pending and (final or (len(brackets) == pending[-1][1] and len(scopes) == pending[-1][2] and starts_statement(k))):
            decls, _, _ = pending.pop()
            for d in decls:
                scopes[-1][d.name] = d
        while after_until and (final or (len(brackets) == after_until[-1][0] and starts_statement(k))):
            after_until.pop()
            scopes.pop()
            kinds.pop()

    i, n = 0, len(toks)
    while i < n:
        typ, text = toks[i][0], toks[i][1]
        flush(i)
        prev = toks[i - 1][1] if i > 0 else None
        if text == "local" and i + 1 < n and toks[i + 1][1] == "function":
            d = declare(toks[i + 2][1], is_func=True)
            refs[i + 2] = d
            i += 1  # the `function` token is handled next with the name already declared
            continue
        if text == "local":
            decls, j = [], i + 1
            while j < n and toks[j][0] == "NAME":
                d = Decl(toks[j][1], func_depth[0] > 0, False, func_ids[-1])
                refs[j] = d
                decls.append(d)
                j += 1
                if j < n and toks[j][1] == ",":
                    j += 1
                else:
                    break
            pending.append((decls, len(brackets), len(scopes)))
            i = j
            continue
        if text == "function":
            # optional name path (a reference), then parameters, then a function scope
            j = i + 1
            method = False
            if j < n and toks[j][0] == "NAME":
                if j not in refs:
                    d = resolve(toks[j][1])
                    if d:
                        refs[j] = d
                    else:
                        globals_used.add(toks[j][1])
                j += 1
                while j < n and toks[j][1] in (".", ":"):
                    method = method or toks[j][1] == ":"
                    j += 2
            assert toks[j][1] == "(", ("function without (", toks[j])
            # A function body is a new statement context: the brackets of the expression around it (a table
            # constructor, call arguments) do not apply inside, or `A, B = ...` there would look like table keys.
            saved_brackets.append(list(brackets))
            brackets.clear()
            scopes.append({})
            kinds.append("func")
            func_depth[0] += 1
            func_ids.append(next_func[0])
            next_func[0] += 1
            if method:
                declare("self")
            j += 1
            while toks[j][1] != ")":
                if toks[j][0] == "NAME":
                    refs[j] = declare(toks[j][1])
                j += 1
            i = j + 1
            continue
        if text == "for":
            names, j = [], i + 1
            while toks[j][0] == "NAME":
                names.append(j)
                j += 1
                if toks[j][1] == ",":
                    j += 1
                else:
                    break
            decls = []
            for k in names:
                d = Decl(toks[k][1], func_depth[0] > 0, False, func_ids[-1])
                refs[k] = d
                decls.append(d)
            pending_for.append((decls, len(scopes)))
            i = j
            continue
        if text == "do":
            scopes.append({})
            kinds.append("block")
            if pending_for and pending_for[-1][1] == len(scopes) - 1:
                for d in pending_for.pop()[0]:
                    scopes[-1][d.name] = d
            i += 1
            continue
        if text == "then":
            scopes.append({})
            kinds.append("block")
            i += 1
            continue
        if text in ("elseif", "else"):
            scopes.pop()
            kinds.pop()
            if text == "else":
                scopes.append({})
                kinds.append("block")
            i += 1
            continue
        if text == "repeat":
            scopes.append({})
            kinds.append("repeat")
            i += 1
            continue
        if text == "until":
            after_until.append((len(brackets),))
            i += 1
            continue
        if text == "end":
            kind = kinds.pop()
            scopes.pop()
            if kind == "func":
                func_depth[0] -= 1
                func_ids.pop()
                brackets[:] = saved_brackets.pop()
            i += 1
            continue
        if text in ("(", "[", "{"):
            brackets.append(text)
        elif text in (")", "]", "}"):
            brackets.pop()
        if typ == "NAME" and i not in refs:
            field = prev in (".", ":") or prev == "::" or (i > 0 and toks[i - 1][1] == "goto")
            key = brackets and brackets[-1] == "{" and prev in ("{", ",", ";") and i + 1 < n and toks[i + 1][1] == "="
            if not field and not key:
                d = resolve(text)
                if d:
                    refs[i] = d
                else:
                    globals_used.add(text)
        i += 1
    flush(n, final=True)
    return refs, globals_used


def rename(src):
    toks = tokenize(src)
    refs, globals_used = analyse(toks)
    decls = {}
    for d in refs.values():
        decls[id(d)] = d
    by_func = {}
    for d in decls.values():
        by_func.setdefault(d.func_id, set()).add(d.name)
    skipped = []
    # Every name the file already uses as a variable (any scope), and which originals would share each new name: a new
    # name may not equal an existing one (it could capture a reference in a nested function), and two different
    # originals may not merge into one name.
    used = {d.name for d in decls.values()} | globals_used
    sources = {}
    for d in decls.values():
        new = camel(d.name) if d.in_func and not d.is_func and d.name != "self" else None
        if new and new != d.name:
            sources.setdefault(new, set()).add(d.name)
    for d in decls.values():
        if not d.in_func or d.is_func or d.name == "self":
            continue
        new = camel(d.name)
        if not new or new == d.name:
            continue
        def clashes(name):
            return (name in KEYWORDS or name in used or name.lower() in RESERVED or name in by_func.get(d.func_id, ())
                    or len(sources.get(name, ())) > 1)
        if clashes(new):
            picked = None
            for alt in (ALT.get(d.name), new + "Value"):
                if alt and sources.get(alt) == {d.name}:  # the same original already took it: one name everywhere
                    picked = alt
                    break
                if alt and not clashes(alt) and alt not in sources:
                    picked = alt
                    break
            if picked:
                sources[picked] = {d.name}
                used.add(picked)
                d.new = picked
                continue
            skipped.append((d.name, new))
            continue
        d.new = new
    out, last = [], 0
    for k, d in refs.items():
        pass
    edits = sorted((toks[k][2], toks[k][3], d.new) for k, d in refs.items() if d.new)
    for s, e, new in edits:
        out.append(src[last:s])
        out.append(new)
        last = e
    out.append(src[last:])
    return "".join(out), len(edits), skipped


def stripped_bytecode(path_or_src, is_src=False):
    """The program as LuaJIT compiles it, without names: every instruction with its operands (registers, constant and
    upvalue slots, jumps), source names and comments removed. Two sources whose locals differ only in name list the
    same; a reference resolved to a different variable does not (MOV vs GGET, another slot). Stripped binary bytecode is
    not used: renaming a local can reorder the stored key order of a constant table template (LuaJIT interns local
    names while parsing), which changes only pairs() order on literal tables, never their contents."""
    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "in.lua")
        if is_src:
            with open(src, "w", encoding="utf-8", newline="") as f:
                f.write(path_or_src)
        else:
            src = path_or_src
        r = subprocess.run(["luajit", "-bl", src], capture_output=True, text=True)
        if r.returncode != 0:
            return None, r.stderr
        lines = []
        for line in r.stdout.splitlines():
            if line.startswith("-- BYTECODE --"):
                lines.append("--")
                continue
            lines.append(re.sub(r"\s+", " ", line.split(";")[0]).strip())
        return chr(10).join(lines), ""


def main():
    unknown = [a for a in sys.argv[1:] if a.startswith("--") and a not in ("--check", "--gate")]
    if unknown:
        # This tool rewrites files in place, so a mistyped "preview" flag must not fall through to a write
        sys.exit("unknown option(s): " + " ".join(unknown) + "; use --check for a read-only run")
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    check_only = "--check" in sys.argv
    files = []
    for a in args:
        if os.path.isdir(a):
            for root, _, names in os.walk(a):
                files += [os.path.join(root, x) for x in names if x.endswith(".lua")]
        else:
            files.append(a)
    total, bad = 0, 0
    for path in sorted(files):
        with open(path, encoding="utf-8", newline="") as f:
            src = f.read()
        try:
            new, count, skipped = rename(src)
        except Exception as e:  # noqa: BLE001 - report the file, keep going
            bad += 1
            print(f"FAILED  {path}: {e!r}")
            continue
        if count == 0:
            continue
        before, err = stripped_bytecode(path)
        after, err2 = stripped_bytecode(new, is_src=True)
        if before is None or after is None or before != after:
            bad += 1
            print(f"REFUSED {path}: compiled program differs ({err or err2 or 'changed'})")
            continue
        total += count
        print(f"{'would rename' if check_only else 'renamed'} {count:5d} in {path}" + (f"; kept {len(skipped)} (clash): " + ", ".join(sorted({a + '->' + b for a, b in skipped}))[:300] if skipped else ""))
        if not check_only:
            with open(path, "w", encoding="utf-8", newline="") as f:
                f.write(new)
    print(f"total {total} identifier uses {'to rename' if check_only else 'renamed'}; {bad} file(s) refused")
    if "--gate" in sys.argv:  # check.py: the code already follows the scheme
        return 1 if (total or bad) else 0
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
