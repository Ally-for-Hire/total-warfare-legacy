"""Offline writer for AdvDupe2 v5 dupe files: the inverse of ad2_decode.py, for the chassis generator (ARSENAL A11).

Writes the same tag stream ad2_decode.Reader reads (AdvDupe2 sh_codec.lua, write5): a table met a second time is a
back-reference to its first appearance, Python lists are arrays (tag 254), dicts are tables (tag 255), numbers are
doubles. Prop2Mesh part lists use the same compression as the dupe body (GMod util.Compress: an LZMA "alone" stream
whose header carries the real uncompressed size), keyed by the CRC32 of the compressed bytes (checked on lt85).

    python dev/tools/ad2_encode.py --roundtrip <pack-root>   # decode, re-encode, decode again: every dupe identical
"""
import json, lzma, pathlib, struct, sys, zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ad2_decode  # noqa: E402  (the reader is the oracle)


class Writer:
    def __init__(self, key_tables=None):
        self.out, self.seen, self.key_tables = bytearray(), {}, key_tables or {}

    def string(self, s):
        b = s.encode("latin-1")
        if len(b) == 0:
            self.out.append(0)
        elif len(b) <= 245:
            self.out.append(len(b))
            self.out += b
        else:
            self.out.append(248)
            self.out += struct.pack("<I", len(b)) + b

    def write(self, v):
        if isinstance(v, bool):
            self.out.append(253 if v else 252)
        elif isinstance(v, str):
            self.string(v)
        elif isinstance(v, ad2_decode.Ang):
            self.out.append(249)
            self.out += struct.pack("<3d", *v)
        elif isinstance(v, ad2_decode.Vec):
            self.out.append(250)
            self.out += struct.pack("<3d", *v)
        elif isinstance(v, (int, float)):
            self.out.append(251)
            self.out += struct.pack("<d", float(v))
        elif isinstance(v, (list, dict)):
            ref = self.seen.get(id(v))
            if ref is not None:
                self.out.append(247)
                self.out += struct.pack("<h", ref)
                return
            self.seen[id(v)] = len(self.seen) + 1
            if isinstance(v, list):
                self.out.append(254)
                for item in v:
                    self.write(item)
            else:
                self.out.append(255)
                for key, item in v.items():
                    if isinstance(key, tuple):
                        if key not in self.key_tables:
                            raise ValueError("a table used as a key, with no table to write back")
                        key = self.key_tables[key]
                    self.write(key)
                    self.write(item)
            self.out.append(246)
        elif v is None:
            raise ValueError("nil has no value encoding")
        else:
            raise TypeError(f"cannot encode {type(v).__name__}")


def compress(data):
    """GMod util.Compress: LZMA alone, the 8-byte size field holding the real length (Python writes 'unknown')."""
    packed = bytearray(lzma.compress(data, format=lzma.FORMAT_ALONE))
    packed[5:13] = struct.pack("<Q", len(data))
    return bytes(packed)


def readable(raw):
    """Our file with its size field set back to 'unknown', so Python's liblzma reads it: liblzma refuses a known size
    followed by an end marker, which the LZMA SDK in GMod (stops at the known size) accepts. Live paste is the check."""
    end = raw.index(b"") + 2
    return raw[:end + 5] + bytes([255]) * 8 + raw[end + 13:]


def body(dupe, key_tables=None):
    w = Writer(key_tables)
    w.write(dupe)
    return bytes(w.out)


def encode(dupe, info, key_tables=None):
    """A complete AD2 v5 file: header, info block, compressed body."""
    head = b"AD2F" + bytes([5]) + b"\n"
    block = "".join(f"{k}\x01{v}\x01" for k, v in info.items()).encode("latin-1") + b"\x02"
    return head + block + b"\n" + compress(body(dupe, key_tables))


def p2m_partlist(parts):
    """A Prop2Mesh part list (model parts: {prop, pos "[x y z]", ang "{p y r}"}) -> (crc key, blob string)."""
    blob = compress(json.dumps(parts, separators=(",", ":")).encode("latin-1"))
    return str(zlib.crc32(blob)), blob.decode("latin-1")


def roundtrip(root):
    files = sorted(p for p in pathlib.Path(root).rglob("*.txt") if p.name not in ("pack.txt", "schema.txt"))
    bad = 0
    for p in files:
        raw = p.read_bytes()
        dupe, info, _ = ad2_decode.decode(raw)
        keys = ad2_decode.decode.key_tables
        again = encode(dupe, info, keys)
        same_body = body(dupe, keys) == ad2_decode.body_of(raw)
        dupe2, info2, _ = ad2_decode.decode(readable(again))
        same = same_body and info2 == info and body(dupe2, ad2_decode.decode.key_tables) == body(dupe, keys)
        bad += not same
        print(f"{'ok  ' if same else 'DIFF'} {p.parent.name}/{p.name}")
    print(f"{len(files) - bad} of {len(files)} round-trip byte-identical, {bad} differ")
    return bad == 0


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--roundtrip":
        sys.exit(0 if roundtrip(sys.argv[2]) else 1)
    sys.exit(__doc__)
