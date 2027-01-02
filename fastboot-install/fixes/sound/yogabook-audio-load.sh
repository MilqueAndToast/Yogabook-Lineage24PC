#!/system/bin/sh
# SPDX-License-Identifier: MIT
# Run synchronously before the rest of pc-audio.sh claims the Yoga Book's pins.
module=/vendor/lib/modules/yogabook-x90-audio.ko
result=/sys/bus/platform/devices/yogabook-x90-audio/vibrator_cal
dir=/data/vendor/yogabook
cache=$dir/vibrator-cal

log() { echo "yogabook-audio: $*" > /dev/kmsg; }

# Seven bytes per chip, exactly as emitted by vibrator_cal. Never execute file contents.
read_pair() {
    IFS=' ' read -r right left < "$1" || return 1
    byte='0x[0-9a-f][0-9a-f]'
    motor="$byte,$byte,$byte,$byte,$byte,$byte,$byte"
    case "$right $left" in
        $motor" "$motor) return 0 ;;
        *) return 1 ;;
    esac
}

save_pair() {
    [ ! -d "$cache" ] && mkdir -p -m 700 "$dir" || return 1
    umask 077
    tmp=$(mktemp "$dir/.vibrator-cal.XXXXXX") || return 1
    if printf '%s %s\n' "$right" "$left" > "$tmp" && mv -f "$tmp" "$cache"; then
        return 0
    fi
    rm -f "$tmp"
    return 1
}

# A canonical record occupies 70 bytes including the newline. Reject extra lines and truncated records.
force=0
[ "$1" = calibrate=1 ] && force=1
if [ "$force" = 0 ] && [ -f "$cache" ] && [ ! -L "$cache" ] &&
        [ "$(stat -c %s "$cache")" = 70 ] && read_pair "$cache"; then
    if insmod "$module" "right_cal=$right" "left_cal=$left"; then
        [ -r "$result" ] || log "could not verify vibration restore, will retry next boot"
        exit 0
    fi
    # If the module rejected the parameters, still try to bring up the codec.
    [ ! -d /sys/module/yogabook_x90_audio ] || exit 1
    log "could not load with saved values, retrying without them"
fi

# No pair selects mode 0 even without the override. Leave the old file intact on failure.
insmod "$module" "calibrate=$force" || exit 1
if [ -r "$result" ] && read_pair "$result"; then
    save_pair || log "could not save vibration calibration, will retry next boot"
else
    log "no complete vibration calibration, will retry next boot"
fi
exit 0
