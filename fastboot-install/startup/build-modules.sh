#!/bin/bash
# Build the four drivers the project's kernel lacks: hideep (touchscreen), lp855x_bl (backlight),
# dwc3 and dwc3-pci (the tablet's USB device port).
# usage: build-modules.sh KERNEL_SOURCE CONFIG SYMVERS RELEASE OUT_DIR
#   KERNEL_SOURCE  Linux 7.4-rc3 source tree; it is configured here
#   CONFIG, SYMVERS  from tools/kernelinfo.py
#   RELEASE        the kernel's exact name, for example 7.4.0-rc3-yogabook-dirty
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); k=$(realpath "$1"); config=$(realpath "$2"); sym=$(realpath "$3"); rel=$4
mkdir -p "$5"; out=$(realpath "$5"); w=$(mktemp -d); trap 'rm -rf "$w"' EXIT; j=-j$(nproc)
cd "$k"
# newer compilers would otherwise tag pointers in a way the project's compiler did not
sed -i 's/^#ifdef CONFIG_CC_HAS_COUNTED_BY_PTR$/#if 0/' include/linux/compiler_types.h
cp "$config" .config; ./scripts/config -m TOUCHSCREEN_HIDEEP -m BACKLIGHT_LP855X -d WERROR
make -s olddefconfig; make -s "$j" KERNELRELEASE="$rel" modules_prepare
cp "$sym" Module.symvers

mkdir -p "$w/small" "$w/drivers/usb/core" "$w/drivers/usb/host"
cp drivers/input/touchscreen/hideep.c drivers/video/backlight/lp855x_bl.c "$w/small/"; echo 'obj-m := hideep.o lp855x_bl.o' > "$w/small/Makefile"
cp -r drivers/usb/dwc3 "$w/drivers/usb/"; cp drivers/usb/core/*.h "$w/drivers/usb/core/"; cp drivers/usb/host/*.h "$w/drivers/usb/host/"
patch -d "$w" -p1 < "$here/fixes/dwc3-pci-cherrytrail-lpm.patch"
d=$w/drivers/usb/dwc3; echo '#undef CONFIG_EXTCON_MODULE' > "$d/noext.h"   # the project's kernel has no extcon
cat > "$d/Makefile" <<'E'
ccflags-y := -include $(src)/noext.h
obj-m := dwc3.o dwc3-pci.o
CFLAGS_trace.o := -I$(src)
dwc3-y := core.o trace.o host.o gadget.o ep0.o drd.o debugfs.o
E
make "$j" KERNELRELEASE="$rel" M="$w/small" modules
make "$j" KERNELRELEASE="$rel" M="$d" modules
cp "$w/small/hideep.ko" "$w/small/lp855x_bl.ko" "$d/dwc3.ko" "$d/dwc3-pci.ko" "$out/"

# every function a driver uses must have the fingerprint the project's kernel expects, or it will not load
for m in hideep lp855x_bl dwc3 dwc3-pci; do
  strip --strip-debug "$out/$m.ko"
  modprobe --dump-modversions "$out/$m.ko" | awk -v m=$m 'NR==FNR{t[$2]=$1;next}{n++; if(t[$2]==$1)ok++; else print "  no match: " $2} END{print m ": " ok+0 " of " n " fingerprints match"; exit !(n && ok==n)}' "$sym" -
done
modinfo -F vermagic "$out/hideep.ko"
