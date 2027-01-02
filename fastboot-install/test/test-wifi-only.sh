#!/bin/sh
# Exercise the same pre-Android transaction used by Install and Update.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/startup/wifi-only.sh"
w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
cd "$w"
mkdir -p vendor/etc/init vendor/etc/vintf/manifest vendor/etc/permissions product/overlay
rc=vendor/etc/init/android.hardware.radio.xmm7260.rc
modem=vendor/etc/init/pc-modemd.rc
manifest=vendor/etc/vintf/manifest/android.hardware.radio.xmm7260.xml
feature=vendor/etc/permissions/android.hardware.telephony.data.xml
one=product/overlay/PcTelephonyFrameworkOverlay.apk
two=product/overlay/PcTelephonySettingsOverlay.apk
other=product/overlay/PcSettingsOverlay.apk
touch "$other"
B=
for f in "$rc" "$modem" "$manifest" "$feature" "$one" "$two"; do echo "$f" > "$f"; done
wifi_only . pending
# Simulate a failure after moving the first file. The original set must survive.
fail_move() {
    if [ "$1" = mv ] && [ "$2" = "$manifest" ]; then return 1; fi
    command "$@"
}
if B=fail_move wifi_only . apply; then exit 1; fi
for f in "$rc" "$modem" "$manifest" "$feature" "$one" "$two"; do [ "$(cat "$f")" = "$f" ]; done
# Power loss can leave a partially staged set. Repeating the update finishes it.
mkdir .yogafix-radio
mv "$rc" "$one" .yogafix-radio/
wifi_only . pending
wifi_only . apply
if wifi_only . pending; then exit 1; fi
for f in "$rc" "$modem" "$manifest" "$feature" "$one" "$two" .yogafix-radio; do [ ! -e "$f" ]; done
wifi_only . apply
[ -f "$other" ]
# Detect a removal-only update, even with no changed vendor payload.
touch "$feature"
wifi_only . pending
wifi_only . apply
[ ! -f "$feature" ]
echo 'Wi-Fi-only cleanup checks passed'

# Start with the state left by the old kit, without a saved copy in system.
R=$w/original; F=$w/patch; restore=1
mkdir -p vendor/bin "$F/bin"
echo patched > "$F/bin/yogabook-fixes.sh"
cp "$F/bin/yogabook-fixes.sh" "$bringup"
for f in $radio_files "$bringup"; do
    mkdir -p "$R/${f%/*}"
    echo "original $f" > "$R/$f"
done
# Simulate ownership and SELinux on unprivileged test hosts.
mock() {
    if [ "$1" = chown ]; then return 0; fi
    command "$@"
}
B=mock
SETCTX=false
radio_mode . pending
if radio_mode . apply; then exit 1; fi
[ ! -e "$rc" ]
SETCTX=true
radio_mode . apply
if radio_mode . pending; then exit 1; fi
for f in $radio_files "$bringup"; do cmp "$R/$f" "$f"; done
[ -x "$bringup" ] && [ ! -x "$one" ]
radio_mode . apply
echo unrelated > "$one"
if radio_mode . apply; then exit 1; fi
[ "$(cat "$one")" = unrelated ]
cp "$R/$one" "$one"
restore=0
radio_mode . pending
radio_mode . apply
if radio_mode . pending; then exit 1; fi
[ -f "$other" ]
echo 'Radio restore, retry and second cleanup passed'
