"""Exercise preparation with synthetic GPT mirrors, EFI variables and a dummy FAT loader."""
import hashlib
import io
from pathlib import Path
import struct
import subprocess
import tarfile
import tempfile
import zlib

here = Path(__file__).resolve().parents[1]


def sha(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def manifest(folder, files):
    return ''.join(f'{sha(folder / file)}  {file}\n' for file in files)


def fixtures(b):
    entries = bytearray(128 * 128)
    files = []
    lba = 2048
    for i in range(1, 15):
        name = {1: 'android_bootloader', 2: 'android_bootloader2', 13: 'android_system',
                14: 'android_data'}.get(i, f'example{i}')
        sectors = {1: 8192, 2: 204800, 14: 111044608}.get(i, 1)
        struct.pack_into('<16s16sQQQ72s', entries, (i-1)*128, b'type', bytes([i]), lba,
                         lba+sectors-1, 0, name.encode('utf-16le'))
        lba += sectors
        if i < 14:
            files.append(f'p{i}-{name}.img')
            with (b / files[-1]).open('wb') as f:
                f.truncate(sectors * 512)
    last = lba + 33

    def header(current, other, base):
        h = bytearray(struct.pack('<8sIIIIQQQQ16sQIII', b'EFI PART', 65536, 92, 0, 0,
                                  current, other, 34, lba-1, b'disk', base, 128, 128, zlib.crc32(entries)))
        struct.pack_into('<I', h, 16, zlib.crc32(h))
        return h.ljust(512, b'\0')

    (b/'gpt-start.img').write_bytes((bytes(512)+header(1, last, 2)+entries).ljust(1048576, b'\0'))
    (b/'gpt-end.img').write_bytes(bytes(512)+entries+header(last, 1, last-32))
    (b/'dummy').write_text('simulation')
    subprocess.run(['mkfs.fat', b/files[0]], check=True)
    subprocess.run(['mcopy', '-i', b/files[0], b/'dummy', '::loader.efi'], check=True)
    with tarfile.open(b/'efivars.tar', 'w') as archive:
        for name, value in [('BootOrder', b'\1\0'), ('Boot0001', bytes(8))]:
            info = tarfile.TarInfo(f'efivars/{name}-8be4df61-93ca-11d2-aa0d-00e098032b8c.data')
            info.size = len(value)
            archive.addfile(info, io.BytesIO(value))
    (b/'DONE').write_text('complete\n')
    (b/'device.sha256').write_text(hashlib.sha256(b'YETIA').hexdigest() + '\n')
    return ['gpt-start.img', 'gpt-end.img', 'efivars.tar', 'device.sha256', *files]


with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    b = root/'backup'
    kit = root/'kit'
    b.mkdir()
    kit.mkdir()
    files = fixtures(b)
    images = ['bootloader2' + suffix + '.img' for suffix in ('', '-noroot', '-radio', '-radio-noroot')]
    for image in images:
        subprocess.run(['mkfs.fat', '-C', kit/image, '4096'], check=True)
    (kit/'SHA256SUMS.txt').write_text(manifest(kit, images))
    sums = b/'SHA256SUMS.txt'
    good = manifest(b, files)

    def prepare(valid=False, legacy=False):
        cmd = ['bash', here/'backup/prepare.sh', b, kit]
        if legacy:
            cmd.append('--legacy')
        result = subprocess.run(cmd, input='YETIA\n', capture_output=True, text=True)
        if (result.returncode == 0) != valid:
            raise AssertionError((result.stdout, result.stderr))

    for bad in ('', good.split('\n', 1)[1], good + good, good.replace('p3-', '../p3-'),
                good.replace(sha(b/files[6]), '0'*64)):
        sums.write_text(bad)
        prepare()
        assert not (kit/'tablet').exists()
    sums.write_text(good)
    prepare(True)
    (kit/'tablet/notes').write_text('keep')
    prepare(True)
    assert (kit/'tablet/notes').read_text() == 'keep'
    assert (kit/'tablet/kit.sha256').read_text() == manifest(kit, ['SHA256SUMS.txt'])
    assert (kit/'tablet/loader.efi').read_bytes() == b'simulation'
    before = manifest(kit, images + ['tablet/SHA256SUMS.txt', 'SHA256SUMS.txt'])
    (b/'device.sha256').write_text('b'*64)
    sums.write_text(manifest(b, files))
    prepare()
    assert before == manifest(kit, images + ['tablet/SHA256SUMS.txt', 'SHA256SUMS.txt'])
    (b/'device.sha256').unlink()
    sums.write_text(manifest(b, [f for f in files if f not in ('efivars.tar', 'device.sha256')]))
    kit = root/'legacy'
    kit.mkdir()
    for image in images[:2]:
        subprocess.run(['mkfs.fat', '-C', kit/image, '4096'], check=True)
    (kit/'SHA256SUMS.txt').write_text(manifest(kit, images[:2]))
    prepare()
    prepare(True, legacy=True)
    (b/'efivars.tar').write_bytes(b'broken')
    prepare(legacy=True)
    print('Backup preparation, corruption, binding, retry and legacy checks passed')
