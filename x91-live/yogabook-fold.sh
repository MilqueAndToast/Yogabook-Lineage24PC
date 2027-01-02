#!/system/bin/sh
# A bound WMI driver deliberately detaches the keyboard or pen while folded.
# Only retry ACPI enumeration before the switch has registered its LED.
export PATH=/system/bin:/vendor/bin
led=/sys/class/leds/ybwmi::kbd_backlight
bus=/sys/bus/i2c
pen=i2c-WCOM0019:00
[ -d "$bus/devices/i2c-GDIX1001:00/driver" ] || exit 0
[ -d "$bus/devices/$pen" ] || exit 0
n=0
while [ ! -d "$led" ] && [ ! -d "$bus/devices/$pen/driver" ] && [ "$n" -lt 5 ]; do
    [ -d "$bus/devices/i2c-GDIX1001:00/driver" ] || exit 0
    echo "$pen" > "$bus/drivers_probe" || exit 1
    n=$((n+1))
    sleep 2
done
