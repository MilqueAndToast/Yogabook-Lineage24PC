# Shared by the image builder and early boot, before Android scans init, VINTF,
# permissions or overlays. $1 is the mounted image's system directory, never /.
wifi_only() (
    cd "$1" || exit 1
    [ -d vendor/etc/init ] && [ -d product/overlay ] || exit 1
    stage=.yogafix-radio
    # iso-build-32 starts pc-modemd independently at late_start, unlike the source overlay.
    set -- "$2" vendor/etc/init/android.hardware.radio.xmm7260.rc vendor/etc/init/pc-modemd.rc \
        vendor/etc/vintf/manifest/android.hardware.radio.xmm7260.xml \
        vendor/etc/permissions/android.hardware.telephony.data.xml \
        product/overlay/PcTelephony*.apk
    action=$1
    shift
    if [ "$action" = pending ]; then
        [ ! -e "$stage" ] || exit 0
        for file do [ ! -e "$file" ] || exit 0; done
        exit 1
    fi
    [ "$action" = apply ] && [ ! -L "$stage" ] || exit 1

    # Keep original metadata by renaming on the same filesystem. Roll back a
    # failed move. After power loss, finish the group before starting Android.
    for file do
        [ ! -L "$file" ] && [ ! -L "$stage/${file##*/}" ] || exit 1
        [ ! -e "$file" ] || { [ -f "$file" ] && [ ! -e "$stage/${file##*/}" ]; } || exit 1
    done
    $B mkdir -p "$stage" || exit 1
    for file do
        [ -f "$file" ] || continue
        if ! $B mv "$file" "$stage/"; then
            for original do
                saved=$stage/${original##*/}
                [ ! -f "$saved" ] || $B mv "$saved" "$original" || exit 1
            done
            $B rmdir "$stage"
            exit 1
        fi
    done
    for file in "$stage"/pc-modemd.rc "$stage"/android.hardware.radio.xmm7260.rc "$stage"/android.hardware.radio.xmm7260.xml \
                "$stage"/android.hardware.telephony.data.xml "$stage"/PcTelephony*.apk; do
        $B rm -f "$file" || exit 1
    done
    $B rmdir "$stage"
)
