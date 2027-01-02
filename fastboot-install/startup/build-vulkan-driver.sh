#!/bin/sh
# usage: build-vulkan-driver.sh VIDEO_DIR SYSTEM_DIR OUT_VENDOR_DIR
# Reuse build-video-driver.sh's cache and build-yogafix.sh's mounted system.img.
set -eu
fail() { echo "Vulkan dispatcher: $*" >&2; exit 1; }
[ "$#" = 3 ] || fail "expected VIDEO_DIR SYSTEM_DIR OUT_VENDOR_DIR"
here=$(cd "$(dirname "$0")/.." && pwd)
video=$1
vendor=$2/system/vendor
out=$3
tools=$video/android-ndk-r29/toolchains/llvm/prebuilt/linux-x86_64/bin
for tool in i686-linux-android35-clang x86_64-linux-android35-clang llvm-nm; do
    [ -x "$tools/$tool" ] || fail "missing $tools/$tool; run build-video-driver.sh first"
done
# libdrm 2.4.134, pinned as in build-video-driver.sh.
hash=ac5e74d157830eb8bee44c6a6bf3ad49774ef0dd2a72bdad74a8f20308b52a95
printf '%s  %s\n' "$hash" "$video/libdrm.tar.xz" | sha256sum -c --quiet ||
    fail "missing or incorrect cached libdrm.tar.xz"

w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
mkdir "$w/drm" "$w/hardware" "$w/log"
tar -xf "$video/libdrm.tar.xz" -C "$w/drm" --strip-components=1
src=$here/../upstream_device_tree/vulkan
cp "$src/driver_map.h" "$src/vulkan_pc.c" "$w/"
patch -s --batch --fuzz=0 -d "$w" -p1 < "$here/fixes/graphics/vulkan_pc_cht.patch" ||
    fail "cannot patch upstream vulkan_pc.c"
gcc -std=gnu11 -Wall -Wextra -Werror -I"$w" "$here/test/test_vulkan_dispatch.c" -o "$w/test-dispatch"
"$w/test-dispatch" || fail "host dispatch test failed"

# The NDK lacks the platform HAL headers. Declare only the module ABI used by
# the dispatcher. Check its exported size against the original for each ABI.
cat > "$w/hardware/hardware.h" <<'EOF'
#include <stdint.h>
#define HARDWARE_MODULE_TAG 0x48574d54u /* HWMT */
#define HARDWARE_HAL_API_VERSION 0x0100
#define HAL_MODULE_INFO_SYM HMI
#define HAL_MODULE_INFO_SYM_AS_STR "HMI"
typedef struct hw_device_t hw_device_t;
typedef struct hw_module_t hw_module_t;
typedef struct {
    int (*open)(const hw_module_t *, const char *, hw_device_t **);
} hw_module_methods_t;
struct hw_module_t {
    uint32_t tag;
    uint16_t module_api_version, hal_api_version;
    const char *id, *name, *author;
    hw_module_methods_t *methods;
    void *dso;
    uintptr_t reserved[25];
};
EOF
cat > "$w/hardware/hwvulkan.h" <<'EOF'
#define HWVULKAN_MODULE_API_VERSION_0_1 0x0001
#define HWVULKAN_HARDWARE_MODULE_ID "vulkan"
typedef struct { hw_module_t common; } hwvulkan_module_t;
EOF
cat > "$w/log/log.h" <<'EOF'
#include <android/log.h>
#define ALOGW(...) __android_log_print(ANDROID_LOG_WARN, "vulkan.pc", __VA_ARGS__)
#define ALOGE(...) __android_log_print(ANDROID_LOG_ERROR, "vulkan.pc", __VA_ARGS__)
EOF

hmi_size() {
    "$tools/llvm-nm" -D -S --defined-only "$1" |
        awk '$3 == "D" && $4 ~ /^HMI(@|$)/ { print $2; found=1 } END { if (!found) exit 1 }' ||
        fail "missing HMI export in $1"
}

for lib in lib lib64; do
    case $lib in
        lib) arch=i686 ;;
        lib64) arch=x86_64 ;;
    esac
    dir=$vendor/$lib
    for file in libdrm.so hw/vulkan.pc.so hw/vulkan.intel_hasvk.so; do
        [ -s "$dir/$file" ] || fail "missing $dir/$file in system.img"
    done
    stock=$(hmi_size "$dir/hw/vulkan.pc.so")
    hmi_size "$dir/hw/vulkan.intel_hasvk.so" >/dev/null
    so=$w/$lib/vulkan.pc.so
    mkdir "$w/$lib"
    "$tools/$arch-linux-android35-clang" -O2 -fPIC -shared -fvisibility=hidden -Wall -Wextra -Werror \
        -I"$w" -isystem "$w/drm" -isystem "$w/drm/include/drm" \
        -Wl,-soname,vulkan.pc.so,-z,defs,-z,max-page-size=16384,--build-id=none,--strip-all \
        -Wl,--allow-shlib-undefined "$w/vulkan_pc.c" "$dir/libdrm.so" -ldl -llog -o "$so" ||
        fail "could not link $arch dispatcher against vendor libdrm"
    built=$(hmi_size "$so")
    [ "$built" = "$stock" ] || fail "$arch HMI size differs from stock ($built vs $stock)"
done

# Stage only after both builds and all checks succeed.
for lib in lib lib64; do
    install -Dm755 "$w/$lib/vulkan.pc.so" "$out/$lib/hw/vulkan.pc.so"
done
echo "built Vulkan dispatchers for x86 and x86_64"
