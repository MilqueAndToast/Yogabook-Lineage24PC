# Write the firmware settings files for "fastboot flash oemvars", using the tablet's own partition table and boot entries.
# usage: boot_entry.py BACKUP_DIR OUT_DIR [--legacy] (called by backup/prepare.sh)
import binascii, hashlib, os, re, struct, sys, tarfile
from pathlib import Path
src, out = sys.argv[1:3]
GLOBAL = '8be4df61-93ca-11d2-aa0d-00e098032b8c'; NAME = 'Android17'
def require(value, message):
    if not value:
        sys.exit(message)

root = Path(src)
legacy = sys.argv[3:] == ['--legacy']
require((root / 'DONE').read_text().strip() == 'complete', 'incomplete backup')
sums = {}
for line in (root / 'SHA256SUMS.txt').read_text().splitlines():
    match = re.fullmatch(r'([0-9a-f]{64})  ([a-zA-Z0-9_.-]+)', line)
    require(match and match[2] not in sums, 'invalid or duplicate backup checksum')
    sums[match[2]] = match[1]

def digest(name):
    path = root / name
    require(path.is_file() and not path.is_symlink() and path.stat().st_size, f'missing or empty {name}')
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(4 << 20), b''):
            h.update(block)
    return h.hexdigest()

def gpt(name, length, offset):
    path = root / name
    require(path.stat().st_size == length, f'wrong size for {name}')
    g = path.read_bytes()
    h = bytearray(g[offset:offset+92])
    require(h[:8] == b'EFI PART' and struct.unpack_from('<I', h, 12)[0] == len(h), 'bad GPT')
    crc, = struct.unpack_from('<I', h, 16)
    h[16:20] = bytes(4)
    require(binascii.crc32(h) == crc, 'bad GPT header checksum')
    current, other = struct.unpack_from('<QQ', h, 24)
    at, count, size, crc = struct.unpack_from('<QIII', h, 72)
    start = offset + (at - current) * 512
    entries = g[start:start + count * size]
    require(start >= 0 and size == 128 and len(entries) == count * size
            and binascii.crc32(entries) == crc, 'bad GPT partition array')
    return current, other, h[56:72], entries

first_lba, last_lba, disk, entries = gpt('gpt-start.img', 1048576, 512)
require(first_lba == 1 and gpt('gpt-end.img', 17408, 17408 - 512)
        == (last_lba, first_lba, disk, entries), 'partition tables disagree')
parts = {}
expected = {'gpt-start.img', 'gpt-end.img'}
for i in range(0, len(entries), 128):
    e = entries[i:i + 128]
    if not any(e[:16]):
        continue
    name = e[56:128].decode('utf-16le').rstrip('\0')
    num = i // 128 + 1
    start, end = struct.unpack_from('<QQ', e, 32)
    require(name not in parts and re.fullmatch('[A-Za-z0-9_.-]+', name)
            and 34 <= start <= end < last_lba - 32 and any(e[16:32]), 'invalid partition')
    require(all(end < lo or start > hi for _, _, lo, hi in parts.values()), 'overlapping partitions')
    parts[name] = num, e[16:32], start, end
    if num < 14:
        file = f'p{num}-{name}.img'
        expected.add(file)
        require((root / file).stat().st_size == (end - start + 1) * 512, f'wrong size for {file}')
require({p[0] for p in parts.values()} == set(range(1, 15))
        and parts['android_bootloader'][0] == 1 and parts['android_system'][0] == 13,
        'unexpected X90F partition layout')
for name in ('mmcblk0boot0.img', 'mmcblk0boot1.img'):
    if (root / name).exists():
        expected.add(name)
if legacy:
    require(not (root / 'device.sha256').exists(), 'use normal preparation for a bound backup')
    serial = input('Enter the known original fastboot serial of this legacy backup: ')
    require(re.fullmatch('[a-zA-Z0-9_.-]+', serial), 'invalid serial')
    identity = hashlib.sha256(serial.encode()).hexdigest()
else:
    expected.update(('efivars.tar', 'device.sha256'))
    identity = (root / 'device.sha256').read_text().strip()
    require(re.fullmatch('[0-9a-f]{64}', identity), 'invalid device binding')
require(set(sums) == expected, 'incomplete or unexpected backup checksum list')
for name, checksum in sums.items():
    require(digest(name) == checksum, f'backup checksum failed for {name}')
num, guid, first, last = parts['android_bootloader2']
require(num == 2 and last - first + 1 == 204800, 'unexpected android_bootloader2')
num14, _, a, b = parts['android_data']
require(num14 == 14 and b - a + 1 == 111044608, 'unexpected android_data')

names = {}
with tarfile.open(os.path.join(src, 'efivars.tar')) as t:
    for m in t:
        n = os.path.basename(m.name)
        if m.isfile() and n.endswith(f'-{GLOBAL}.data'):
            var = n.removesuffix(f'-{GLOBAL}.data')
            if var == 'BootOrder' or re.fullmatch(r'Boot[0-9A-Fa-f]{4}', var):
                require(var not in names and 0 < m.size <= 131072, 'invalid EFI boot variable')
                names[var] = t.extractfile(m).read()
require(names.get('BootOrder') and len(names['BootOrder']) % 2 == 0, 'missing or truncated BootOrder')
order = names['BootOrder']; order = [int.from_bytes(order[i:i + 2], 'little') for i in range(0, len(order), 2)]
used = {int(n[4:], 16): d for n, d in names.items() if len(n) == 8 and n.startswith('Boot') and all(c in '0123456789ABCDEFabcdef' for c in n[4:])}
require(all(index in used and len(used[index]) >= 6 for index in order), 'incomplete EFI boot entries')
ours = NAME.encode('utf-16le') + bytes(2)
slot = next(i for i in range(2, 256) if i not in used or used[i][6:6 + len(ours)] == ours)

emmc = bytes.fromhex('02010c00d041030a00000000 010106000010 0105080000000000')          # the tablet's internal storage
if not any(emmc[:18] in d for d in used.values()): print('note: none of your boot entries names the internal storage the same way; check before using these files')
path = '\\EFI\\BOOT\\bootx64.efi'.encode('utf-16le') + bytes(2)
dev = emmc + struct.pack('<BBHIQQ', 4, 1, 42, num, first, last - first + 1) + guid + b'\x02\x02' + struct.pack('<BBH', 4, 4, 4 + len(path)) + path + b'\x7f\xff\x04\x00'
entry = struct.pack('<IH', 1, len(dev)) + ours + dev
enc = lambda d: ''.join(chr(c) if chr(c).isalnum() and c < 128 else f'%{c:02x}' for c in d)
u16 = lambda *v: enc(struct.pack(f'<{len(v)}H', *v))
rest = [x for x in order if x != slot]
def write(name, *lines):
    with open(os.path.join(out, name), 'w', newline='\n') as f: f.write(f'GUID = {GLOBAL}\n' + ''.join(f'[d] {l}\n' for l in lines))
os.makedirs(out, exist_ok=True)
Path(out, 'identity.txt').write_text(identity + '\n' + digest('SHA256SUMS.txt') + '\n'
                                    + digest('efivars.tar') + '\n')
write('boot-entry-once.txt', f'Boot{slot:04X} {enc(entry)}', f'BootNext {u16(slot)}')
write('boot-entry-default.txt', f'Boot{slot:04X} {enc(entry)}', f'BootOrder {u16(slot, *rest)}')
write('boot-order-original.txt', f'BootOrder {u16(*rest)}')
write('open-bios.txt', 'OsIndications ' + enc(struct.pack('<Q', 1)))
print(f'boot entry Boot{slot:04X}; order now {[f"{x:04X}" for x in rest]}, Android 17 first afterwards')
