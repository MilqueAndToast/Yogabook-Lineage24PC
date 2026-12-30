#!/system/bin/sh
# Go straight to the home screen when the tablet has just one profile, instead of asking which one at every start.
# The profile is started in the background first and shown once its storage is open. Android's own switch for this
# (persist.user.hsum_boot_strategy) shows it earlier, and then the home screen app crashes a few times at every start.
# A profile with a screen lock still asks for it. To always get the profile picker: setprop persist.yogabook.picker 1
export PATH=/system/bin:/vendor/bin
log() { echo "[YogaOwner] $*" > /dev/kmsg; }
[ "$(getprop persist.yogabook.picker)" = 1 ] && { log "profile picker kept"; exit 0; }
[ "$(am get-current-user)" = 0 ] || exit 0
ids=$(pm list users | sed -n 's/.*UserInfo{\([1-9][0-9]*\):.*/\1/p'); set -- $ids
[ $# = 1 ] || { log "$# profiles, picker kept"; exit 0; }
timeout 40 am start-user -w "$1" > /dev/null 2>&1
n=0; until open=$(am get-started-user-state "$1" | grep -c RUNNING_UNLOCKED); [ "$open" = 1 ] || [ $n -ge 10 ]; do n=$((n+1)); sleep 1; done
[ "$open" = 1 ] || { log "the profile is locked, picker kept"; exit 0; }
[ "$(am get-current-user)" = 0 ] || exit 0
am switch-user "$1" > /dev/null 2>&1; log "opened the only profile"
