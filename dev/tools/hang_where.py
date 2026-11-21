# Prints each thread's instruction pointer as module+offset from minidumps written by dev/tools/hang_dump.ps1 (dev/docs/HANG.md).
# lua_shared.dll on the main thread in repeated dumps = Lua spin; vphysics.dll = physics stall.
import struct, sys
def rd(f, off, n): f.seek(off); return f.read(n)
for path in sys.argv[1:]:
    f = open(path, 'rb')
    sig, ver, nstreams, dirrva = struct.unpack('<4sIII', rd(f, 0, 16))
    streams = {}
    for i in range(nstreams):
        t, size, rva = struct.unpack('<III', rd(f, dirrva + 12 * i, 12)); streams[t] = (size, rva)
    arch = struct.unpack('<H', rd(f, streams[7][1], 2))[0]  # 0 = x86, 9 = amd64
    mods = []
    size, rva = streams[4]; n = struct.unpack('<I', rd(f, rva, 4))[0]
    for i in range(n):
        m = rd(f, rva + 4 + 108 * i, 108)
        base, msize = struct.unpack('<QI', m[:12]); namerva = struct.unpack('<I', m[20:24])[0]
        ln = struct.unpack('<I', rd(f, namerva, 4))[0]
        name = rd(f, namerva + 4, ln).decode('utf-16le').split(chr(92))[-1]
        mods.append((base, msize, name))
    size, rva = streams[3]; n = struct.unpack('<I', rd(f, rva, 4))[0]
    out = []
    for i in range(n):
        t = rd(f, rva + 4 + 48 * i, 48)
        tid = struct.unpack('<I', t[:4])[0]; ctxsize, ctxrva = struct.unpack('<II', t[40:48])
        ctx = rd(f, ctxrva, ctxsize)
        ip = struct.unpack('<I', ctx[0xB8:0xBC])[0] if arch == 0 else struct.unpack('<Q', ctx[0xF8:0x100])[0]
        mod = next((f"{nm}+0x{ip - b:x}" for b, s, nm in mods if b <= ip < b + s), f"?0x{ip:x}")
        out.append(f"t{tid}:{mod}")
    print(path.split('/')[-1], 'arch', arch, '|', ' '.join(out[:12]))
