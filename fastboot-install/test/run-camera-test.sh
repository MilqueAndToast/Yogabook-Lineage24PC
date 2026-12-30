#!/bin/bash
# Test the camera library on this PC: every picture size, both cameras. Needs gcc and libyuv (Fedora: dnf install libyuv).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
mkdir "$w/src"; cp "$here/../src/camera_atomisp_shim.c" "$w/src/"; patch -s -d "$w" -p1 < "$here/fixes/camera/shim.patch"
yuv=$(ls /usr/lib64/libyuv.so* /usr/lib/*/libyuv.so* 2>/dev/null | head -1 || true); [ -n "$yuv" ] || { echo "libyuv not found"; exit 1; }
gcc -O2 -w -I"$w/src" -o "$w/test" "$here/test/shimtest.c" "$yuv" -ldl
"$w/test" "$w" | grep -E 'sizes ok|REFUSED|PASS'
