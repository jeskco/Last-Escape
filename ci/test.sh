#!/bin/bash
set -x
OUT=out/shots; mkdir -p $OUT
adb install -r app/build/outputs/apk/release/app-release.apk
adb logcat -c
adb shell am start -n com.deckfall.game/.MainActivity
sleep 12; adb exec-out screencap -p > $OUT/01_launch.png
SIZE=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); A=${SIZE%x*}; B=${SIZE#*x}; W=$(( A>B?A:B )); H=$(( A>B?B:A ))
adb shell input tap $((W*1540/2400)) $((H*528/1080)); sleep 2; adb exec-out screencap -p > $OUT/02_menu.png
adb shell input tap $((W/2)) $((H*724/1080)); sleep 6; adb exec-out screencap -p > $OUT/03_game.png
adb shell input tap $((W/2)) $((H/2)); sleep 4; adb exec-out screencap -p > $OUT/03b_game.png
adb shell input swipe $((W*3/4)) $((H/2)) $((W*3/4-200)) $((H/2)) 400; sleep 2; adb exec-out screencap -p > $OUT/04_look.png
sleep 6; adb exec-out screencap -p > $OUT/05_later.png
adb logcat -d -b crash > out/crash.txt
adb logcat -d | grep -E "chromium|Console|FATAL|AndroidRuntime" | grep -v -E "Unable to find|Permission" | head -200 > out/logcat.txt
if [ -s out/crash.txt ]; then echo CRASHED > out/test_status.txt; else echo OK > out/test_status.txt; fi
