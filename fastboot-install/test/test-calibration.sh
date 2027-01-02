#!/bin/bash
# Exercise the Android loader against a fake module and sysfs snapshot. Never load a host module.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
cd "$w"
sed -e 's|^dir=.*|dir=./data|' -e 's|^result=.*|result=./snapshot|' \
    -e 's|/dev/kmsg|./log|' -e 's|insmod "|./mock-insmod "|g' \
    "$here/fixes/sound/yogabook-audio-load.sh" > loader
cat > mock-insmod <<'SH'
#!/bin/sh
shift
echo "$*" >> args
SH
chmod +x mock-insmod
r=0x06,0xc5,0xbb,0x93,0xf5,0x48,0x30
l=0x07,0xd0,0xbb,0x93,0xf5,0x48,0x30
cache=data/vibrator-cal
sh loader
[ ! -e "$cache" ]
echo "$r $l" > snapshot
sh loader
cmp snapshot "$cache"
[ "$(stat -c %a "$cache")" = 600 ]
sh loader
[ "$(tail -1 args)" = "right_cal=$r left_cal=$l" ]
echo "$l $r" > snapshot
sh loader calibrate=1
[ "$(tail -1 args)" = calibrate=1 ]
cmp snapshot "$cache"
for invalid in "$r" "$r $l extra" "$r 0xzz,${l#*,}"; do
    echo "$invalid" > "$cache"
    sh loader
    [ "$(tail -1 args)" = calibrate=0 ]
    cmp snapshot "$cache"
done
echo 'Calibration loader checks passed'
