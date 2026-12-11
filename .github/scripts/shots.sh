#!/usr/bin/env bash
set -euxo pipefail

PKG="${PKG:-com.ateflaw.agenda}"
APK="${APK:-build/app/outputs/flutter-apk/app-debug.apk}"

mkdir -p shots
adb install -r "$APK"
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 || adb shell am start -n "$PKG/.MainActivity"
sleep 20

SIZE=$(adb shell wm size | tr -d '\r' | grep -o '[0-9]*x[0-9]*' | tail -1)
W=${SIZE%x*}
H=${SIZE#*x}
echo "screen ${W}x${H}"

adb exec-out screencap -p > shots/01-home.png

i=1
while [ "$i" -le 4 ]; do
  X=$(( W * (2 * i - 1) / 8 ))
  Y=$(( H - 70 ))
  adb shell input tap "$X" "$Y"
  sleep 5
  adb exec-out screencap -p > "shots/0$((i + 1))-tab$i.png"
  i=$(( i + 1 ))
done

ls -l shots
