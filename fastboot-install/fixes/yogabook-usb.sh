#!/system/bin/sh
# Android debugging (adb) over the USB cable for the Yoga Book. Computers still need to be approved on the tablet.
# While this works, adbd uses the cable only and no longer listens on the network.
export PATH=/system/bin:/vendor/bin
M=/vendor/lib/modules; G=/config/usb_gadget/yb; F=/dev/usb-ffs/adb
say() { echo "[YogaUsb] $*" > /dev/kmsg; }
insmod $M/dwc3.ko; insmod $M/dwc3-pci.ko
i=0; U=
while [ $i -lt 20 ]; do U=$(ls /sys/class/udc 2>/dev/null | head -n 1); [ -n "$U" ] && break; sleep 1; i=$((i+1)); done
[ -n "$U" ] || { say "no USB device port found; PCI: $(cat /sys/bus/pci/devices/*/device | tr '\n' ' ')"; exit 0; }
say "device port $U, role $(cat /sys/class/usb_role/*/role 2>/dev/null)"
mkdir -p $G/strings/0x409 $G/configs/b.1/strings/0x409 $G/functions/ffs.adb
echo 0x18d1 > $G/idVendor; echo 0x4ee7 > $G/idProduct; echo 0x0200 > $G/bcdUSB; echo 0x0223 > $G/bcdDevice
s=$(getprop ro.serialno); echo "${s:-YOGABOOK}" > $G/strings/0x409/serialnumber
echo Lenovo > $G/strings/0x409/manufacturer; echo "Yoga Book Android 17" > $G/strings/0x409/product
echo adb > $G/configs/b.1/strings/0x409/configuration; echo 500 > $G/configs/b.1/MaxPower
echo 1 > $G/os_desc/use; echo 1 > $G/os_desc/b_vendor_code; echo MSFT100 > $G/os_desc/qw_sign
ln -s $G/functions/ffs.adb $G/configs/b.1/f1; ln -s $G/configs/b.1 $G/os_desc/b.1
mkdir -p $F; chmod 755 /dev/usb-ffs $F; mount -t functionfs -o rmode=0770,fmode=0660,uid=2000,gid=2000 adb $F || { say "functionfs mount failed"; exit 0; }
stop adbd; sleep 1; start adbd
last=
while true; do
  for r in /sys/class/usb_role/*/role; do [ "$(cat $r 2>/dev/null)" = none ] && echo device > $r; done
  pidof adbd > /dev/null || start adbd
  [ -e $F/ep1 ] && [ -z "$(cat $G/UDC)" ] && echo $U > $G/UDC
  now="$(cat /sys/class/udc/$U/state), role $(cat /sys/class/usb_role/*/role 2>/dev/null)"
  [ "$now" != "$last" ] && say "$now"; last=$now
  sleep 3
done
