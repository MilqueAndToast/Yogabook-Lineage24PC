#!/bin/bash
# Check a finished backup and make the files that are specific to this one tablet.
# usage: prepare.sh BACKUP_DIR KIT_DIR     (writes KIT_DIR/tablet/)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); b=$(realpath "$1"); out=$2/tablet
[ -f "$b/DONE" ] || { echo "no DONE file: the backup did not finish"; exit 1; }
(cd "$b" && sha256sum -c --quiet SHA256SUMS.txt) && echo "all $(wc -l < "$b/SHA256SUMS.txt") backup files match their checksums"
mkdir -p "$out"
python3 -I "$here/tools/boot_entry.py" "$b" "$out"
mcopy -n -o -i "$b/p1-android_bootloader.img" ::loader.efi "$out/loader.efi"   # your tablet's own fastboot program
(cd "$out" && rm -f SHA256SUMS.txt && sha256sum * > SHA256SUMS.txt); ls -l "$out"
