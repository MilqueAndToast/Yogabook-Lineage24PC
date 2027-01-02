"""Save a powered-off X91 portable installation to a new private directory.

Linux only. No device writes, filesystem mounts or extraction of user data.
The fixed layout deliberately excludes resized disks and Windows disks.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess

MIB = 1024 * 1024
SIZE = 12288 * MIB
OFFSET = 129 * MIB


def validate_layout(table, model):
    parts = table['partitions']
    if (table['label'] != 'gpt' or table['unit'] != 'sectors' or table['sectorsize'] != 512
            or len(parts) != 2 or parts[0]['start'] != 2048 or parts[0]['size'] != 262144
            or parts[0]['name'] != 'Yoga Book EFI' or parts[1]['name'] != model + ' Android'
            or parts[1]['start'] != OFFSET // 512 or parts[1]['size'] != (SIZE - OFFSET - MIB) // 512):
        raise ValueError('expected the original two-partition X91 portable layout')


def inspect(source, model):
    # Keep all probes on the opened object even if its device name changes.
    fd = source.fileno()
    path = f'/proc/self/fd/{fd}'

    def read(*args):
        return subprocess.check_output(args, pass_fds=(fd,), text=True)

    validate_layout(json.loads(read('sfdisk', '--json', path))['partitiontable'], model)
    label = read('blkid', '-p', '-O', str(OFFSET), '-s', 'LABEL', '-o', 'value', path).strip()
    if label != 'YB_' + model:
        raise ValueError('unexpected Android partition label')
    menu = read('mtype', '-i', path + '@@1048576', '::/EFI/BOOT/refind.conf')
    ids = set(re.findall(r' pc\.id=([^ "]+)', menu))
    if len(ids) != 1 or not re.fullmatch(model + '-[a-f0-9]{32}', ids.pop()):
        raise ValueError('unexpected installation marker')


def copy_and_hash(source, size, dest=None):
    source.seek(0)
    digest = hashlib.sha256()
    while size:
        chunk = source.read(min(4 * MIB, size))
        if not chunk:
            raise ValueError('short read, incomplete image')
        digest.update(chunk)
        if dest is not None:
            if chunk.count(0) == len(chunk):
                dest.seek(len(chunk), os.SEEK_CUR)
            elif dest.write(chunk) != len(chunk):
                raise OSError('short write')
        size -= len(chunk)
    if dest is not None:
        dest.truncate()
        dest.flush()
        os.fsync(dest.fileno())
    return digest.hexdigest()


def backup(model, path, out):
    if model not in ('X91F', 'X91L'):
        raise ValueError('unknown model')
    info = path.stat()
    if stat.S_ISBLK(info.st_mode):
        device = Path('/sys/dev/block') / f'{os.major(info.st_rdev)}:{os.minor(info.st_rdev)}'
        if (device / 'partition').exists() or not any(re.fullmatch('usb[0-9]+', p)
                                                     for p in device.resolve().parts):
            raise ValueError('only whole USB devices are supported')
    elif not stat.S_ISREG(info.st_mode) or info.st_size != SIZE:
        raise ValueError('expected a 12 GiB image or an unmounted USB device')
    # Linux refuses O_EXCL on a mounted block device. Open read-only even
    # for root, and refuse to follow a changed symlink after resolving it.
    with os.fdopen(os.open(path.resolve(), os.O_RDONLY | os.O_EXCL | os.O_NOFOLLOW), 'rb') as source:
        if not os.path.samestat(info, os.fstat(source.fileno())):
            raise ValueError('source changed')
        inspect(source, model)
        out.mkdir(mode=0o700)
        part = out / 'incomplete'
        image = out / f'{model}-backup.img'
        with part.open('xb') as dest:
            expected = copy_and_hash(source, SIZE, dest)
        with part.open('rb') as saved:
            inspect(saved, model)
            if copy_and_hash(saved, SIZE) != expected:
                raise ValueError('backup failed readback')
        part.rename(image)
        with (out / 'SHA256SUMS').open('x') as manifest:
            manifest.write(f'{expected}  {image.name}\n')
        print(f'Verified {image}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('model', choices=('X91F', 'X91L'))
    parser.add_argument('source', type=Path)
    parser.add_argument('new_directory', type=Path)
    args = parser.parse_args()
    backup(args.model, args.source, args.new_directory)
