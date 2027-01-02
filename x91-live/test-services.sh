#!/bin/sh
# No real sysfs, Android services, storage or device privileges required.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir -p sys/bus/i2c/devices/i2c-GDIX1001:00/driver sys/bus/i2c/devices/i2c-WCOM0019:00 sys/class/leds
sed -e 's|=/sys/|=./sys/|g' -e 's|    sleep 2|    echo retry >> attempts|' "$here/yogabook-fold.sh" > fold
sh fold
[ "$(cat sys/bus/i2c/drivers_probe)" = i2c-WCOM0019:00 ]
[ "$(wc -l < attempts)" = 5 ]
rm attempts sys/bus/i2c/drivers_probe
mkdir sys/class/leds/ybwmi::kbd_backlight
sh fold
[ ! -e attempts ]
rmdir sys/class/leds/ybwmi::kbd_backlight
mkdir sys/bus/i2c/devices/i2c-WCOM0019:00/driver
sh fold
[ ! -e attempts ]
rmdir sys/bus/i2c/devices/i2c-WCOM0019:00/driver sys/bus/i2c/devices/i2c-GDIX1001:00/driver
sh fold
[ ! -e attempts ]

# No unexpected property values, subscriber information or raw mixer output.
sed -e 's|/sys/|./sys/|g;s|/proc/|./proc/|g;s|/vendor/|./vendor/|g;s|/data/|./data/|g' \
    "$here/../fastboot-install/test/check-hardware.sh" > check
getprop() {
    if [ "$1" = ro.boot.yogabook.model ]; then echo "$model"; else echo sensitive; fi
}
tinymix() { echo sensitive; }
for model in X91F X91L X90F sensitive; do
    ( set +e; . ./check ) > report
    if grep -q sensitive report; then exit 1; fi
    case $model in
        X91*) grep -q '^X91 fold' report; grep -q "^YB1-$model " report ;;
        *) grep -q '^DRV2604L calibration' report ;;
    esac
    case $model in
        X91L) grep -q '^LTE ' report ;;
        *) grep -q '^Wi-Fi only' report ;;
    esac
done
echo 'Fold and diagnostics checks passed'
