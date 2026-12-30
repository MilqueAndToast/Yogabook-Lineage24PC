#!/bin/bash
# Build yogafix.img, the second startup image that puts the fixes in place before Android starts.
# usage: build-yogafix.sh HALO_HANDLER MODULE_DIR OUT.img
#   HALO_HANDLER  the project's original halo-keyboard-handler; it is patched here
#   MODULE_DIR    folder with dwc3.ko and dwc3-pci.ko (see build-modules.sh)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); w=$(mktemp -d); trap 'rm -rf "$w"' EXIT; f=$w/yogafix-files
busybox sh -n "$here/startup/yogafix"
mkdir -p "$f/usr/idc" "$f/bin" "$f/etc/init" "$f/lib/modules"
cp "$here/startup/yogafix" "$w/"; gcc -Os -static -s -o "$w/setctx" "$here/startup/setctx.c"; chmod 755 "$w" "$w/yogafix" "$w/setctx"
cp "$here"/fixes/*.idc "$f/usr/idc/"; cp "$here/fixes/yogabook-usb.sh" "$f/bin/"; cp "$here/fixes/yogabook-usb.rc" "$f/etc/init/"
python3 "$here/fixes/patch_halo.py" "$1" "$f/bin/halo-keyboard-handler"
cp "$2/dwc3.ko" "$2/dwc3-pci.ko" "$f/lib/modules/"
(cd "$w" && find . | cpio -o -H newc -R 0:0 --quiet | gzip -9) > "$3"; echo "built $3"
