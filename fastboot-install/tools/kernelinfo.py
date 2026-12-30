# Read the build settings and every exported function's fingerprint (CRC) out of the project's kernel file.
# usage: kernelinfo.py KERNEL CONFIG_OUT SYMVERS_OUT
import lzma, struct, sys, zlib
k = open(sys.argv[1], 'rb').read()
s = (k[0x1F1] + 1) * 512 + struct.unpack_from('<I', k, 0x248)[0]
v = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(k[s:s + struct.unpack_from('<I', k, 0x24C)[0]])
assert v[:4] == b'\x7fELF', 'unexpected kernel format'
c = zlib.decompressobj(31).decompress(v[v.index(b'IKCFG_ST') + 8:])
open(sys.argv[2], 'wb').write(c)
i = v.index(b'Linux version '); print(v[i:i + 60].split(b' (')[0].decode())

shoff, = struct.unpack_from('<Q', v, 0x28); es, n, si = struct.unpack_from('<HHH', v, 0x3A)
S = [struct.unpack_from('<IIQQQQIIQQ', v, shoff + i * es) for i in range(n)]
text = lambda o: v[o:v.index(b'\0', o)].decode()
sec = {text(S[si][4] + x[0]): x for x in S}
def off(addr):
    for x in S:
        if x[3] and x[1] != 8 and x[3] <= addr < x[3] + x[5]: return addr - x[3] + x[4]
out = {}
for a, b in (('__ksymtab', '__kcrctab'), ('__ksymtab_gpl', '__kcrctab_gpl')):
    if a not in sec: continue
    t, c = sec[a], sec[b]
    for i in range(t[5] // 12):   # entry: value, name, namespace; each relative to its own address
        rel, = struct.unpack_from('<i', v, t[4] + i * 12 + 4)
        out[text(off(t[3] + i * 12 + 4 + rel))] = struct.unpack_from('<I', v, c[4] + i * 4)[0]
assert 'module_layout' in out, 'no fingerprints found'
open(sys.argv[3], 'w').write(''.join(f'0x{y:08x}\t{x}\tvmlinux\tEXPORT_SYMBOL_GPL\t\n' for x, y in sorted(out.items())))
print(len(out), 'fingerprints')
