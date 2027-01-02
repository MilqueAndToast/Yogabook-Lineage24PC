#!/usr/bin/env bash
# Run the real initramfs interpreter and pc-init planner for each menu entry.
set -euo pipefail
model=$1
root=$2
shift 2
install_id=
if [[ -e initrd/x91-install ]]; then install_id=$(cat initrd/x91-install); fi
sed '/^B=\/bin\/busybox/,$d' initrd/init > guard
echo 'model=$1; product=$2; cmdline=$3; install_id=$4; check_live' >> guard
check() { initrd/bin/busybox sh guard "$model" "$1" "$2" "$install_id"; }
for menu; do
    n=0
    while IFS= read -r args; do
        check "Lenovo YB1-$model" "$args"
        if check 'Lenovo YB1-X90F' "$args" ||
           check "Lenovo YB1-$model" "$args pc.erase_install_emmc=1"; then exit 1; fi
        initrd/pc-init --plan "$root" "$args" > plan
        kind=tmpfs
        if [[ $args == *" pc.live=0 "* ]]; then
            [[ -n $install_id ]]
            kind=dir
            grep -qx data=lineage/userdata plan
            grep -qx metadata=lineage/metadata plan
        fi
        grep -qx "data_kind=$kind" plan
        grep -qx "metadata_kind=$kind" plan
        ((n+=1))
    done < <(sed -n 's/.*\(androidboot.hardware=pc[^"]*\).*/\1/p' "$menu")
    expected=4
    if [[ $model = X91L ]]; then ((expected+=1)); fi
    if [[ -n $install_id ]]; then ((expected+=1)); fi
    [[ $n = "$expected" ]]
    echo "Checked $n $model entries in $menu"
done
