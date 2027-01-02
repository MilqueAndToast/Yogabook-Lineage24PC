radio_files="vendor/etc/init/android.hardware.radio.xmm7260.rc
vendor/etc/init/pc-modemd.rc
vendor/etc/vintf/manifest/android.hardware.radio.xmm7260.xml
vendor/etc/permissions/android.hardware.telephony.data.xml
product/overlay/PcTelephonyFrameworkOverlay.apk
product/overlay/PcTelephonySettingsOverlay.apk"
bringup=vendor/bin/yogabook-fixes.sh

# Shared by the image builder and early boot, before Android scans init, VINTF,
# permissions or overlays. $1 is the mounted image's system directory, never /.
wifi_only() (
    cd "$1" || exit 1
    [ -d vendor/etc/init ] && [ -d product/overlay ] || exit 1
    stage=.yogafix-radio
    # iso-build-32 starts pc-modemd independently at late_start, unlike the source overlay.
    action=$2
    set -- $radio_files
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

# The previous kit deleted the files. Restore them from the same release ISO
# shipped inside the new startup payload, even on an already stripped image.
radio_mode() (
    if [ "$restore" != 1 ]; then wifi_only "$1" "$2"; exit $?; fi
    cd "$1" || exit 1
    action=$2
    set -- $radio_files "$bringup"
    if [ "$action" = pending ]; then
        [ ! -e .yogafix-radio ] || exit 0
        for file do $B cmp -s "$R/$file" "$file" || exit 0; done
        exit 1
    fi
    [ "$action" = apply ] || exit 1
    for file do
        [ -s "$R/$file" ] && [ ! -L "$file" ] || exit 1
        [ ! -e "$file" ] || $B cmp -s "$R/$file" "$file" ||
            { [ "$file" = "$bringup" ] && $B cmp -s "$F/bin/yogabook-fixes.sh" "$file"; } || exit 1
    done
    if [ -e .yogafix-radio ]; then wifi_only . apply || exit 1; fi
    # Publish only complete, labelled files. A retry finishes an interrupted set.
    tmp=.yogafix-radio-new
    [ ! -L "$tmp" ] && $B mkdir -p "$tmp" || exit 1
    for file do
        $B cmp -s "$R/$file" "$file" && continue
        c=vendor_configs_file; m=644; g=0
        case "$file" in
            product/*) c=system_file;;
            "$bringup") c=vendor_file; m=755; g=2000;;
        esac
        new=$tmp/${file##*/}
        $B rm -f "$new" && $B cp "$R/$file" "$new" &&
            $B chown "0:$g" "$new" && $B chmod "$m" "$new" &&
            "${SETCTX:-/setctx}" "$new" "u:object_r:$c:s0" &&
            $B cmp -s "$R/$file" "$new" && $B mv "$new" "$file" || exit 1
    done
    $B rmdir "$tmp"
)
