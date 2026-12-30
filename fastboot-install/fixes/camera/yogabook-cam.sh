#!/system/bin/sh
# Android has started completely, so tell the boot menu that starting with the corrected camera table works.
# If this never runs, the next start leaves the table out (and with it, the cameras).
export PATH=/system/bin:/vendor/bin
D=/dev/yb_boot; mkdir -p $D
for p in /dev/block/mmcblk[0-9]p2; do
  mount -t vfat -o rw,iocharset=iso8859-1 $p $D 2>/dev/null || continue
  if [ -f $D/lineage/yogabook-boot.id ] && grep -q '^cam_try=1' $D/boot/grub/grubenv; then
    { printf '# GRUB Environment Block\ncam_try=0\n'; head -c 989 /dev/zero | tr '\0' '#'; } > $D/boot/grub/grubenv
    sync; echo "[YogaCam] start confirmed" > /dev/kmsg
  fi
  umount $D
done
rmdir $D
echo "[YogaCam] $(cat /sys/class/video4linux/*/name 2>/dev/null | tr '\n' ',')" > /dev/kmsg
