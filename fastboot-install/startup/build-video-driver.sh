#!/bin/bash
# Build Intel's older video driver (i965) for Android, so the graphics chip decodes H.264, H.265 and VP8 video. The project's
# release has the Android side of hardware video, but no driver for this chip.
# usage: build-video-driver.sh DOWNLOAD_DIR ISO OUT.so
#   DOWNLOAD_DIR  sources and Google's Android build kit go here (about 800 MB to download, 3 GB unpacked)
#   ISO           the project's release; the driver is linked against the libdrm in its system.img
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); mkdir -p "$1"; d=$(realpath "$1"); iso=$(realpath "$2"); out=$(realpath -m "$3"); w=$(mktemp -d); o=$(mktemp -d); mkdir "$o/iso" "$o/system"
trap 'umount "$o/system" 2>/dev/null || true; umount "$o/iso" 2>/dev/null || true; rmdir "$o/system" "$o/iso" "$o"; rm -rf "$w"' EXIT
get() { [ -f "$d/$1" ] && echo "$3  $d/$1" | sha256sum -c --quiet 2>/dev/null || { curl -fsSL --retry 20 --retry-delay 2 --retry-all-errors -C - -o "$d/$1" "$2"; echo "$3  $d/$1" | sha256sum -c --quiet; }; }
ndk=$d/android-ndk-r29; T=$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin
[ -e "$d/ndk-ready" ] || { get ndk.zip https://dl.google.com/android/repository/android-ndk-r29-linux.zip 4abbbcdc842f3d4879206e9695d52709603e52dd68d3c1fff04b3b5e7a308ecf
  rm -rf "$ndk"; unzip -q "$d/ndk.zip" 'android-ndk-r29/toolchains/llvm/*' -d "$d"; touch "$d/ndk-ready"; rm "$d/ndk.zip"; }
get libdrm.tar.xz https://dri.freedesktop.org/libdrm/libdrm-2.4.134.tar.xz ac5e74d157830eb8bee44c6a6bf3ad49774ef0dd2a72bdad74a8f20308b52a95
get libva.tar.bz2 https://github.com/intel/libva/releases/download/2.22.0/libva-2.22.0.tar.bz2 e3da2250654c8d52b3f59f8cb3f3d8e7fb1a2ee64378dbc400fbc5663de7edb8   # the version the project's build uses
want=bf0fd25fe880c619a0595799535cf6d5f8391306   # 2.4.6 of the maintained copy; Intel stopped working on the original
[ -d "$d/i965" ] || { rm -rf "$d/i965.tmp"; git -c advice.detachedHead=false clone -q --depth 1 -b 2.4.6 https://github.com/irql-notlessorequal/intel-vaapi-driver "$d/i965.tmp"; mv "$d/i965.tmp" "$d/i965"; }
[ "$(git -C "$d/i965" rev-parse HEAD)" = $want ] || { echo "the driver source is not the expected version"; exit 1; }

mkdir -p "$w"/{drm,va,src,stub,obj,lib,pc,inc/va,inc/libdrm}
tar -xf "$d/libdrm.tar.xz" -C "$w/drm" --strip-components=1; tar -xf "$d/libva.tar.bz2" -C "$w/va" --strip-components=1
git -C "$d/i965" archive HEAD | tar -x -C "$w/src"; patch -s -d "$w/src" -p1 < "$here/fixes/video/one-layer-import.patch"
mount -o loop,ro "$iso" "$o/iso"; mount -o loop,ro "$o/iso/lineage/system.img" "$o/system"; cp "$o/system/system/vendor/lib64/libdrm.so" "$w/lib/"

# libdrm's Intel part goes into the driver, Android has no copy of it. It asks libpciaccess about old AGP graphics; that is left out.
cat > "$w/stub/pciaccess.h" <<'E'
#include <stddef.h>
struct pci_device { struct { unsigned long size; } regions[6]; };
static inline int pci_system_init(void) { return -1; }
static inline void pci_system_cleanup(void) {}
static inline struct pci_device *pci_device_find_by_slot(int a, int b, int c, int d) { return NULL; }
static inline int pci_device_probe(struct pci_device *d) { return -1; }
E
cc=$T/x86_64-linux-android35-clang
for c in intel_bufmgr intel_bufmgr_fake intel_bufmgr_gem intel_decode mm; do
  "$cc" -O2 -fPIC -w -DHAVE_LIBDRM_ATOMIC_PRIMITIVES=1 -DHAVE_VISIBILITY=1 -DMAJOR_IN_SYSMACROS=1 -DHAVE_OPEN_MEMSTREAM=1 -D_GNU_SOURCE \
    -I"$w/stub" -I"$w/drm" -I"$w/drm/include/drm" -I"$w/drm/intel" -c "$w/drm/intel/$c.c" -o "$w/obj/$c.o"
done
"$T/llvm-ar" rcs "$w/lib/libdrm_intel.a" "$w"/obj/*.o
cp "$w"/va/va/*.h "$w/va/va/drm/va_drm.h" "$w/inc/va/"; cp "$w"/drm/*.h "$w"/drm/include/drm/*.h "$w/drm/intel/intel_bufmgr.h" "$w/drm/intel/intel_aub.h" "$w/inc/libdrm/"
pc() { printf 'Name: %s\nDescription: %s\nVersion: %s\nCflags: -I%s -I%s\nLibs: %s\n' "$1" "$1" "$2" "$w/inc" "$w/inc/libdrm" "$3" > "$w/pc/$1.pc"; }
pc libdrm 2.4.134 "-L$w/lib -ldrm"; pc libdrm_intel 2.4.134 "$w/lib/libdrm_intel.a -L$w/lib -ldrm"; pc libva 1.22.0 ""
cat > "$w/cross.ini" <<E
[binaries]
c = '$cc'
ar = '$T/llvm-ar'
strip = '$T/llvm-strip'
pkg-config = 'pkg-config'
[properties]
pkg_config_libdir = '$w/pc'
[host_machine]
system = 'android'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
E
echo '{ global: __vaDriverInit_*; local: *; };' > "$w/drv.map"
{ meson setup "$w/bld" "$w/src" --cross-file "$w/cross.ini" --buildtype release -Dwith_x11=no -Dwith_wayland_drm=no -Dwith_gen4asm=no \
    -Dgenerations=custom -Dcustom_generations=gen6,gen7,gen75,gen8-lp -Ddriverdir=/vendor/lib64 \
    -Dc_args="-ffile-prefix-map=$w=." -Dc_link_args="-Wl,--allow-shlib-undefined,-z,max-page-size=16384,--version-script=$w/drv.map,--build-id=none"
  ninja -C "$w/bld"; } > "$w/log" 2>&1 || { grep -iE 'error|undefined' "$w/log" | head -20; exit 1; }
"$T/llvm-strip" --strip-unneeded -o "$out" "$w/bld/src/i965_drv_video.so"
"$T/llvm-nm" -D --defined-only "$out" | awk '{print $3}' | grep -qx __vaDriverInit_1_22 || { echo "video driver: start function missing"; exit 1; }
echo "built the video driver"
