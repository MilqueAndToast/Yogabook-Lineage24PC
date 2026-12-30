#!/bin/bash
# Put your own tablet's fastboot program into the start partition images, so that a command can restart into fastboot.
# usage: add-fastboot.sh LOADER.efi IMAGE...     (backup/prepare.sh does this for you)
set -euo pipefail
l=$1; shift; w=$(mktemp -d); trap 'rm -rf "$w"' EXIT; echo 1 > "$w/on"
for i in "$@"; do
  mmd -D s -i "$i" ::fastboot 2>/dev/null || true
  mcopy -o -i "$i" "$l" ::fastboot/loader.efi; mcopy -o -i "$i" "$w/on" ::force_fastboot
  mtype -i "$i" ::fastboot/loader.efi | cmp - "$l"; echo "$(basename "$i"): fastboot program added"
done
