#!/bin/bash
# Copy the project's system.img and add the touchscreen and backlight drivers and the adb safety changes to the copy.
# usage: build-system.sh ISO MODULE_DIR OUT.img [ADBKEY_PUB]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mods=$2; img=$3; key=${4:-}; w=$(mktemp -d); mkdir "$w/iso" "$w/new"
trap 'umount "$w/new" 2>/dev/null || true; umount "$w/iso" 2>/dev/null || true; rmdir "$w/new" "$w/iso" "$w"' EXIT
mount -o loop,ro "$1" "$w/iso"
rm -f "$img"; cp --sparse=always "$w/iso/lineage/system.img" "$img"; chmod 644 "$img"
mount -o loop,rw "$img" "$w/new"
S=$w/new/system; V=$S/vendor; M=$V/lib/modules
label() { setfattr -h -n security.selinux -v "$1" "$2"; }

# 1. drivers
for m in hideep lp855x_bl; do
  install -o 0 -g 0 -m 0644 "$mods/$m.ko" "$M/$m.ko"; label u:object_r:vendor_file:s0 "$M/$m.ko"
  echo "/vendor/lib/modules/$m.ko:" >> "$M/modules.dep"
  modinfo -F alias "$mods/$m.ko" | sed "s/^/alias /;s/$/ $m/" >> "$M/modules.alias"
  echo "$m.ko" >> "$M/modules.load"
done

# 2. load them; 3. adb asks for approval again, has no network port, and the "erase the tablet" helper is removed
python3 -I - "$V/bin/pc-drivers.sh" "$S/system_ext/etc/build.prop" "$V/etc/init/init.yogabook.rc" "$V/etc/init/hw/init.pc.rc" <<'EOF'
import re, sys
drivers, prop, yoga, pc = sys.argv[1:]
def edit(p, old, new):
    t = open(p).read(); assert t.count(old) == 1, (p, t.count(old)); open(p, 'w').write(t.replace(old, new))
last = 'btbcm hci_uart extcon-intel-cht-wc bq25890_charger ac 2>/dev/null || true\n'
edit(drivers, last, last + '# YB1-X90F/L (Android model): HiDeep touchscreen and LP8557 backlight\n'
     '/system/bin/modprobe -a -d $modules lp855x_bl hideep 2>/dev/null || true\n')
edit(prop, 'ro.adb.secure=0\n', 'ro.adb.secure=1\n')
edit(pc, '    setprop service.adb.tcp.port 5555\n', '')
t = open(yoga).read()
for old, new in ((r'on post-fs-data\n(?:    .*\n)+', 'on post-fs-data\n    setprop persist.sys.usb.config adb\n    setprop service.adb.tcp.port -1\n'),
                 (r'service yogabook_erase_emmc .*\n(?:    .*\n)+\n?', ''),
                 (r'on property:ro\.boot\.pc\.live=1 && property:debug\.yogabook\.erase_emmc=.*\n(?:    .*\n?)+', '')):
    t, n = re.subn(old, new, t, count=1); assert n == 1, old
open(yoga, 'w').write(t)
EOF
rm -f "$V/bin/yogabook-erase-emmc.sh"
if grep -rnE '^[^#]*5555' "$V/etc/init" "$S/etc/init" "$S/system_ext/etc/init"; then echo "network adb is still set up somewhere"; exit 1; fi

# The X90F has no mobile modem. Keep init, HAL declarations and features in sync.
. "$here/startup/wifi-only.sh"
B= wifi_only "$S" apply
python3 -I "$here/fixes/patch_android_files.py" --wifi-only "$V" "$V"
sh -n "$V/bin/yogabook-fixes.sh"

# 4. your PC's key. Only the key itself is copied, not the user and computer name behind it.
[ "$(readlink "$w/new/adb_keys")" = /product/etc/security/adb_keys ]
K=$S/product/etc/security
if [ ! -d "$K" ]; then mkdir -m 0755 "$K"; chown 0:0 "$K"; label "$(getfattr -h -n security.selinux --only-values "$S/product/etc" 2>/dev/null | tr -d '\0')" "$K"; fi
if [ -n "$key" ]; then awk '{print $1}' "$key" > "$V/etc/adb_keys"; else : > "$V/etc/adb_keys"; fi
cat "$V/etc/adb_keys" > "$K/adb_keys"; chown 0:0 "$K/adb_keys"; chmod 0644 "$K/adb_keys"; label u:object_r:adb_keys_file:s0 "$K/adb_keys"

sync; umount "$w/new"; e2fsck -fy "$img" | tail -1
chmod 444 "$img"; echo "built $img, PCs approved in advance: $([ -n "$key" ] && echo 1 || echo 0)"
