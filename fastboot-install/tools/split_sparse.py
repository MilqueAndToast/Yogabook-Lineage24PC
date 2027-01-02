# Split a sparse image into self-contained pieces for the tablet's old bootloader.
# No jump is longer than 1 GiB, so a 32-bit position calculation cannot wrap around, and every piece is
# played back the way that bootloader would and compared with the original.
# usage: split_sparse.py SPARSE.img RAW.img OUT_DIR
import glob, os, struct, sys
src, raw, out = sys.argv[1:4]
LIMIT = 200 << 20; MAXSKIP = 1 << 30
H = '<IHHHHIIII'; C = '<HHII'
def read_chunk(stream, count):
    block = stream.read(count)
    if len(block) != count:
        sys.exit('truncated sparse data')
    return block

f = open(src, 'rb'); magic, major, minor, hs, cs, bs, blocks, n, _ = struct.unpack(H, f.read(28))
if (magic, major, minor, hs, cs) != (0xED26FF3A, 1, 0, 28, 12) or not bs or LIMIT % bs or MAXSKIP % bs:
    sys.exit('unsupported sparse header')
if not blocks or blocks * bs != os.path.getsize(raw):
    sys.exit('wrong expanded size')
data = []; pos = 0                                    # (destination, file offset, length)
for i in range(n):
    t, _, cnt, tot = struct.unpack(C, f.read(12))
    if not cnt or tot != cs + (cnt * bs if t == 0xCAC1 else 0):
        sys.exit('invalid sparse chunk size')
    if t == 0xCAC1: data.append((pos, f.tell(), cnt * bs))
    elif t != 0xCAC3: sys.exit(f'unexpected chunk {t:#x}')
    f.seek(tot - cs, 1); pos += cnt * bs
if not data or pos != blocks * bs or f.tell() != os.path.getsize(src):
    sys.exit('incomplete or trailing sparse data')
total = pos
pieces = [[]]; room = LIMIT
for d, o, l in data:
    while l:
        if room == 0: pieces.append([]); room = LIMIT
        k = min(l, room); pieces[-1].append((d, o, k)); d += k; o += k; l -= k; room -= k
os.makedirs(out, exist_ok=True)
for old in glob.glob(out + '/part-*.simg'): os.remove(old)
for i, p in enumerate(pieces, 1):
    ch = []; at = 0
    def skip(to):
        global at
        while at < to: k = min(MAXSKIP, to - at); ch.append((0xCAC3, k, None)); at += k
    for d, o, l in p: skip(d); ch.append((0xCAC1, l, o)); at += l
    skip(total)
    with open(f'{out}/part-{i:02d}.simg', 'wb') as w:
        w.write(struct.pack(H, 0xED26FF3A, 1, 0, 28, 12, bs, blocks, len(ch), 0))
        for t, l, o in ch:
            w.write(struct.pack(C, t, 0, l // bs, 12 + (l if o is not None else 0)))
            if o is not None:
                f.seek(o); left = l
                while left: b = read_chunk(f, min(left, 8 << 20)); w.write(b); left -= len(b)

files = sorted(glob.glob(out + '/part-*.simg')); r = open(raw, 'rb'); bad = 0; cover = []
for name in files:
    g = open(name, 'rb'); _, _, _, _, c, b, bl, cnt, _ = struct.unpack(H, g.read(28)); at = 0
    for _ in range(cnt):
        t, _, k, tot = struct.unpack(C, g.read(12)); l = k * b
        if t == 0xCAC3: at += l & 0xFFFFFFFF; continue
        left = l; r.seek(at); same = True
        while left:
            x = read_chunk(g, min(left, 8 << 20)); same &= (r.read(len(x)) == x); left -= len(x)
        cover.append((at, at + l)); at += l; bad += not same
    bad += at != total
want = sum(l for _, _, l in data); got = sum(b - a for a, b in cover); cover.sort()
over = sum(1 for x, y in zip(cover, cover[1:]) if y[0] < x[1])
print(f'{len(files)} pieces; playback check: {bad} wrong, {over} overlaps, {got} of {want} bytes')
sys.exit(bool(bad or over or got != want))
