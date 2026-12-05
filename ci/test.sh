#!/bin/bash
# runs inside the emulator job: install, walk every screen, screenshot, collect crashes
set -x
OUT=out/shots; mkdir -p $OUT
APK=app/build/outputs/apk/release/app-release.apk
adb install -r $APK
adb logcat -c
SIZE=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); W=${SIZE%x*}; H=${SIZE#*x}
DPI=$(adb shell wm density | grep -o '[0-9]*' | tail -1)
dp() { echo $(( $1 * DPI / 160 )); }
shot() { sleep ${2:-1.6}; adb exec-out screencap -p > $OUT/$1.png; }
adb shell am start -n com.londia.app/.IconDark; shot 01_splash 6
adb shell input swipe $((W/2)) $((H*8/10)) $((W/2)) $((H*2/10)) 250; shot 02_shop 2.5
adb shell input tap $((W/2)) $((H*35/100)); shot 03_shop_expanded 2
adb shell input tap $((W/2)) $((H*30/100)); shot 03b_collapsed 1.5
adb shell input swipe $((W/2)) $((H*45/100)) $((W/2)) $((H*20/100)) 200; shot 03c_next_item 1.5
adb shell input swipe $((W/2)) $((H*50/100)) $((W/2)) $((H*22/100)) 500; shot 03d_next_slow 1.5
NAV=$(dp 48); TABY=$((H - NAV - $(dp 28)))
for i in 1 2 3 4; do adb shell input tap $(( W*(2*i+1)/10 )) $TABY; shot 0$((i+3))_tab$i 2; done
adb shell input tap $(( W*1/10 )) $TABY; sleep 1
adb shell input tap $((W/2)) $(( $(dp 24) + $(dp 28) )); shot 08_settings 2
adb shell input tap $((W/2)) $(( $(dp 24) + $(dp 28) )); sleep 1
adb shell input tap $(( W*3/10 )) $TABY; sleep 1.5; adb shell input swipe $((W/2)) $((H*40/100)) $((W/2)) $((H*15/100)) 300; shot 09a_index_next 1.5; adb shell input tap $((W/2)) $((H*30/100)); shot 09_index_expanded 2
adb shell input keyevent 4; sleep 1
adb shell input tap $(( W*5/10 )) $TABY; sleep 1.5; adb shell input tap $((W/2)) $((H*85/100)); shot 10_drops_tap 2
adb shell cmd uimode night yes; shot 11_dark 3
adb shell cmd uimode night no; sleep 2
adb shell input tap $(( W*1/10 )) $TABY; sleep 1; adb shell input tap $((W/2)) $(( $(dp 24) + $(dp 28) )); sleep 2
adb shell input tap $(( W*3/4 )) $(( $(dp 24) + $(dp 56) + $(dp 250) )); shot 12_auth 2.5
adb shell input keyevent 4; sleep 1; adb shell input keyevent 4; sleep 1
adb logcat -d -b crash > out/crash.txt
adb logcat -d | grep -E "AndroidRuntime|FATAL|com.londia|LDScroll" | head -300 > out/logcat.txt
echo "W=$W H=$H DPI=$DPI" > out/device.txt
if [ -s out/crash.txt ]; then echo CRASHED > out/test_status.txt; else echo OK > out/test_status.txt; fi
