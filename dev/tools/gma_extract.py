"""Extract a Garry's Mod .gma addon archive into a folder (format: GMAD v1-3). Hostile-input safe: paths are
normalised and must stay inside the target; sizes are bounded.

    python dev/tools/gma_extract.py <file.gma> <out-dir>
"""
import pathlib, struct, sys

MAX_FILE = 600 * 1024 * 1024


def cstr(b, pos):
    end = b.index(b"\0", pos)
    return b[pos:end].decode("utf-8", "replace"), end + 1


def extract(gma, out):
    b = pathlib.Path(gma).read_bytes()
    if b[:4] != b"GMAD":  # Workshop "_legacy.bin" packages are the same archive, LZMA-compressed
        import lzma
        try:  # a decompressor object: lzma.decompress rejects the few bytes these packages carry after the stream
            b = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(b)
        except lzma.LZMAError:
            b = b""
    if b[:4] != b"GMAD":
        raise ValueError("not a GMA file")
    ver = b[4]
    pos = 5 + 8 + 8  # version, steamid, timestamp
    if ver > 1:
        while True:
            s, pos = cstr(b, pos)
            if not s:
                break
    for _ in range(3):  # name, description, author
        _, pos = cstr(b, pos)
    pos += 4  # addon version
    entries = []
    while True:
        (idx,) = struct.unpack_from("<I", b, pos)
        pos += 4
        if idx == 0:
            break
        name, pos = cstr(b, pos)
        size, crc = struct.unpack_from("<qI", b, pos)
        pos += 12
        entries.append((name, size))
    out = pathlib.Path(out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    n = 0
    for name, size in entries:
        rel = pathlib.PurePosixPath(name.replace("\\", "/"))
        data = b[pos:pos + size]
        pos += size
        if size < 0 or size > MAX_FILE or rel.is_absolute() or ".." in rel.parts:
            continue
        dst = (out / rel).resolve()
        if out not in dst.parents:
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(data)
        n += 1
    return n


if __name__ == "__main__":
    print(extract(sys.argv[1], sys.argv[2]), "files")
