#!/system/bin/sh
# The kernel's Yoga Book driver switches the keyboard off when it is folded behind the screen. It only starts once both the
# keyboard and the pen chip have answered. Sometimes the pen chip misses its only chance, so ask it again.
export PATH=/system/bin:/vendor/bin
S=/sys/bus/platform/devices/yogabook-touch-kbd-digitizer-switch; W=/sys/bus/i2c/drivers/i2c_hid_of
[ -d $S ] || exit 0
n=0
while [ ! -d $S/driver ] && [ $n -lt 10 ]; do
  n=$((n+1)); [ -d /sys/bus/i2c/devices/i2c-wacom/driver ] || echo i2c-wacom > $W/bind 2>/dev/null
  sleep 2
done
if [ -d $S/driver ]; then r="works"; else r="NOT working, the pen chip does not answer"; fi
echo "[YogaFold] keyboard switch $r, asked the pen chip again $n times" > /dev/kmsg
