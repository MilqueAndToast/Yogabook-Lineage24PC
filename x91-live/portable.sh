#!/usr/bin/env bash
# Private build stage. Only create regular files under a new scratch directory.
set -euo pipefail
model=$1
here=$(cd "$(dirname "$0")" && pwd)
[[ $model = X91F || $model = X91L ]]
mkdir portable
cd portable
disk=lineage-pc-24.0-YB1-$model-portable.img
id=$model-$(tr -d '-' < /proc/sys/kernel/random/uuid)
python3 -I "$here/menus.py" "$model" esp --install-id "$id"
mkdir -p data/lineage mounted
ln ../tree/lineage/system.img data/lineage/system.img
touch "data/lineage/install-$id.id"
cp ../base/lineage/kernel esp/lineage/
cp -r ../base/EFI/BOOT/icons esp/EFI/BOOT/
cp ../base/EFI/BOOT/BOOTX64.EFI esp/EFI/BOOT/
echo "$id" > ../initrd/x91-install
(
    cd ../initrd
    find . -print0 | cpio --quiet --null -o -H newc | gzip -9 > ../portable/esp/lineage/initrd.img
)

# 12 GiB raw image. Keep one MiB at either end for primary and backup GPT.
start=129
size=$((12288-start-1))
truncate -s 12G "$disk"
sfdisk --no-reread --no-tell-kernel "$disk" <<TABLE
label: gpt
start=2048, size=262144, type=U, name="Yoga Book EFI"
start=$((start*2048)), size=$((size*2048)), type=L, name="$model Android"
TABLE
mkfs.fat -F 32 -n YB_BOOT -C boot.fat 131072
mcopy -i boot.fat -s esp/EFI esp/lineage ::/
fsck.fat -n boot.fat
dd if=boot.fat of="$disk" bs=1M seek=1 conv=notrunc,sparse status=none
offset=$((start*1048576))
mkfs.ext4 -q -F -b 4096 -m 0 -L "YB_$model" -d data -E offset="$offset" "$disk" "$((size*256))"
sfdisk --verify "$disk"
for file in EFI/BOOT/{BOOTX64.EFI,refind.conf} lineage/{kernel,initrd.img,refind_linux.conf}; do
    mtype -i "$disk@@1048576" "::/$file" | cmp - "esp/$file"
done
mkdir initrd
(cd initrd; gzip -dc ../esp/lineage/initrd.img | cpio --quiet -idm --no-absolute-filenames)
cmp initrd/init "$here/init"
[[ $(cat initrd/x91-install) = "$id" && $(cat initrd/x91-model) = "$model" && ! -e initrd/emmc_install ]]
loop=$(losetup --find --show --read-only --offset "$offset" --sizelimit "$((size*1048576))" "$disk")
trap 'if mountpoint -q mounted; then umount mounted; fi; losetup -d "$loop"' EXIT
e2fsck -fn "$loop"
mount -o ro,noload "$loop" mounted
cmp mounted/lineage/system.img ../tree/lineage/system.img
bash "$here/check-entries.sh" "$model" "$PWD/mounted" esp/EFI/BOOT/refind.conf esp/lineage/refind_linux.conf
if initrd/pc-init --plan "$PWD/mounted" "pc.src=lineage pc.id=$model-live pc.live=1" >/dev/null; then
    echo "Portable installation accepted the live ISO marker" >&2
    exit 1
fi
umount mounted
losetup -d "$loop"
trap - EXIT
sha256sum "$disk" > "$disk.sha256"
