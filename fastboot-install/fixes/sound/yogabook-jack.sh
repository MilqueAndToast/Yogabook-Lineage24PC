#!/system/bin/sh
# SPDX-License-Identifier: MIT
# On the YB1-X90 and X91 the TS3A227E reports two independent ALSA jack controls.
# Read these, not the writable DAPM switches that audio init resets at boot.
export PATH=/system/bin:/vendor/bin
mixer=/vendor/bin/tinymix
[ -x "$mixer" ] || exit 0

find_card() {
    # X90 needs its platform driver. The X91 kernel already describes the codec.
    if [ ! -d /sys/bus/platform/devices/yogabook-x90-audio ]; then
        IFS= read -r product < /sys/class/dmi/id/product_name || return 1
        case "$product" in 'Lenovo YB1-X91F'|'Lenovo YB1-X91L') ;; *) return 1 ;; esac
    fi
    for dir in /proc/asound/card[0-9]*; do
        [ -r "$dir/id" ] && read -r id < "$dir/id" || continue
        [ "$id" = chtrt5677 ] || continue
        card=${dir##*card}
        [ -c "/dev/snd/controlC$card" ] && return 0
    done
    return 1
}

mix() {
    "$mixer" -D "$card" "$@" 2>/dev/null
}

# Check the whole route before disabling anything. Queue only changes,
# with the old path switched off before the new one is enabled.
route() {
    want=Off
    for name in "$@"; do
        shift
        if [ "$name" = -- ]; then
            want=On
            continue
        fi
        value=$(mix "$name") || return 1
        case "$value" in On|Off) ;; *) return 1 ;; esac
        [ "$value" = "$want" ] || set -- "$@" "$name" "$want"
    done
    while [ "$#" -gt 0 ]; do
        mix "$1" "$2" || return 1
        shift 2
    done
}

playback() {
    if [ "$1" = On ]; then
        route 'Speaker Switch' -- 'Headphone Switch'
    else
        route 'Headphone Switch' -- 'Speaker Switch'
    fi
}

# Leave the DMIC muxes, gain and shared capture path set by audio init.
capture() {
    if [ "$1" = On ]; then
        # IN1 feeds the analog ADC, not the digital loopback mixer.
        mix 'Stereo1 ADC1 Mux' 'ADC1/2' || return 1
        old='Int Mic'; from=2; new='Headset Mic'; to=1
    else
        old='Headset Mic'; from=1; new='Int Mic'; to=2
    fi
    route "$old Switch" "Sto1 ADC MIXL ADC$from Switch" "Sto1 ADC MIXR ADC$from Switch" -- \
          "$new Switch" "Sto1 ADC MIXL ADC$to Switch" "Sto1 ADC MIXR ADC$to Switch"
}

update() {
    hp=$(mix 'Headphone Jack') || return 1
    case "$hp" in
        On) mic=$(mix 'Headset Mic Jack') || mic= ;;
        Off) mic=Off ;;
        *) return 1 ;;
    esac
    if [ "$card:$hp" != "$last_hp" ]; then
        last_hp=
        playback "$hp" && last_hp=$card:$hp
    fi
    if [ "$card:$mic" != "$last_mic" ]; then
        last_mic=
        case "$mic" in
            On|Off) capture "$mic" && last_mic=$card:$mic ;;
        esac
    fi
    [ -n "$last_hp" ] && [ -n "$last_mic" ]
}

# Audio init can also call us once while it still holds its lock.
last_hp=
last_mic=
if [ "$1" = --once ]; then
    find_card && update
    exit $?
fi

while :; do
    if [ -d /dev/.yogabook_audio_init.lock ] || ! find_card; then
        last_hp=
        last_mic=
        sleep 5
    elif update; then
        sleep 1
    else
        # No reliable jack reading or incomplete route. Retry after a delay.
        sleep 5
    fi
done
