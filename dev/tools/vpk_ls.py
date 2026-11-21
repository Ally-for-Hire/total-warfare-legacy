"""List files in a Valve VPK directory file (v1/v2) whose path contains any given substring. Read-only.

Usage: python dev/tools/vpk_ls.py <x_dir.vpk> <substring> [...]  (used to verify HL2 sound/material paths, dev/docs/AMBIENCE.md)"""
import struct, sys


def read_cstr(f):
    b = bytearray()
    while True:
        c = f.read(1)
        if not c or c == b"\0":
            return b.decode("latin-1")
        b += c


def list_vpk(path):
    out = []
    with open(path, "rb") as f:
        sig, ver = struct.unpack("<II", f.read(8))
        assert sig == 0x55AA1234, "not a vpk"
        f.read(4 if ver == 1 else 20)  # tree size (+ v2 extra header)
        while True:
            ext = read_cstr(f)
            if not ext:
                break
            while True:
                d = read_cstr(f)
                if not d:
                    break
                while True:
                    name = read_cstr(f)
                    if not name:
                        break
                    crc, pre, arch, off, ln, term = struct.unpack("<IHHIIH", f.read(18))
                    f.read(pre)
                    out.append(("" if d == " " else d + "/") + name + "." + ext)
    return out


if __name__ == "__main__":
    files = list_vpk(sys.argv[1])
    for pat in sys.argv[2:]:
        for p in files:
            if pat in p:
                print(p)
