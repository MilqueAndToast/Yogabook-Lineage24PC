#!/bin/bash
# Read-only verification of a completed, unpersonalized build. Run as root.
# usage: sudo bash test/verify-build.sh WORK_DIR
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(realpath "$1"); kit=$work/kit
cd "$here"
w=$(mktemp -d)
mkdir "$w"/{payload,system,iso,original,initrd,radio}
trap 'umount "$w/original" 2>/dev/null || true; umount "$w/system" 2>/dev/null || true; umount "$w/iso" 2>/dev/null || true; rmdir "$w/original" "$w/system" "$w/iso"; rm -rf "$w"' EXIT
(
    cd "$work"
    sha256sum -c --quiet lineage-pc-24.0-yogabook-gapps.iso.sha256
    sha256sum -c --quiet userdata-system.sha256
    cd kit
    cat ../boot.sha256 ../pieces.sha256 | cmp - SHA256SUMS.txt
    printf '%s\n' bootloader2{,-noroot,-radio,-radio-noroot}.img userdata-pieces/part-*.simg > "$w/files"
    cut -c67- SHA256SUMS.txt | cmp - "$w/files"
    sha256sum -c --quiet SHA256SUMS.txt
)
mount -o loop,ro "$work/lineage-pc-24.0-yogabook-gapps.iso" "$w/iso"
mount -o loop,ro,noload "$work/system.img" "$w/system"
mount -o loop,ro,noload "$w/iso/lineage/system.img" "$w/original"
(cd "$w/payload"; gzip -dc "$work/yogafix.img" | cpio --quiet -idm --no-absolute-filenames)
f=$w/payload/yogafix-files
S=$w/system/system; V=$S/vendor
. startup/wifi-only.sh
B=busybox
if wifi_only "$S" pending; then echo 'incomplete Wi-Fi cleanup'; exit 1; fi
cmp "$S/$bringup" "$f/bin/yogabook-fixes.sh"
for file in $radio_files "$bringup"; do
    cmp "$w/payload/radio-original/$file" "$w/original/system/$file"
done
for file in yogafix wifi-only.sh; do cmp "startup/$file" "$w/payload/$file"; done
for file in fixes/*.sh fixes/*/*.sh; do cmp "$file" "$f/bin/${file##*/}"; done
for file in fixes/*.rc fixes/*/*.rc; do cmp "$file" "$f/etc/init/${file##*/}"; done
for file in "$f"/bin/*.sh; do sh -n "$file"; done
for arch in lib lib64; do test -s "$f/$arch/hw/vulkan.pc.so"; done
cmp "$work/i965_drv_video.so" "$f/lib64/i965_drv_video.so"
test -s "$f/lib64/libcamera_atomisp_shim.so"
for mod in "$work"/modules/*.ko; do
    [[ $(modinfo -F vermagic "$mod") = 7.4.0-rc3-yogabook-dirty* ]]
    case ${mod##*/} in
        hideep.ko|lp855x_bl.ko) cmp "$mod" "$V/lib/modules/${mod##*/}";;
    esac
    [[ $mod = */lp855x_bl.ko ]] || cmp "$mod" "$f/lib/modules/${mod##*/}"
done
grep -qx 'ro.adb.secure=1' "$S/system_ext/etc/build.prop"
test ! -e "$V/bin/yogabook-erase-emmc.sh"
# Exercise both selections on a disposable tree with the actual initrd tools.
(cd "$w/initrd"; gzip -dc "$w/iso/lineage/initrd.img" |
    cpio --quiet -idm --no-absolute-filenames 'bin/busybox' './bin/busybox')
for file in $radio_files "$bringup"; do mkdir -p "$w/radio/${file%/*}"; done
cp "$S/$bringup" "$w/radio/$bringup"
(
    cd "$w/payload"
    export B="$w/initrd/bin/busybox" R="$w/payload/radio-original" F="$f" SETCTX="$w/payload/setctx"
    "$B" sh -ec '
        . ./wifi-only.sh
        restore=1
        radio_mode "$1" pending
        radio_mode "$1" apply
        if radio_mode "$1" pending; then exit 1; fi
        for file in $radio_files "$bringup"; do "$B" cmp "$R/$file" "$1/$file"; done
        restore=0
        radio_mode "$1" pending
        radio_mode "$1" apply
        if radio_mode "$1" pending; then exit 1; fi
    ' check "$w/radio"
)
echo 'System, startup payload, drivers and radio restore/cleanup verified'
for img in "$kit"/bootloader2{,-noroot,-radio,-radio-noroot}.img; do
    [ "$(stat -c %s "$img")" = 104857600 ]
    fsck.fat -n "$img" > /dev/null
    for file in kernel initrd.img; do mtype -i "$img" "::lineage/$file" | cmp - "$w/iso/lineage/$file"; done
    mtype -i "$img" ::lineage/yogafix.img | cmp - "$work/yogafix.img"
    mtype -i "$img" ::boot/grub/grub.cfg > "$w/menu"
    grep '^ *linux ' "$w/menu" > "$w/options"
    while IFS= read -r line; do
        [[ $line = *' rdinit=/yogafix' ]]
        root=0; radio=0
        [[ $line != *' initcall_blacklist=kernelsu_init,kernelsu_init_early '* ]] || root=1
        [[ $line != *' yogabook.restore_radio=1 '* ]] || radio=1
        if [[ $img = *-noroot.img ]]; then (( root == 1 )); else (( root == 0 )); fi
        if [[ ${img##*/} = bootloader2-radio* ]]; then (( radio == 1 )); else (( radio == 0 )); fi
    done < "$w/options"
    echo "${img##*/} filesystem, menu, kernel and startup images verified"
done
