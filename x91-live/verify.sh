#!/usr/bin/env bash
# Inspect the remounted final ISO, including the partition firmware actually boots.
set -euo pipefail
model=$1
cd "$2"
here=$(cd "$(dirname "$0")" && pwd)
iso=lineage-pc-24.0-YB1-$model-live.iso
fail() { echo "X91 verify: $*" >&2; exit 1; }
[ ! -e image/lineage/install-live.id ]
[ -f "image/lineage/install-$model-live.id" ]
cmp base/lineage/kernel image/lineage/kernel
for path in EFI/BOOT/refind.conf boot/grub/{grub,loopback}.cfg lineage/refind_linux.conf lineage/initrd.img efi.img; do
    cmp "tree/$path" "image/$path"
done
report=$(xorriso -indev "$iso" -report_el_torito plain -report_system_area plain 2>/dev/null)
echo "$report"
grep -q 'BIOS  *y' <<< "$report"
grep -q 'UEFI  *y' <<< "$report"
esp=$(awk '/El Torito boot img : .*UEFI/ {print $NF}' <<< "$report")
[[ "$esp" =~ ^[0-9]+$ ]] && ((esp > 0)) || fail 'missing EFI boot offset'
[ "$(awk '/GPT start and size : +2 / {print $7, $8}' <<< "$report")" = "$((esp * 4)) 32768" ] || fail 'GPT and El Torito EFI regions disagree'
mtype -i "$iso@@$((esp * 2048))" ::/EFI/BOOT/refind.conf | cmp - tree/EFI/BOOT/refind.conf
mdir -i "$iso@@$((esp * 2048))" ::/EFI/BOOT/BOOTX64.EFI >/dev/null
[ ! -e initrd/emmc_install ]
cmp initrd/init "$here/init"
[ "$(cat initrd/x91-model)" = "$model" ]
initrd/bin/busybox sh -n initrd/init
initrd/pc-init --plan "$PWD/image" "pc.src=lineage pc.live=1 pc.id=$model-live" > plan
cat plan
grep -qx data_kind=tmpfs plan
grep -qx metadata_kind=tmpfs plan
if initrd/pc-init --plan "$PWD/image" "pc.src=lineage pc.live=1 pc.id=live" >/dev/null; then
    fail 'generic live marker still accepted'
fi

s=system/system
v=$s/vendor
grep -qx 'ro.adb.secure=1' "$s/system_ext/etc/build.prop"
for path in "$v/bin/yogabook-erase-emmc.sh" "$v/etc/adb_keys" "$s/product/etc/security/adb_keys"; do
    [ ! -e "$path" ]
done
if grep -rE '^[[:space:]]*[^#[:space:]].*(5555|erase_emmc|start adbd|adb_enabled)' \
        "$v/etc/init" "$v/bin/yogabook-fixes.sh"; then fail 'unexpected startup action'; fi
sh -n "$v/bin/yogabook-fixes.sh"
sh -n "$v/bin/yogabook-jack.sh"
grep -q 'Wired Headset' "$v/etc/primary_audio_policy_configuration.xml"
grep -q 'yogabook-jack.sh --once' "$v/bin/yogabook_audio_init.sh"
grep -q 'service yogabook_jack ' "$v/etc/init/yogabook-jack.rc"
[ -s "$v/usr/idc/Halo_Keyboard_Touchpad.idc" ]
[ -x "$v/bin/halo-keyboard-handler" ]
[ -s "$v/firmware/brcm/brcmfmac4356-pcie.LENOVO-Lenovo YB1-$model.txt" ]
. "$here/../fastboot-install/startup/wifi-only.sh"
case "$model" in
    X91F)
        if wifi_only "$s" pending; then fail 'radio files remain'; fi
        if grep -E 'cdc-wdm0|XMM7260' "$s/$bringup" ||
            grep -E '^(ro.telephony|telephony.active_modems|ro.com.android.mobiledata|net.tethering.noprovisioning)' "$v/build.prop"; then
            fail 'Wi-Fi image still configures a modem'
        fi ;;
    X91L)
        for f in $radio_files; do [ -s "$s/$f" ]; done
        grep -q 'cdc-wdm0' "$s/$bringup"
        grep -qx 'ro.com.android.mobiledata=false' "$v/build.prop"
        grep -qx '    disabled' "$v/etc/init/pc-modemd.rc"
        grep -qx 'on property:gsm.sim.state=LOADED && property:init.svc.vendor.radio-xmm7260=running && property:ro.boot.yogabook.modem=1' "$v/etc/init/android.hardware.radio.xmm7260.rc"
        [ "$(grep -rhE '^[[:space:]]*start pc-modemd$' "$v/etc/init" | wc -l)" = 1 ]
        [ -x "$v/bin/pc-modemd" ] && [ -x "$v/bin/hw/android.hardware.radio-service.xmm7260" ] || fail 'missing modem components' ;;
    *) fail 'unknown model' ;;
esac

for name in owner fold; do
    test -x "$v/bin/yogabook-$name.sh"
    sh -n "$v/bin/yogabook-$name.sh"
    grep -q "^service yogabook_$name " "$v/etc/init/yogabook-$name.rc"
done
cmp "$here/../fastboot-install/test/check-hardware.sh" "$v/bin/yogabook-check"
for path in lib/modules/{yogabook-x90-audio,hideep,dwc3-pci}.ko bin/{yogabook-audio-load,yogabook-cam,yogabook-usb}.sh; do
    [ ! -e "$v/$path" ] || fail "X90 component $path"
done
if [[ -n ${3:-} ]]; then
    cmp camera.so "$v/lib64/libcamera_atomisp_shim.so"
    grep -q 'width="3200" height="2400"' "$v/etc/external_camera_config.xml"
    grep -q 'quality="1080p"' "$v/etc/media_profiles_V1_0.xml"
    cmp "$here/../fastboot-install/fixes/thermal/yogabook-thermal.sh" "$v/bin/yogabook-thermal.sh"
    test -s "$v/etc/init/yogabook-thermal.rc"
    for path in lib{,64}/hw/vulkan.pc.so lib64/i965_drv_video.so $(awk '/^load / {for(i=2;i<=NF;i++) print "lib/modules/" $i ".ko"}' "$v/bin/yogabook-thermal.sh"); do
        cpio --quiet -i --to-stdout "yogafix-files/$path" < drivers.cpio | cmp - "$v/$path"
    done
else
    [ ! -e "$v/etc/init/yogabook-thermal.rc" ]
fi
bash "$here/check-entries.sh" "$model" "$PWD/image" image/boot/grub/{grub,loopback}.cfg \
    image/EFI/BOOT/refind.conf image/lineage/refind_linux.conf
