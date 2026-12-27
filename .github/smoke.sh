#!/bin/bash
# Probelauf im Emulator (411 dp breit, 420 dpi)
P=de.noad.noad_iptv; mkdir -p smoke
px(){ python3 -c "print(int($1*2.625))"; }
tap(){ adb shell input tap $(px $1) $(px $2); }
cap(){ adb exec-out screencap -p > smoke/$1.png; }
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb logcat -c
adb shell am start -W -n $P/.MainActivity; sleep 25; cap a_start
tap 200 205; sleep 15; cap b_live
adb shell input keyevent KEYCODE_HOME; sleep 5; cap c_pip
echo "PIP-STATUS:"; adb shell dumpsys activity activities | grep -iE "pinned|mLastReportedPictureInPictureMode|supportsEnterPip" | head -5
adb shell am start -W -n $P/.MainActivity; sleep 4; cap d_zurueck
tap 381 252; sleep 6; cap e_vollbild
adb shell input tap 1200 540; sleep 1; cap f_vollbild_steuerung
echo "LAUT VORHER:"; adb shell dumpsys audio | grep -A6 "STREAM_MUSIC" | grep -m1 -i "streamVolume\|Current"
adb shell input swipe 1900 800 1900 400 600; sleep 1
echo "LAUT NACHHER:"; adb shell dumpsys audio | grep -A6 "STREAM_MUSIC" | grep -m1 -i "streamVolume\|Current"
adb shell input keyevent KEYCODE_BACK; sleep 5; cap g_nach_vollbild
tap 123 868; sleep 6; cap h_filme
tap 370 868; sleep 3; cap i_mehr
echo "ABSTUERZE:"; adb logcat -d | grep -E "FATAL|AndroidRuntime|E/flutter|F libc" | head -20
exit 0
