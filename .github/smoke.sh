#!/bin/bash
# Probelauf im Emulator (411 dp breit, 420 dpi)
P=de.noad.noad_iptv; mkdir -p smoke
px(){ python3 -c "print(int($1*2.625))"; }
tap(){ adb shell input tap $(px $1) $(px $2); }
cap(){ adb exec-out screencap -p > smoke/$1.png; }
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell settings put global hide_error_dialogs 1
adb shell settings put secure immersive_mode_confirmations confirmed
sleep 20
for u in https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8 https://bitdash-a.akamaihd.net/content/sintel/hls/playlist.m3u8; do curl -sL -m 15 -o /dev/null -w "URL %{http_code} $u\n" $u; done
adb logcat -c
adb shell am start -W -n $P/.MainActivity; sleep 25; cap a_start
for i in 1 2 3; do adb exec-out screencap -p > /tmp/x.png; [ $(stat -c %s /tmp/x.png) -gt 75000 ] && break; tap 205 555; sleep 8; done
tap 200 205; sleep 25; cap b_live
adb shell input keyevent KEYCODE_HOME; sleep 10; cap c_pip
echo "PIP-STATUS:"; adb shell dumpsys activity activities | grep -iE "pinned|mLastReportedPictureInPictureMode|supportsEnterPip" | head -5
adb shell am start -W -n $P/.MainActivity; sleep 4; cap d_zurueck
tap 100 150; sleep 1; tap 381 255; sleep 6; cap e_vollbild
adb shell input tap 1200 300; sleep 1; cap f_vollbild_steuerung
echo "LAUT VORHER:"; adb shell dumpsys audio | grep -A6 "STREAM_MUSIC" | grep -m1 -i "streamVolume\|Current"
adb shell input swipe 1900 800 1900 400 600; sleep 1
echo "LAUT NACHHER:"; adb shell dumpsys audio | grep -A6 "STREAM_MUSIC" | grep -m1 -i "streamVolume\|Current"
adb shell input keyevent KEYCODE_BACK; sleep 5; cap g_nach_vollbild
tap 123 868; sleep 6; cap h_filme
tap 370 868; sleep 3; cap i_mehr
tap 200 394; sleep 1; cap j_pip_aus
tap 41 868; sleep 2; adb shell input keyevent KEYCODE_HOME; sleep 6; cap k_ohne_pip
echo "TON IM HINTERGRUND (Spieler in Zustand started):"; adb shell dumpsys audio | grep -E "AudioPlaybackConfiguration.*started" | head -3; echo "-"
adb shell am start -W -n $P/.MainActivity >/dev/null; sleep 12; cap l_wieder_da
adb shell input keyevent KEYCODE_HOME; sleep 2; adb shell am force-stop $P
echo "PLAYER:"; adb logcat -d | grep -E "noAd |Impeller|impeller|BufferQueue.*noad|MediaCodec.*rror" | cut -c1-260 | awk '!x[substr($0,32)]++' | head -150
echo "ABSTUERZE:"; adb logcat -d | grep -E "FATAL|AndroidRuntime|E/flutter|F libc" | head -20
exit 0
