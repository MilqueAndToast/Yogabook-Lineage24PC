# Adds one call to halo-keyboard-handler: whenever it enables an event type on a virtual device it also sets
# INPUT_PROP_POINTER ("I am a touchpad"). Everything else in the program stays byte for byte the same.
import sys, struct
src, dst = sys.argv[1:3]
d = bytearray(open(src, 'rb').read()); BASE = 0x400000
SITE = 0x41b56c; BACK = SITE + 5; old = bytes.fromhex('ba64550440')          # mov $UI_SET_EVBIT,%edx
assert d[SITE-BASE:SITE-BASE+5] == old, d[SITE-BASE:SITE-BASE+5].hex()
# program header 1 = the code segment; the new code goes in the unused rest of its last page
ph = 64 + 1*56; typ, fl, off, va, pa, fs, ms, al = struct.unpack_from('<IIQQQQQQ', d, ph)
assert (typ, fl, off, va, fs) == (1, 5, 0x1000, 0x401000, 0x1b7491)
cave = (va + fs + 15) & ~15; co = cave - BASE
code  = bytes.fromhex('50 51 57 56')                 # push rax rcx rdi rsi
code += bytes.fromhex('8b 78 10')                    # mov 0x10(%rax),%edi      the uinput file
code += bytes.fromhex('be 6e 55 04 40')              # mov $UI_SET_PROPBIT,%esi
code += bytes.fromhex('31 d2')                       # xor %edx,%edx            INPUT_PROP_POINTER = 0
code += bytes.fromhex('b8 10 00 00 00 0f 05')        # mov $16,%eax ; syscall   ioctl
code += bytes.fromhex('5e 5f 59 58')                 # pop rsi rdi rcx rax
code += old
code += b'\xe9' + struct.pack('<i', BACK - (cave + len(code) + 5))
assert co + len(code) <= 0x1b9000 and not any(d[co:0x1b9000]), 'no free space'
d[co:co+len(code)] = code
d[SITE-BASE:SITE-BASE+5] = b'\xe9' + struct.pack('<i', cave - BACK)
new = co + len(code) - off
struct.pack_into('<QQ', d, ph + 32, new, new)
open(dst, 'wb').write(d)
print('patched; bytes changed:', sum(a != b for a, b in zip(d, open(src, 'rb').read())), 'size same:', len(d) == len(open(src,'rb').read()))
