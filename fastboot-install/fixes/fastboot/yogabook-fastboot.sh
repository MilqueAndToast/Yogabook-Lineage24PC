#!/system/bin/sh
# "adb shell setprop debug.yogabook.fastboot 1" restarts into fastboot, once: the boot menu reads fb_once and clears it.
export PATH=/system/bin:/vendor/bin
D=/dev/yb_fb; mkdir -p $D; ok=
for p in /dev/block/mmcblk[0-9]p2; do
  mount -t vfat -o rw,iocharset=iso8859-1 $p $D 2>/dev/null || continue
  if [ -f $D/lineage/yogabook-boot.id ] && [ -f $D/force_fastboot ] && [ -f $D/fastboot/loader.efi ]; then
    { printf '# GRUB Environment Block\ncam_try=0\nfb_once=1\n'; head -c 979 /dev/zero | tr '\0' '#'; } > $D/boot/grub/grubenv && ok=1
    sync
  fi
  umount $D
done
rmdir $D
if [ "$ok" ]; then echo "[YogaFastboot] restarting into fastboot" > /dev/kmsg; setprop sys.powerctl reboot
else echo "[YogaFastboot] startup files not found, nothing done" > /dev/kmsg; fi
