#!/bin/bash
# Build the 100 MB start partition: GRUB, the project's kernel and startup image, and yogafix.img.
# usage: build-bootloader2.sh ISO YOGAFIX.img GRUB_MKIMAGE OUT.img [root|noroot] [radio]
#   noroot  tell the kernel never to start KernelSU, so nothing on the tablet can get root through it
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); w=$(mktemp -d); I=$4
trap 'umount "$w/iso" 2>/dev/null || true; rmdir "$w/iso"; rm -rf "$w"' EXIT
mkdir "$w/iso"; mount -o loop,ro "$1" "$w/iso"
cat > "$w/embedded.cfg" <<'E'
search --no-floppy --set=root --file /lineage/yogabook-boot.id
set prefix=($root)/boot/grub
configfile ($root)/boot/grub/grub.cfg
E
echo yogabook > "$w/id"
"$3" -O x86_64-efi -o "$w/bootx64.efi" -c "$w/embedded.cfg" -p /boot/grub \
  part_gpt part_msdos fat ext2 normal linux chain search search_fs_file search_label configfile echo test ls cat all_video efi_gop efi_uga gfxterm font reboot halt efifwsetup minicmd sleep loadenv
rm -f "$I"; truncate -s $((102400 * 1024)) "$I"; mkfs.fat -F 32 -n YB_BOOT "$I" > /dev/null
mmd -i "$I" ::EFI ::EFI/BOOT ::boot ::boot/grub ::lineage
mcopy -i "$I" "$w/bootx64.efi" ::EFI/BOOT/bootx64.efi
cp "$here/startup/grub.cfg" "$w/grub.cfg"
if [ "${5:-}" = noroot ]; then
  sed -i 's/ rdinit=\/yogafix$/ initcall_blacklist=kernelsu_init,kernelsu_init_early&/' "$w/grub.cfg"
  [ "$(grep -c initcall_blacklist "$w/grub.cfg")" = "$(grep -c '^ *linux ' "$w/grub.cfg")" ]
fi
if [ "${6:-}" = radio ]; then
  sed -i 's/ rdinit=\/yogafix$/ yogabook.restore_radio=1&/' "$w/grub.cfg"
fi
mcopy -i "$I" "$w/grub.cfg" ::boot/grub/grub.cfg
{ printf '# GRUB Environment Block\ncam_try=0\n'; head -c 989 /dev/zero | tr '\0' '#'; } > "$w/grubenv"; [ "$(stat -c %s "$w/grubenv")" = 1024 ]   # GRUB only accepts exactly 1024 bytes
mcopy -i "$I" "$w/grubenv" ::boot/grub/grubenv
mcopy -i "$I" "$w/iso/lineage/kernel" "$w/iso/lineage/initrd.img" ::lineage/
mcopy -i "$I" "$2" ::lineage/yogafix.img
mcopy -i "$I" "$w/id" ::lineage/yogabook-boot.id
for f in kernel initrd.img; do mtype -i "$I" "::lineage/$f" | cmp - "$w/iso/lineage/$f"; done
mtype -i "$I" ::lineage/yogafix.img | cmp - "$2"
fsck.fat -n "$I" | tail -1; echo "built $I"
