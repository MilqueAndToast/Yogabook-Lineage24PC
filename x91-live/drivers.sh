#!/usr/bin/env bash
# Reuse only the architecture-specific components of a trusted local kit.
# Run from the disposable build directory, with base and system mounted.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
kit=$1
fixes=$here/../fastboot-install/fixes
v=system/system/vendor
(
    cd "$kit"
    grep -Ex '[a-f0-9]{64}  bootloader2.img' SHA256SUMS.txt | sha256sum -c
)
mtype -i "$kit/bootloader2.img" ::lineage/kernel | cmp - base/lineage/kernel
mtype -i "$kit/bootloader2.img" ::lineage/yogafix.img | gzip -dc > drivers.cpio

# Extract by exact name to stdout. Never unpack the X90 boot scripts, ACPI
# changes, platform, camera, USB or touchscreen drivers onto the X91.
take() {
    local path=$1 file=component.${1##*.}
    cpio --quiet -i --to-stdout "yogafix-files/$path" < drivers.cpio > "$file"
    test -s "$file"
    if [[ $path == *.ko ]]; then
        [[ $(modinfo -F vermagic ./"$file" 2>/dev/null || :) == 7.4.0-rc3-yogabook-dirty\ * ]]
    fi
    if [[ -e $v/$path ]]; then
        test -f "$v/$path" && test ! -L "$v/$path" || exit 1
        cat "$file" > "$v/$path"
    else
        install -m 0644 "$file" "$v/$path"
        setfattr -n security.selinux -v u:object_r:vendor_file:s0 "$v/$path"
    fi
    cmp "$file" "$v/$path"
}

for lib in lib lib64; do
    test -s "$v/$lib/hw/vulkan.intel_hasvk.so"
    take "$lib/hw/vulkan.pc.so"
    nm -D "$v/$lib/hw/vulkan.pc.so" | grep -E ' D HMI$'
done
take lib64/i965_drv_video.so
for m in $(sed -n 's/^load //p' "$fixes/thermal/yogabook-thermal.sh"); do
    take "lib/modules/$m.ko"
done

# Rebuild against this ISO's Android ABI, including X91 fold detection.
bash "$here/../fastboot-install/startup/build-camera-lib.sh" system camera.so
cat camera.so > "$v/lib64/libcamera_atomisp_shim.so"
python3 -I "$fixes/patch_android_files.py" --camera-only "$v" "$v"
