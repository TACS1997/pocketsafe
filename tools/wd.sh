#!/bin/bash
# Waydroid test helper (Linux PC). usage: tools/wd.sh NAME [tap X Y | long X Y | swipe X1 Y1 X2 Y2 | back] ...
# Does the steps, then saves a screenshot to ${SHOTS:-/tmp/claude-1000/s/884005371875/scratchpad/shots}/NAME.png.
# Screen 1920x1040 (landscape).
# Waydroid sleeps when hidden ("Container: FROZEN"): run `waydroid show-full-ui &`. If adb says "No route to host" or start fails with
# DEAD_OBJECT: `waydroid session stop; waydroid show-full-ui &`, wait ~45 s, `adb connect 192.168.240.112:5555`.
dev=${WAYDROID_ADB:-192.168.240.112:5555}
a="timeout 30 $HOME/Android/Sdk/platform-tools/adb -s $dev"
out=${SHOTS:-/tmp/claude-1000/s/884005371875/scratchpad/shots}; mkdir -p "$out"
n=$1; shift
while [ $# -gt 0 ]; do case $1 in
 tap) $a shell input tap $2 $3; shift 3; sleep 1.5;;
 long) $a shell input swipe $2 $3 $2 $3 900; shift 3; sleep 1.5;;
 swipe) $a shell input swipe $2 $3 $4 $5 400; shift 5; sleep 1.5;;
 back) $a shell input keyevent 4; shift; sleep 1.5;;
 *) echo "unknown step $1"; exit 1;;
esac; done
$a shell screencap -p /sdcard/s.png 2>/dev/null; $a pull /sdcard/s.png "$out/$n.png" >/dev/null 2>&1 && echo "$out/$n.png"
