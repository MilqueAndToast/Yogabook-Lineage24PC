#!/bin/bash
# Build backup-once.img: Lenovo's own kernel plus a tiny backup program (bk-init). It runs from memory and installs nothing.
# usage: build-backup.sh STOCK_BOOT.img KIT_DIR
#   STOCK_BOOT.img  boot.img from Lenovo's YB1-X90F firmware package (not included here, it is Lenovo's)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); boot=$(realpath "$1"); mkdir -p "$2"; out=$(realpath "$2")/backup-once.img
tested=599a1b2135cf33f9b757c22019bcbc2759643796e5eeb1348567774259dbb604   # from the package named in README.md
[ "$(sha256sum < "$boot" | cut -c1-64)" = $tested ] && echo "boot.img is the tested version" || echo "note: this boot.img is not the version that was tested"
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT; cd "$w"
python3 -I - "$boot" <<'EOF'
import struct, sys
b = open(sys.argv[1], 'rb').read(); assert b[:8] == b'ANDROID!', 'not an Android boot image'
ks, _, rs, _, _, _, _, page = struct.unpack_from('<8I', b, 8); o = page + -(-ks // page) * page
open('kernel', 'wb').write(b[page:page + ks]); open('ramdisk', 'wb').write(b[o:o + rs])
EOF
mkdir rd my my/bin my/dev my/proc my/sys my/data
(cd rd && zcat ../ramdisk | cpio -idm --no-absolute-filenames --quiet sepolicy init.r2_cht_ffd.rc)
[ -s rd/init.r2_cht_ffd.rc ] || { echo "this boot.img is not from a YB1-X90F"; exit 1; }
cp "$here/bk-init" my/init; chmod 755 my my/init; busybox sh -n my/init; cp rd/sepolicy my/sepolicy
file -L "$(command -v busybox)" | grep -q 'statically linked' || { echo "a static busybox is needed (Debian/Ubuntu: busybox-static)"; exit 1; }
cp -L "$(command -v busybox)" my/bin/busybox; for a in $(busybox --list); do [ -e "my/bin/$a" ] || ln -s busybox "my/bin/$a"; done
mknod my/dev/console c 5 1; mknod my/dev/null c 1 3; mknod my/dev/kmsg c 1 11
(cd my && find . | cpio -o -H newc -R 0:0 --quiet | gzip -9) > my.rd
python3 -I - "$out" <<'EOF'
import hashlib, struct, sys
page = 2048; k = open('kernel', 'rb').read(); r = open('my.rd', 'rb').read()
cmd = (b'loglevel=4 androidboot.hardware=r2_cht_ffd bootboost=1 memmap=4M$0x5c400000 intel_pstate=disable vga=current '
       b'i915.modeset=1 drm.vblankoffdelay=1 i915.fastboot=1 thermal.off=1')
h = hashlib.sha1()
for d in (k, r, b''): h.update(d); h.update(struct.pack('<I', len(d)))
hdr = struct.pack('<8s10I16s512s32s1024s', b'ANDROID!', len(k), 0x10008000, len(r), 0x11000000, 0, 0x10f00000, 0x10000100, page, 0, 0, b'yb-backup', cmd, h.digest(), b'')
pad = lambda b: b + b'\0' * (-len(b) % page)
open(sys.argv[1], 'wb').write(pad(hdr) + pad(k) + pad(r))
EOF
(cd "$(dirname "$out")"; sha256sum backup-once.img > backup-once.sha256)
echo "built $out ($(stat -c %s "$out") bytes)"
