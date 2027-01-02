#!/system/bin/sh
# SPDX-License-Identifier: MIT
# From fastboot-install after boot: adb shell sh < test/check-hardware.sh
# Repeat with headphones or a headset inserted. Read-only, no root required.
# Report only known states and counts. Never print raw calibration or logs.
exec 2>/dev/null
report() { printf '%s: %s\n' "$1" "$2"; }

presence() {
    if [ -e "$2" ] || [ -L "$2" ]; then
        report "$1" present
    elif [ -r "${2%/*}" ] && [ -x "${2%/*}" ]; then
        report "$1" absent
    else
        report "$1" unknown
    fi
}

property() {
    value=$(getprop "$1") || value=unknown
    case "$value" in
        0|1|true|false|running|stopped|restarting|stopping) ;;
        '') value='unset or hidden' ;;
        *) value=unknown ;;
    esac
    report "$1" "$value"
}

model=$(getprop ro.boot.yogabook.model)
case "$model" in
    X91F|X91L) ;;
    *) model=X90F ;;
esac
echo "YB1-$model baseline (unknown includes denied access)"
property sys.boot_completed
property init.svc.surfaceflinger
property init.svc.cameraserver
presence Wi-Fi /sys/class/net/wlan0
presence 'Halo handler' /vendor/bin/halo-keyboard-handler
presence 'DRM render node' /dev/dri/renderD128

echo 'Audio and jack routing'
audio=/sys/bus/platform/devices/yogabook-x90-audio
if [ "$model" = X90F ]; then presence 'X90 audio' "$audio"; fi
property init.svc.audioserver
property init.svc.yogabook_jack
# Match the jack listener if ALSA renumbered the card. Otherwise probe card 0.
card=0
for dir in /proc/asound/card[0-9]*; do
    if read -r id < "$dir/id" && [ "$id" = chtrt5677 ]; then
        card=${dir##*card}
        break
    fi
done
report 'Mixer card' "$card"
for control in 'Headphone Jack' 'Headset Mic Jack' 'Speaker Switch' 'Headphone Switch' 'Int Mic Switch' 'Headset Mic Switch'; do
    state=$(tinymix -D "$card" "$control") || state=unknown
    case "$state" in On|Off) ;; *) state=unknown ;; esac
    report "$control" "$state"
done

if [ "$model" != X90F ]; then
    echo 'X91 fold, haptics and cameras'
    presence 'Keyboard backlight' /sys/class/leds/ybwmi::kbd_backlight
    for device in GDIX1001:00 WCOM0019:00 DRV2604:00 DRV2604:01; do
        presence "$device driver" "/sys/bus/i2c/devices/i2c-$device/driver"
    done
    presence 'Right motor link' /dev/right_vibrator
    presence 'Left motor link' /dev/left_vibrator
    presence 'AtomISP' /sys/module/atomisp
    presence 'Front sensor' /sys/module/ov2740
    presence 'Rear sensor' /sys/module/ov8858
    presence 'i965 video' /vendor/lib64/i965_drv_video.so
    property init.svc.yogabook_halo
    property ro.boot.pc.live
    property ro.boot.yogabook.modem
else
    echo 'DRV2604L calibration'
    mode=unknown
    if read -r value < /sys/module/yogabook_x90_audio/parameters/calibrate; then
        case "$value" in Y) mode=calibration ;; N) mode=restore ;; esac
    fi
    report 'Vibration mode' "$mode"
    presence 'Right driver' /sys/bus/i2c/devices/i2c-drv2604l.0/driver
    presence 'Left driver' /sys/bus/i2c/devices/i2c-drv2604l.1/driver
    cache=/data/vendor/yogabook/vibrator-cal
    byte='0x[0-9a-f][0-9a-f]'
    motor="$byte,$byte,$byte,$byte,$byte,$byte,$byte"
    pair() {
        IFS= read -r record < "$1" || return 1
        case "$record" in
            $motor" "$motor) printf '%s' "$record" ;;
            *) return 1 ;;
        esac
    }
    live=$(pair "$audio/vibrator_cal")
    if [ -n "$live" ]; then
        report 'Right and left readback' valid
    else
        report 'Right and left readback' 'unavailable or invalid'
    fi
    if [ ! -r "$cache" ] || [ ! -f "$cache" ] || [ -L "$cache" ]; then
        report 'Saved pair' 'missing or inaccessible'
    elif [ "$(stat -c %s "$cache")" != 70 ] || ! saved=$(pair "$cache"); then
        report 'Saved pair' 'invalid or unreadable'
    elif [ -z "$live" ]; then
        report 'Saved pair' 'valid, comparison unavailable'
    elif [ "$live" = "$saved" ]; then
        report 'Saved pair' 'matches readback'
    else
        report 'Saved pair' 'differs from readback'
    fi
fi

echo 'Thermal (some drivers are optional or built in)'
property init.svc.yogabook_thermal
for module in intel_soc_dts_iosf intel_soc_dts_thermal x86_pkg_temp_thermal intel_powerclamp \
    int3400_thermal int3401_thermal int340x_thermal_zone processor_thermal_device_pci_legacy iTCO_wdt; do
    presence "$module" "/sys/module/$module"
done
zones=0
for zone in /sys/class/thermal/thermal_zone[0-9]*; do
    [ -d "$zone" ] || continue
    zones=$((zones + 1))
    read -r kind < "$zone/type" || kind=unknown
    case "$kind" in ''|*[!a-zA-Z0-9_.-]*) kind=unknown ;; esac
    read -r temp < "$zone/temp" || temp=
    case "${temp#-}" in ''|*[!0-9]*) temp=unknown ;; *) temp="$temp mC" ;; esac
    report "${zone##*/} ($kind)" "$temp"
done
report 'Visible thermal zones' "$zones"

echo 'Vulkan files (presence does not prove driver selection)'
property persist.yogabook.vulkan.disable
for lib in lib lib64; do
    presence "$lib Vulkan dispatcher" "/vendor/$lib/hw/vulkan.pc.so"
    presence "$lib Cherry Trail driver" "/vendor/$lib/hw/vulkan.intel_hasvk.so"
    presence "$lib Intel driver" "/vendor/$lib/hw/vulkan.intel.so"
done

if [ "$model" = X91L ]; then
    echo 'LTE (expect a radio and an opt-in data daemon)'
else
    echo 'Wi-Fi only (expect no LTE declarations, overlays, services or wait)'
fi
presence 'Radio init' /vendor/etc/init/android.hardware.radio.xmm7260.rc
presence 'Modem init' /vendor/etc/init/pc-modemd.rc
presence 'Radio VINTF' /vendor/etc/vintf/manifest/android.hardware.radio.xmm7260.xml
presence 'Telephony permission' /vendor/etc/permissions/android.hardware.telephony.data.xml
presence 'Radio binary (may remain inactive)' /vendor/bin/hw/android.hardware.radio-service.xmm7260
property init.svc.vendor.radio-xmm7260
property init.svc.pc-modemd
if [ -r /product/overlay ] && [ -x /product/overlay ]; then
    count=0
    for apk in /product/overlay/PcTelephony*.apk; do
        [ -e "$apk" ] && count=$((count + 1))
    done
    report 'PcTelephony overlays' "$count"
else
    report 'PcTelephony overlays' unknown
fi
grep -qE '^[[:space:]]*[^#[:space:]].*cdc-wdm0' /vendor/bin/yogabook-fixes.sh
case $? in
    0) report 'Modem wait marker' present ;;
    1) report 'Modem wait marker' absent ;;
    *) report 'Modem wait marker' unknown ;;
esac
