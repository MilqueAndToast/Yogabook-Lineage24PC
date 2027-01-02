#!/bin/sh
# Run the watcher's routing code with a simulated card and mixer.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
cd "$w"
sed -n '/^route() {/,/^# Audio init/p' "$here/fixes/sound/yogabook-jack.sh" > routes
. ./routes
card=0
last_hp= last_mic=
mix() {
    [ "$1" != "${missing:-}" ] || return 1
    if [ "$#" = 1 ]; then
        if [ -e "$1" ]; then cat "$1"; else echo Off; fi
    else
        echo "$2" > "$1"
        echo "$1 $2" >> changes
    fi
}
check() { [ "$(mix "$1")" = "$2" ]; }
update
check 'Speaker Switch' On
check 'Int Mic Switch' On
echo On > 'Headphone Jack'
update
check 'Speaker Switch' Off
check 'Headphone Switch' On
check 'Int Mic Switch' On
echo On > 'Headset Mic Jack'
update
check 'Stereo1 ADC1 Mux' ADC1/2
check 'Headset Mic Switch' On
check 'Int Mic Switch' Off
check 'Sto1 ADC MIXL ADC2 Switch' Off
check 'Sto1 ADC MIXL ADC1 Switch' On
: > changes
update
[ ! -s changes ]
echo Off > 'Headphone Jack'
if missing='Speaker Switch' update; then exit 1; fi
check 'Headphone Switch' On
update
check 'Speaker Switch' On
check 'Headphone Switch' Off
check 'Int Mic Switch' On
check 'Headset Mic Switch' Off
echo 'Jack routing checks passed'
