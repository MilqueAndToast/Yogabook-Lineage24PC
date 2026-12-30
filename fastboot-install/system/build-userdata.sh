#!/bin/bash
# Build the Android partition (/lineage/ with system.img, kernel and startup image) and split it into pieces
# that the tablet's old bootloader can write.
# usage: build-userdata.sh ISO SYSTEM.img OUT_DIR
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); iso=$1; sys=$(realpath "$2"); t=$(dirname "$sys"); mkdir -p "$3"
KIB=55522304   # android_data on the 64 GB YB1-X90F: 111044608 sectors. prepare.sh checks your tablet against this.
raw=$t/userdata.raw; img=$t/userdata.simg; w=$(mktemp -d); mkdir "$w/iso" "$w/u"
trap 'umount "$w/u" 2>/dev/null || true; umount "$w/iso" 2>/dev/null || true; rmdir "$w/u" "$w/iso" "$w"' EXIT
mount -o loop,ro "$iso" "$w/iso"
rm -f "$raw" "$img"; truncate -s $(((KIB - 4096) * 1024)) "$raw"
# plain ext4 features only, so the stock 3.14 kernel can also open it
mke2fs -q -t ext4 -m 1 -L LINEAGE_PC -O ^metadata_csum,^metadata_csum_seed,^orphan_file,^64bit "$raw"
mount -o loop,rw,noatime "$raw" "$w/u"
mkdir -p "$w/u/lineage/userdata" "$w/u/lineage/metadata"
cp --sparse=never "$sys" "$w/u/lineage/system.img"; cp "$w/iso/lineage/kernel" "$w/iso/lineage/initrd.img" "$w/u/lineage/"
printf 'emmc\n' > "$w/u/lineage/install-emmc.id"; chmod 0444 "$w/u/lineage/install-emmc.id"
sync; cmp "$sys" "$w/u/lineage/system.img"; umount "$w/u"; e2fsck -fn "$raw" | tail -1
ext2simg "$raw" "$img"
python3 -I "$here/tools/split_sparse.py" "$img" "$raw" "$3"
rm -f "$raw" "$img"
