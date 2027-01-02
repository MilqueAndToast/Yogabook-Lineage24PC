#!/bin/bash
# Build yogafix.img, the second startup image that puts the fixes in place before Android starts.
# usage: build-yogafix.sh HALO_HANDLER MODULE_DIR ISO OUT.img VIDEO_DRIVER.so VIDEO_DIR
#   HALO_HANDLER  the project's original halo-keyboard-handler; it is patched here
#   MODULE_DIR    folder with the drivers (see build-modules.sh)
#   ISO           the project's release; settings files and the camera library are made from its system.img
#   VIDEO_DRIVER  see build-video-driver.sh
#   VIDEO_DIR     the video download directory with its NDK and libdrm sources
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); w=$(mktemp -d); o=$(mktemp -d); f=$w/yogafix-files; mkdir "$o/iso" "$o/system"
trap 'umount "$o/system" 2>/dev/null || true; umount "$o/iso" 2>/dev/null || true; rmdir "$o/system" "$o/iso" "$o"; rm -rf "$w"' EXIT
mount -o loop,ro "$3" "$o/iso"; mount -o loop,ro "$o/iso/lineage/system.img" "$o/system"
busybox sh -n "$here/startup/yogafix"
busybox sh -n "$here/startup/wifi-only.sh"
. "$here/startup/wifi-only.sh"
mkdir "$w/radio-original"
(cd "$o/system/system"; cp --parents $radio_files "$bringup" "$w/radio-original/")
mkdir -p "$f/usr/idc" "$f/bin" "$f/etc/init" "$f/lib/modules" "$f/lib64"
cp "$here/startup/yogafix" "$here/startup/wifi-only.sh" "$w/"; gcc -Os -static -s -o "$w/setctx" "$here/startup/setctx.c"
gcc -Os -static -s -o "$w/camtable" "$here/fixes/camera/camtable.c"; chmod 755 "$w" "$w/yogafix" "$w/setctx" "$w/camtable"
cp "$here"/fixes/*.idc "$f/usr/idc/"; for s in "$here"/fixes/*.sh "$here"/fixes/*/*.sh; do cp "$s" "$f/bin/"; done; cp "$here"/fixes/*.rc "$here"/fixes/*/*.rc "$f/etc/init/"
python3 -I "$here/fixes/patch_android_files.py" "$o/system/system/vendor" "$f"
for s in "$f"/bin/*.sh; do sh -n "$s"; done
bash "$here/startup/build-camera-lib.sh" "$o/system" "$f/lib64/libcamera_atomisp_shim.so"
cp "$5" "$f/lib64/i965_drv_video.so"
sh "$here/startup/build-vulkan-driver.sh" "$6" "$o/system" "$f"
python3 "$here/fixes/patch_halo.py" "$1" "$f/bin/halo-keyboard-handler"
thermal=$(sed -n 's/^load //p' "$here/fixes/thermal/yogabook-thermal.sh")
for m in $thermal hideep dwc3 dwc3-pci yogabook-x90-audio ipu-bridge ov2740 ov8858 wv517s atomisp; do cp "$2/$m.ko" "$f/lib/modules/"; done
(cd "$w" && find . | cpio -o -H newc -R 0:0 --quiet | gzip -9) > "$4"; echo "built $4"
