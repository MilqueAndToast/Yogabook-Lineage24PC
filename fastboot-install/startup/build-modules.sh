#!/bin/bash
# Build the drivers the project's kernel lacks: hideep (touchscreen), lp855x_bl (backlight), dwc3 and dwc3-pci (the
# tablet's USB device port), yogabook-x90-audio (sound and key vibration), the X90F camera drivers and thermal management.
# usage: build-modules.sh KERNEL_SOURCE CONFIG SYMVERS RELEASE PROJECT_MODULES.tar.xz OUT_DIR
#   KERNEL_SOURCE  Linux 7.4-rc3 source tree; it is configured here
#   CONFIG, SYMVERS  from tools/kernelinfo.py
#   RELEASE        the kernel's exact name, for example 7.4.0-rc3-yogabook-dirty
#   PROJECT_MODULES  bundle/kernel/modules_74_flat.tar.xz, for the fingerprints of functions that live in other modules
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); k=$(realpath "$1"); config=$(realpath "$2"); sym=$(realpath "$3"); rel=$4
theirs=$(realpath "$5"); mkdir -p "$6"; out=$(realpath "$6"); w=$(mktemp -d); trap 'rm -rf "$w"' EXIT; j=-j$(nproc)
cd "$k"
# newer compilers would otherwise tag pointers in a way the project's compiler did not
sed -i 's/^#ifdef CONFIG_CC_HAS_COUNTED_BY_PTR$/#if 0/' include/linux/compiler_types.h
cp "$config" .config; ./scripts/config -m TOUCHSCREEN_HIDEEP -m BACKLIGHT_LP855X -d WERROR
make -s olddefconfig; make -s "$j" KERNELRELEASE="$rel" modules_prepare
cp "$sym" Module.symvers

mkdir -p "$w/small" "$w/drivers/usb/core" "$w/drivers/usb/host"
cp drivers/input/touchscreen/hideep.c drivers/video/backlight/lp855x_bl.c "$w/small/"; echo 'obj-m := hideep.o lp855x_bl.o' > "$w/small/Makefile"
patch -s "$w/small/hideep.c" < "$here/fixes/touch/hideep-always-finger.patch"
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

# The camera and sound drivers also use functions from the project's other modules. Those modules tell us the fingerprints.
mkdir "$w/theirs"; tar xJf "$theirs" -C "$w/theirs"
find "$w/theirs" -name '*.ko' -exec modprobe --dump-modversions {} \; 2>/dev/null | awk 'NR==FNR{print; seen[$2]=1; next} !($2 in seen) && $2 !~ /^(ipu_bridge_|atomisp_|gmin_|camera_sensor_csi$)/{seen[$2]=1; print $1 "\t" $2 "\tvmlinux\tEXPORT_SYMBOL_GPL\t"}' "$sym" - > "$w/symvers"
cp "$w/symvers" Module.symvers

mkdir -p "$w/snd" "$w/cam/sens"; cp "$here/fixes/sound/yogabook-x90-audio.c" "$w/snd/"; echo 'obj-m := yogabook-x90-audio.o' > "$w/snd/Makefile"
mkdir -p "$w/tree/drivers/media/i2c" "$w/tree/drivers/media/pci/intel" "$w/tree/drivers/staging/media" "$w/tree/include/media"
cp drivers/media/i2c/ov2740.c drivers/media/i2c/ov8858.c "$w/tree/drivers/media/i2c/"; cp drivers/media/pci/intel/ipu-bridge.c "$w/tree/drivers/media/pci/intel/"
cp include/media/ipu-bridge.h "$w/tree/include/media/"; cp -r drivers/staging/media/atomisp "$w/tree/drivers/staging/media/"
patch -s -d "$w/tree" -p1 < "$here/fixes/camera/yb1-x90f-cameras.patch"
cp "$w"/tree/drivers/media/i2c/*.c "$w/tree/drivers/media/pci/intel/ipu-bridge.c" "$w/cam/sens/"; cp "$w/tree/include/media/ipu-bridge.h" "$w/cam/"
mv "$w/tree/drivers/staging/media/atomisp" "$w/cam/isp"
sed -i 's#$(srctree)/drivers/staging/media/atomisp#$(src)#g' "$w/cam/isp/Makefile"; echo 'ccflags-y += -include $(src)/../ipu-bridge.h' >> "$w/cam/isp/Makefile"
printf 'obj-m := ov2740.o ov8858.o wv517s.o ipu-bridge.o\nccflags-y := -include $(src)/../ipu-bridge.h\n' > "$w/cam/sens/Makefile"
make -s "$j" KERNELRELEASE="$rel" M="$w/snd" modules
make -s "$j" KERNELRELEASE="$rel" M="$w/cam/sens" modules
make -s "$j" KERNELRELEASE="$rel" M="$w/cam/isp" KBUILD_EXTRA_SYMBOLS="$w/cam/sens/Module.symvers" modules
cp "$w/snd/yogabook-x90-audio.ko" "$w"/cam/sens/*.ko "$w/cam/isp/atomisp.ko" "$out/"
# The ISO skips the thermal and watchdog trees. Build the missing modules together
# so modpost can resolve the dependencies between the Intel, ACPI and watchdog drivers.
t=$w/thermal
mkdir "$t"
cp -r drivers/thermal/intel/int340x_thermal "$t/"
cp drivers/thermal/intel/{*.h,intel_powerclamp.c,x86_pkg_temp_thermal.c,intel_soc_dts_*.c} "$t/"
cp drivers/watchdog/{watchdog*.h,watchdog_core.c,watchdog_dev.c,watchdog*pretimeout.c,pretimeout_noop.c,iTCO_wdt.c} "$t/"
cp drivers/mfd/intel_pmc_bxt.c drivers/powercap/intel_rapl_common.c "$t/"
cat > "$t/Makefile" <<'E'
obj-m := intel_soc_dts_iosf.o intel_soc_dts_thermal.o x86_pkg_temp_thermal.o intel_powerclamp.o
obj-m += intel_rapl_common.o intel_pmc_bxt.o int340x_thermal/ iTCO_wdt.o
E
grep -E '^(watchdog-|obj-.*CONFIG_WATCHDOG_(CORE|PRETIMEOUT_GOV_NOOP)\))' drivers/watchdog/Makefile >> "$t/Makefile"
make -s "$j" KERNELRELEASE="$rel" M="$t" modules
# Use the same ordered set at build, packaging and boot.
thermal=$(sed -n 's/^load //p' "$here/fixes/thermal/yogabook-thermal.sh")
loaded=" "
for m in $thermal; do
  file=$t/$m.ko
  [ -f "$file" ] || file=$t/int340x_thermal/$m.ko
  # The early loader uses insmod directly, without a generated modules.dep.
  deps=$(modinfo -F depends "$file")
  for dep in ${deps//,/ }; do
    [[ $loaded == *" $dep "* ]] || { echo "$m needs $dep loaded first" >&2; exit 1; }
  done
  loaded+="$m "
  cp "$file" "$out/"
done

# atomisp also uses atomisp_gmin_platform, which stays the project's own: compare with what the project's atomisp expects from it
{ awk 'NF{print}' "$w/symvers" "$w/cam/sens/Module.symvers" "$t/Module.symvers"
  modprobe --dump-modversions "$(find "$w/theirs" -name atomisp.ko)" | awk '$2 ~ /^(atomisp_|gmin_)/{print $1 "\t" $2}'; } > "$w/all"; sym=$w/all

# every function a driver uses must have the fingerprint the project's kernel expects, or it will not load
for m in hideep lp855x_bl dwc3 dwc3-pci yogabook-x90-audio ov2740 ov8858 wv517s ipu-bridge atomisp $thermal; do
  strip --strip-debug "$out/$m.ko"
  modprobe --dump-modversions "$out/$m.ko" | awk -v m=$m 'NR==FNR{t[$2]=$1;next}{n++; if(t[$2]==$1)ok++; else print "  no match: " $2} END{print m ": " ok+0 " of " n " fingerprints match"; exit !(n && ok==n)}' "$sym" -
done
modinfo -F vermagic "$out/hideep.ko"
