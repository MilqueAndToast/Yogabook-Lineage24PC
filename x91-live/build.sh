#!/usr/bin/env bash
# Build a live USB ISO and optionally a portable installation from an unmodified iso-build-32. Never write a device.
set -euo pipefail
fail() { echo "X91 live: $*" >&2; exit 1; }
case ${1:-} in X91F|X91L) model=$1 ;; *) fail 'expected X91F or X91L' ;; esac
[[ $# -ge 3 && $# -le 5 ]] || fail 'usage: build.sh MODEL SOURCE.iso NEW_OUTPUT_DIRECTORY [KIT_DIR [--portable]]'
kit=
if (( $# >= 4 )); then
    kit=$(realpath "$4")
    [[ -d $kit && -f $kit/bootloader2.img && -f $kit/SHA256SUMS.txt ]] || fail 'missing local kit'
fi
[[ $# -lt 5 || $5 = --portable ]] || fail 'expected --portable'
[ "$(id -u)" = 0 ] || fail 'run as root to mount the filesystem images'
here=$(cd "$(dirname "$0")" && pwd)
source_iso=$(realpath "$2")
[ -f "$source_iso" ] || fail 'expected a regular ISO file'
expected=aa2cfa4bbdf6be66a99003e0b0aae189cb7f2948cbb3cd940456c7c2eabd2ed5
[ "$(sha256sum < "$source_iso")" = "$expected  -" ] || fail 'expected the original iso-build-32 checksum'
umask 022
mkdir -- "$3"
out=$(realpath "$3")
work=$(mktemp -d "$out/.work-XXXXXXXX")
cd "$work"
mkdir base system image initrd tree
cleanup() {
    cd "$out"
    for dir in portable/mounted system image base; do
        if mountpoint -q "$work/$dir"; then
            umount "$work/$dir" || { echo "Unmount $work/$dir before removing $work" >&2; return 1; }
        fi
    done
    rm -rf -- "$work"
}
trap cleanup EXIT
mount -o loop,ro "$source_iso" base
python3 -I "$here/menus.py" "$model" tree
cp base/efi.img tree/efi.img
chmod 0644 tree/efi.img
mcopy -o -i tree/efi.img tree/EFI/BOOT/refind.conf ::/EFI/BOOT/refind.conf

# Exclude the installer itself as well as its menu entries.
(
    cd initrd
    gzip -dc ../base/lineage/initrd.img | cpio --quiet -idm --no-absolute-filenames
    [ -x init ] && [ -x bin/busybox ] && [ -f emmc_install/erase_and_install.sh ] || exit 1
    rm -rf emmc_install
    mv init pc-init
    install -m 0755 "$here/init" init
    echo "$model" > x91-model
    find . -print0 | cpio --quiet --null -o -H newc | gzip -9 > ../tree/lineage/initrd.img
)

cp --sparse=always base/lineage/system.img tree/lineage/system.img
chmod 0644 tree/lineage/system.img
mount -o loop,rw tree/lineage/system.img system
if [[ -n $kit ]]; then
    bash "$here/drivers.sh" "$kit"
    python3 -I "$here/configure.py" "$model" system --drivers
else
    python3 -I "$here/configure.py" "$model" system
fi
umount system
e2fsck -fn tree/lineage/system.img

name="lineage-pc-24.0-YB1-$model-live.iso"
# Retain the hybrid BIOS/UEFI layout, including the ESP in the partition table.
xorriso -abort_on FAILURE -indev "$source_iso" -outdev "$name" \
    -rm /lineage/install-live.id -- -map tree / -boot_image any replay
mount -o loop,ro "$name" image
mount -o loop,ro,noload image/lineage/system.img system
bash "$here/verify.sh" "$model" "$work" "$kit"
umount system
umount image
if [[ ${5:-} = --portable ]]; then
    bash "$here/portable.sh" "$model"
    mv portable/*.img portable/*.img.sha256 "$out/"
fi
umount base
sha256sum "$name" > "$name.sha256"
mv "$name" "$name.sha256" "$out/"
echo "Verified $out/$name"
