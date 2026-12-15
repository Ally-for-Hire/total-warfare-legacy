"""Offline reader and survey for AdvDupe2 files (revisions 4 and 5).

Credit: AdvDupe2 (https://github.com/wiremod/advdupe2), Copyright the AdvDupe2 authors, Apache License 2.0. The format
follows lua/tw/sv_dupecodec.lua (TW's reader written after AdvDupe2's decoder); revision 4 differs in two places: tag 0
ends a table, and tag 248 is a string ended by a zero byte.

Read-only; for studying builds (dev/docs/BUILDS_ARCHIVE.md). Usage:
    python dev/tools/ad2read.py <dupe or folder> ...      one line per dupe: entities, props, parented, families
"""
import collections, glob, lzma, os, struct, sys

END = object()

class Vec(tuple): pass
class Ang(tuple): pass

def parse(raw):
    if raw[:4] != b"AD2F": raise ValueError("not AD2")
    rev = raw[4]
    if rev not in (4, 5): raise ValueError(f"revision {rev}")
    cut = raw.index(b"\x02", 6)
    parts = raw[6:cut].split(b"\x01")
    info = {parts[i].decode('latin1'): parts[i+1].decode('latin1') for i in range(0, len(parts) - 1, 2)}
    body = lzma.decompress(raw[cut + 2:], format=lzma.FORMAT_ALONE)
    if len(body) > 64e6: raise ValueError("too big")
    info['_rev'] = rev
    return info, body

def read(body, rev=5):
    pos = 0; tables = []
    def rd():
        nonlocal pos
        tag = body[pos]; pos += 1
        if tag == 0: return END if rev == 4 else ""
        if tag <= 245:
            s = body[pos:pos+tag]; pos += tag; return s.decode('latin1')
        if tag == 246: return END
        if tag == 251:
            v = struct.unpack_from('<d', body, pos)[0]; pos += 8; return v
        if tag == 253: return True
        if tag == 252: return False
        if tag in (254, 255):
            if tag == 254:
                t = []; tables.append(t)
                while True:
                    v = rd()
                    if v is END: break
                    t.append(v)
                return t
            t = {}; tables.append(t)
            while True:
                k = rd()
                if k is END: break
                v = rd()
                if v is not END:
                    try: t[k] = v
                    except TypeError: t[str(k)] = v
            return t
        if tag in (249, 250):
            x, y, z = struct.unpack_from('<ddd', body, pos); pos += 24
            return Vec((x, y, z)) if tag == 250 else Ang((x, y, z))
        if tag == 248 and rev == 4:
            n = body.index(b"\x00", pos) - pos
            s = body[pos:pos+n]; pos += n + 1; return s.decode('latin1')
        if tag == 248:
            n = struct.unpack_from('<I', body, pos)[0]; pos += 4
            s = body[pos:pos+n]; pos += n; return s.decode('latin1')
        if tag == 247:
            i = struct.unpack_from('<h', body, pos)[0]; pos += 2
            return tables[i - 1] if i - 1 < len(tables) else tables[i]
        raise ValueError(f"tag {tag}")
    import sys; sys.setrecursionlimit(10000)
    return rd()

def decode(raw):
    info, body = parse(raw)
    return read(body, info['_rev']), info

def family(model):
    m = (model or '').lower()
    for prefix, name in (('models/sprops/', 'sprops'), ('models/hunter/', 'phx'), ('models/props_phx/', 'phx'),
                         ('models/props_', 'hl2'), ('models/items/', 'hl2'), ('models/holograms/', 'holo')):
        if m.startswith(prefix): return name
    return 'other'

def survey(path):
    d, info = decode(open(path, 'rb').read())
    ents = d.get('Entities', {})
    ents = [e for e in (ents.values() if isinstance(ents, dict) else ents) if isinstance(e, dict)]
    props = [e for e in ents if e.get('Class') == 'prop_physics']
    parented = sum(1 for e in props if isinstance(e.get('BuildDupeInfo'), dict) and e['BuildDupeInfo'].get('DupeParentID') is not None)
    fams = collections.Counter(family(e.get('Model')) for e in props)
    return f"{os.path.basename(path)[:40]:40s} {info.get('date', '')[:17]:17s} ents {len(ents):4d} props {len(props):4d} parented {parented:4d} {dict(fams.most_common(4))}"

if __name__ == '__main__':
    for arg in sys.argv[1:]:
        files = glob.glob(os.path.join(arg, '**', '*.txt'), recursive=True) if os.path.isdir(arg) else [arg]
        for f in sorted(files):
            try: print(survey(f))
            except Exception as e: print(f"{os.path.basename(f)[:40]:40s} unreadable: {e}")
