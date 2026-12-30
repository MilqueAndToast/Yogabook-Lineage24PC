# Write the firmware settings files for "fastboot flash oemvars", using the tablet's own partition table and boot entries.
# usage: boot_entry.py BACKUP_DIR OUT_DIR     (BACKUP_DIR holds gpt-start.img and efivars.tar)
import binascii, os, struct, sys, tarfile
src, out = sys.argv[1:3]
GLOBAL = '8be4df61-93ca-11d2-aa0d-00e098032b8c'; NAME = 'Android17'
g = open(os.path.join(src, 'gpt-start.img'), 'rb').read(); h = bytearray(g[512:512 + 92])
assert h[:8] == b'EFI PART', 'no partition table in gpt-start.img'
crc, = struct.unpack_from('<I', h, 16); h[16:20] = bytes(4); assert binascii.crc32(h) == crc, 'partition table checksum is wrong'
at, count, size = struct.unpack_from('<QII', g, 512 + 72)
parts = {}
for i in range(count):
    e = g[at * 512 + i * size:at * 512 + (i + 1) * size]
    if any(e[:16]): parts[e[56:128].decode('utf-16le').rstrip('\0')] = (i + 1, e[16:32], *struct.unpack_from('<QQ', e, 32))
num, guid, first, last = parts['android_bootloader2']
assert num == 2 and last - first + 1 == 204800, 'android_bootloader2 is not where it is expected'
num14, _, a, b = parts['android_data']
assert num14 == 14 and b - a + 1 == 111044608, f'android_data has {b - a + 1} sectors, this kit is for 111044608'

names = {}
with tarfile.open(os.path.join(src, 'efivars.tar')) as t:
    for m in t:
        n = os.path.basename(m.name)
        if m.isfile() and n.endswith(f'-{GLOBAL}.data'): names[n.split('-')[0]] = t.extractfile(m).read()
order = names['BootOrder']; order = [int.from_bytes(order[i:i + 2], 'little') for i in range(0, len(order), 2)]
used = {int(n[4:], 16): d for n, d in names.items() if len(n) == 8 and n.startswith('Boot') and all(c in '0123456789ABCDEFabcdef' for c in n[4:])}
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
write('boot-entry-once.txt', f'Boot{slot:04X} {enc(entry)}', f'BootNext {u16(slot)}')
write('boot-entry-default.txt', f'Boot{slot:04X} {enc(entry)}', f'BootOrder {u16(slot, *rest)}')
write('boot-order-original.txt', f'BootOrder {u16(*rest)}')
write('open-bios.txt', 'OsIndications ' + enc(struct.pack('<Q', 1)))
print(f'boot entry Boot{slot:04X}; order now {[f"{x:04X}" for x in rest]}, Android 17 first afterwards')
