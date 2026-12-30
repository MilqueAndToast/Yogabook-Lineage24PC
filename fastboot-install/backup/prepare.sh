#!/bin/bash
# Check a finished backup and make the files that are specific to this one tablet. Run it again after each new build.
# usage: prepare.sh BACKUP_DIR KIT_DIR     (writes KIT_DIR/tablet/ and adds your fastboot program to KIT_DIR/bootloader2*.img)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); b=$(realpath "$1"); out=$2/tablet
[ -f "$b/DONE" ] || { echo "no DONE file: the backup did not finish"; exit 1; }
(cd "$b" && sha256sum -c --quiet SHA256SUMS.txt) && echo "all $(wc -l < "$b/SHA256SUMS.txt") backup files match their checksums"
mkdir -p "$out"
python3 -I "$here/tools/boot_entry.py" "$b" "$out"
mcopy -n -o -i "$b/p1-android_bootloader.img" ::loader.efi "$out/loader.efi"   # your tablet's own fastboot program
(cd "$out" && rm -f SHA256SUMS.txt && sha256sum * > SHA256SUMS.txt); ls -l "$out"
if [ -f "$2/bootloader2.img" ]; then
  bash "$here/startup/add-fastboot.sh" "$out/loader.efi" "$2/bootloader2.img" "$2/bootloader2-noroot.img"
  (cd "$2" && grep -v ' \*\?bootloader2' SHA256SUMS.txt > sums.new; sha256sum bootloader2.img bootloader2-noroot.img >> sums.new; mv sums.new SHA256SUMS.txt)
fi
