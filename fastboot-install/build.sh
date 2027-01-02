#!/bin/bash
# Build everything that goes onto the tablet: the start partition and the Android partition.
# usage: sudo ./build.sh WORK_DIR [ADBKEY_PUB]
#   WORK_DIR    a folder on a Linux disk (not /mnt/c) with about 45 GB free
#   ADBKEY_PUB  optional: your PC's adbkey.pub, so the PC is approved for USB debugging from the first start
# Finished steps are skipped when you run it again. To repeat one, delete WORK_DIR/done-STEP.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); repo=$(dirname "$here"); bundle=$repo/bundle
[ "$(id -u)" = 0 ] || { echo "run this with sudo (it mounts disk images)"; exit 1; }
[ -n "${1:-}" ] || { sed -n '3,6p' "$0"; exit 1; }
[ -f "$bundle/kernel/kernel-7.4" ] || { echo "$bundle/kernel/kernel-7.4 not found; keep this folder inside the repository"; exit 1; }
key=${2:+$(realpath "$2")}; [ -z "$key" ] || [ -s "$key" ] || { echo "no such key file: $key"; exit 1; }
mkdir -p "$1"; work=$(realpath "$1"); out=$work/kit; mkdir -p "$out"
case $(stat -f -c %T "$work") in ext2/ext3|btrfs|xfs) ;; *) echo "WORK_DIR must be on a Linux disk (ext4, btrfs or xfs)"; exit 1;; esac
missing=; for c in git curl gcc awk make flex bison bc patch cpio busybox python3 modinfo modprobe strip setfattr e2fsck mke2fs mkfs.fat fsck.fat mcopy mtype ext2simg meson ninja unzip pkg-config; do command -v $c >/dev/null || missing="$missing $c"; done
mkimage=$(command -v grub2-mkimage || command -v grub-mkimage || true); [ -n "$mkimage" ] || missing="$missing grub-mkimage"
[ -z "$missing" ] || { echo "please install the packages that provide:$missing (see README.md)"; exit 1; }

iso=$work/lineage-pc-24.0-yogabook-gapps.iso; release=7.4.0-rc3-yogabook-dirty; kernel=$work/linux
step() { [ -e "$work/done-$1" ] && { echo "== $1: already done"; return; }; echo "== $1 $(date +%T)"; ( set -e; "do_$1" ); touch "$work/done-$1"; }

do_iso() {   # the project's release, in four parts, each checked
  cd "$work"; local base=https://github.com/balajigb1967/Yogabook-Lineage24PC/releases/download/iso-build-32 n=${iso##*/} p pids=()
  get() { curl -fsSL --retry 20 --retry-delay 2 --retry-all-errors -C - -o "$1" "$base/$1"; }
  rm -f SHA256SUMS.parts "$n.sha256"; get SHA256SUMS.parts; get "$n.sha256"
  if [ ! -f "$n" ] || ! sha256sum -c --quiet "$n.sha256"; then
    for p in 00 01 02 03; do get "$n.part.$p" & pids+=($!); done
    for p in "${pids[@]}"; do wait "$p"; done
    sha256sum -c SHA256SUMS.parts; cat "$n".part.0[0-3] > "$n"; sha256sum -c "$n.sha256"; rm -f "$n".part.0[0-3]
  fi
}
do_source() {   # the exact Linux version the project's kernel was built from
  [ -d "$kernel" ] || { git clone -q --depth 1 -b v7.4-rc3 https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git "$kernel.tmp"; mv "$kernel.tmp" "$kernel"; }
}
do_modules() {
  python3 -I "$here/tools/kernelinfo.py" "$bundle/kernel/kernel-7.4" "$work/kernel.config" "$work/kernel.symvers"
  bash "$here/startup/build-modules.sh" "$kernel" "$work/kernel.config" "$work/kernel.symvers" $release "$bundle/kernel/modules_74_flat.tar.xz" "$work/modules"
}
do_video()   { bash "$here/startup/build-video-driver.sh" "$work/video" "$iso" "$work/i965_drv_video.so"; }
do_system()  { bash "$here/system/build-system.sh" "$iso" "$work/modules" "$work/system.img" "$key"; }
do_boot() {
  bash "$here/startup/build-yogafix.sh" "$bundle/halo_keyboard/halo-keyboard-handler" "$work/modules" "$iso" "$work/yogafix.img" "$work/i965_drv_video.so" "$work/video"
  for mode in wifi radio; do
    suffix=; if [ "$mode" = radio ]; then suffix=-radio; fi
    for root in root noroot; do
      name=bootloader2$suffix; if [ "$root" = noroot ]; then name=$name-noroot; fi
      bash "$here/startup/build-bootloader2.sh" "$iso" "$work/yogafix.img" "$mkimage" "$out/$name.img" "$root" "$mode"
    done
  done
  (cd "$out"; sha256sum bootloader2{,-noroot,-radio,-radio-noroot}.img > "$work/boot.sha256")
}
do_userdata() {
  bash "$here/system/build-userdata.sh" "$iso" "$work/system.img" "$out/userdata-pieces"
  (cd "$work"; sha256sum system.img > userdata-system.sha256)
  (cd "$out"; sha256sum userdata-pieces/part-*.simg > "$work/pieces.sha256")
}

step iso & a=$!; step source & b=$!; wait $a; wait $b
step modules & a=$!; step video & b=$!; wait $a; wait $b
step system & a=$!; step boot & b=$!; wait $a; wait $b
step userdata
# Reuse the hashes recorded when the pieces were made. Rehashing skipped
# outputs here would silently bless a damaged kit on the next run.
[ -s "$work/boot.sha256" ] && [ -s "$work/pieces.sha256" ] && [ -s "$work/userdata-system.sha256" ] ||
  { echo 'Old work folder: clear done-boot and done-userdata, then rebuild'; exit 1; }
cat "$work/boot.sha256" "$work/pieces.sha256" > "$out/SHA256SUMS.new"
mv "$out/SHA256SUMS.new" "$out/SHA256SUMS.txt"
bash "$here/test/verify-build.sh" "$work"
echo "== finished $(date +%T). Copy this folder to the PC: $out"
