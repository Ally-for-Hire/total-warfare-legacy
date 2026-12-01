"""Offline reader for AdvDupe2 v5 dupe files: the reference oracle for TW's own Lua decoder.

Container: "AD2F" + revision byte + "\\n" + info block ("key\\1value\\1" pairs ending "\\2") + "\\n" + LZMA payload.
Payload (after LZMA): one value, tag-byte encoded (AdvDupe2 sh_codec.lua, read5):
  0 empty string | 1-245 string of that length | 246 nil / end of table | 247 table back-reference (i16)
  248 long string (u32 length) | 249 Angle (3 doubles) | 250 Vector (3 doubles) | 251 double
  252 false | 253 true | 254 array (values until 246) | 255 table (key, value pairs until 246)

    python dev/tools/ad2_decode.py <file.txt>            # summary of one dupe
    python dev/tools/ad2_decode.py --all <pack-root>     # summary of every dupe under a folder
    python dev/tools/ad2_decode.py <file.txt> --shape    # key structure of one entity per class
"""
import collections, lzma, math, pathlib, struct, sys

END = object()  # tag 246: nil / terminator


class Vec(tuple):
    pass


class Ang(tuple):
    pass


class Reader:
    def __init__(self, data):
        self.d, self.i, self.tables, self.table_keys = data, 0, [], 0
        self.key_tables = {}  # placeholder key -> the table it stands for (ad2_encode.py writes it back)

    def take(self, n):
        if self.i + n > len(self.d):
            raise ValueError("unexpected end of data")
        b = self.d[self.i:self.i + n]
        self.i += n
        return b

    def read(self):
        t = self.take(1)[0]
        if t == 0:
            return ""
        if t <= 245:
            return self.take(t).decode("latin-1")
        if t == 246:
            return END
        if t == 247:
            return self.tables[struct.unpack("<h", self.take(2))[0] - 1]
        if t == 248:
            return self.take(struct.unpack("<I", self.take(4))[0]).decode("latin-1")
        if t == 249:
            return Ang(struct.unpack("<3d", self.take(24)))
        if t == 250:
            return Vec(struct.unpack("<3d", self.take(24)))
        if t == 251:
            n = struct.unpack("<d", self.take(8))[0]
            # -0.0 stays a float: as an int it would lose its sign (ad2_encode.py writes the value back)
            negative_zero = n == 0 and math.copysign(1.0, n) < 0
            return int(n) if n == int(n) and abs(n) < 1e15 and not negative_zero else n
        if t in (252, 253):
            return t == 253
        if t == 254:
            arr = []
            self.tables.append(arr)
            while (v := self.read()) is not END:
                arr.append(v)
            return arr
        if t == 255:
            tab = {}
            self.tables.append(tab)
            while (k := self.read()) is not END:
                v = self.read()
                if isinstance(k, (dict, list)):  # Lua allows table keys; Python does not
                    self.table_keys += 1
                    self.key_tables[("<table key>", self.table_keys)] = k
                    k = ("<table key>", self.table_keys)
                tab[k] = None if v is END else v
            return tab
        raise ValueError(f"no deserializer for tag {t} at byte {self.i - 1}")


def body_of(raw):
    """The decompressed payload bytes (what TW's Lua decoder reads) of a v5 file."""
    end = raw.index(b"")
    return lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(raw[end + 2:])


def decode(raw):
    if raw[:4] != b"AD2F":
        raise ValueError("not an AdvDupe2 file")
    rev = raw[4]
    if rev != 5:
        raise ValueError(f"codec revision {rev} not supported (only 5)")
    end = raw.index(b"\x02")
    info = {}
    parts = raw[6:end].decode("latin-1").split("\x01")
    for k, v in zip(parts[0::2], parts[1::2]):
        info[k] = v
    payload = raw[end + 2:]
    body = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(payload)
    r = Reader(body)
    dupe = r.read()
    decode.table_keys, decode.key_tables = r.table_keys, r.key_tables
    if r.i != len(body):
        raise ValueError(f"{len(body) - r.i} trailing bytes after the dupe table")
    return dupe, info, len(body)


def shape(v, depth=0, maxdepth=3):
    if isinstance(v, dict) and depth < maxdepth:
        return {k: shape(x, depth + 1, maxdepth) for k, x in list(v.items())[:40]}
    if isinstance(v, list):
        return f"list[{len(v)}]"
    if isinstance(v, (Vec, Ang)):
        return type(v).__name__
    return type(v).__name__ if not isinstance(v, str) else f"str({v[:24]!r})"


def vals(x):
    return list(x.values()) if isinstance(x, dict) else list(x or [])


def items(x):
    return list(x.items()) if isinstance(x, dict) else list(enumerate(x or []))


def summary(path):
    dupe, info, size = decode(path.read_bytes())
    ents, cons = dupe["Entities"], dupe.get("Constraints", {})
    cls = collections.Counter(e.get("Class") for e in vals(ents))
    ctype = collections.Counter(c.get("Type") for c in vals(cons))
    mods = collections.Counter(m for e in vals(ents) for m in (e.get("EntityMods") or {}))
    return {"file": path.name, "ents": len(ents), "cons": len(cons), "bytes": size, "classes": cls,
            "constraints": ctype, "mods": mods, "top_keys": sorted(dupe), "head": dupe.get("HeadEnt"),
            "dupe": dupe, "info": info, "table_keys": decode.table_keys}


def main(argv):
    if not argv:
        sys.exit(__doc__)
    if argv[0] == "--all":
        tot_c, tot_k, tot_m = collections.Counter(), collections.Counter(), collections.Counter()
        files = sorted(p for p in pathlib.Path(argv[1]).rglob("*.txt") if p.name not in ("pack.txt", "schema.txt"))
        for p in files:
            s = summary(p)
            tot_c.update(s["classes"]), tot_k.update(s["constraints"]), tot_m.update(s["mods"])
            print(f"{p.parent.name}/{s['file']}: {s['ents']} ents, {s['cons']} constraints, {s['bytes']} bytes, table-keys {s['table_keys']}")
        print(f"\n{len(files)} dupes decoded.\nclasses: {dict(tot_c.most_common())}")
        print(f"constraint types: {dict(tot_k)}\nentity modifiers: {dict(tot_m)}")
        return
    s = summary(pathlib.Path(argv[0]))
    print({k: v for k, v in s.items() if k not in ("dupe", "classes", "constraints", "mods")})
    print("classes:", dict(s["classes"]), "\nconstraints:", dict(s["constraints"]), "\nmods:", dict(s["mods"]))
    if "--shape" in argv:
        seen = set()
        for i, e in items(s["dupe"]["Entities"]):
            if e["Class"] not in seen:
                seen.add(e["Class"])
                print(f"\n[{i}] {e['Class']}:", shape(e))


if __name__ == "__main__":
    main(sys.argv[1:])
