#!/bin/bash
# usage: prepare.sh BACKUP_DIR KIT_DIR [--legacy]
# Stage all output first. The installer checks the binding in tablet/ even if
# preparation is interrupted between replacing the images and the checksums.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
b=$(realpath "$1"); kit=$(realpath "$2")
[ -f "$b/DONE" ] || { echo "no DONE file: the backup did not finish"; exit 1; }
[ "$#" = 2 ] || { [ "$#" = 3 ] && [ "$3" = --legacy ]; } || exit 1
cd "$kit"
stage=$(mktemp -d .prepare.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
out=$stage/tablet; mkdir "$out"
python3 -I "$here/tools/boot_entry.py" "$b" "$out" "${@:3}"
mcopy -n -o -i "$b/p1-android_bootloader.img" ::loader.efi "$out/loader.efi"
test -s "$out/loader.efi"
images=(bootloader2.img bootloader2-noroot.img)
if [ -e bootloader2-radio.img ] || [ -e bootloader2-radio-noroot.img ]; then
    images+=(bootloader2-radio.img bootloader2-radio-noroot.img)
fi
# Never re-sign a damaged or unlisted input image.
for img in "${images[@]}"; do
    line=$(grep -F "  $img" SHA256SUMS.txt)
    [ "$line" = "$(sha256sum "$img")" ] || { echo "invalid checksum for $img"; exit 1; }
    cp "$img" "$stage/"
done
(
    cd "$stage"
    bash "$here/startup/add-fastboot.sh" tablet/loader.efi "${images[@]}"
    sed '/  bootloader2/d' ../SHA256SUMS.txt > SHA256SUMS.txt
    sha256sum "${images[@]}" >> SHA256SUMS.txt
    sha256sum SHA256SUMS.txt > tablet/kit.sha256
    cd tablet; sha256sum * > SHA256SUMS.txt
)
[ ! -L tablet ] || exit 1
if [ -e tablet ]; then
    [ -f tablet/identity.txt ] && cmp -s tablet/identity.txt "$out/identity.txt" ||
        { echo 'different or old tablet directory; use a fresh kit folder'; exit 1; }
fi
for img in "${images[@]}" SHA256SUMS.txt; do mv "$stage/$img" "$img"; done
if [ -d tablet ]; then
    # Refresh only our files, leaving any private notes or copies untouched.
    for file in "$out"/*; do
        [ "$file" = "$out/SHA256SUMS.txt" ] || mv -T "$file" "tablet/${file##*/}"
    done
    mv -T "$out/SHA256SUMS.txt" tablet/SHA256SUMS.txt
else
    mv -T "$out" tablet
fi
echo "Backup verified and kit prepared. Keep this kit private."
