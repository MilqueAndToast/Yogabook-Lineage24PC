#!/bin/bash
# Build the camera library: the project's src/camera_atomisp_shim.c with fixes/camera/shim.patch.
# usage: build-camera-lib.sh SYSTEM_DIR OUT.so
#   SYSTEM_DIR  the opened system.img; the Android libraries to link against come from there
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); L=$1/system/lib64; w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
mkdir "$w/src"; cp "$here/../src/camera_atomisp_shim.c" "$w/src/"; patch -s -d "$w" -p1 < "$here/fixes/camera/shim.patch"
gcc -O2 -fPIC -mtls-dialect=gnu -shared -nostdlib -fno-stack-protector -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 -fcf-protection=full \
  -Wl,-soname,libcamera_atomisp_shim.so -Wl,-z,relro -Wl,-z,noexecstack -Wl,-z,lazy -Wl,--no-as-needed -o "$2" "$w/src/camera_atomisp_shim.c" \
  "$L/libyuv.so" "$L/liblog.so" "$L/bootstrap/libdl.so" "$L/bootstrap/libc.so" 2> "$w/log" || { cat "$w/log"; exit 1; }
strip --strip-unneeded "$2"
# it must offer and need the same functions as the project's own copy, apart from the scaler and the photo marker
f() { nm -D "$1" | awk '{print $(NF-1), $NF}' | sort; }
new=$(comm -13 <(f "$1/system/vendor/lib64/libcamera_atomisp_shim.so") <(f "$2") | grep -vE '^U (I420Scale|memset|memcpy)(@|$)|^T find_camera_metadata_entry$' || true)
gone=$(comm -23 <(f "$1/system/vendor/lib64/libcamera_atomisp_shim.so") <(f "$2"))
[ -z "$new$gone" ] || { echo "camera library: unexpected functions: $new $gone"; exit 1; }
echo "built the camera library"
