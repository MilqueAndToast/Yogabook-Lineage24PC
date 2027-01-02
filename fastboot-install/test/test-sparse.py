"""Check sparse format rejection and replay without allocating a large disk image."""
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

split = Path(__file__).resolve().parents[1] / 'tools/split_sparse.py'
block = 4096
gap = (1 << 30) // block + 1
header = struct.pack('<IHHHHIIII', 0xED26FF3A, 1, 0, 28, 12, block, gap + 2, 3, 0)
raw = struct.pack('<HHII', 0xCAC1, 0, 1, 12 + block)
skip = struct.pack('<HHII', 0xCAC3, 0, gap, 12)
first = b'A' * block
last = b'B' * block
image = header + raw + first + skip + raw + last

with tempfile.TemporaryDirectory() as tmp:
    w = Path(tmp)
    with (w/'raw').open('wb') as f:
        f.write(first)
        f.seek(gap * block, 1)
        f.write(last)

    def replay(data, valid=False):
        (w/'input').write_bytes(data)
        result = subprocess.run([sys.executable, '-I', split, 'input', 'raw', 'pieces'],
                                cwd=w, timeout=10, capture_output=True, text=True)
        if (result.returncode == 0) != valid:
            raise AssertionError((result.stdout, result.stderr))

    for bad in (image[:-1], image[:29], image + b'0', bytes(4) + image[4:],
                image[:36] + bytes(4) + image[40:], image[:-1] + b'C',
                image.replace(skip, struct.pack('<HHII', 0xCAC3, 0, gap-1, 12))):
        replay(bad)
    replay(image, True)
    piece = (w/'pieces/part-01.simg').read_bytes()
    assert piece[40:40+block] == first and piece[-block:] == last
    assert struct.unpack_from('<HHII', piece, 40 + block) == (0xCAC3, 0, gap - 1, 12)
    assert struct.unpack_from('<HHII', piece, 52 + block) == (0xCAC3, 0, 1, 12)
    print('Sparse header, truncation, replay, long skip and retry checks passed')
