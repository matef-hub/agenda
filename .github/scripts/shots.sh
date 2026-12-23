#!/usr/bin/env bash
# Capture real screenshots from the app running on an Android emulator.
set -euxo pipefail

PKG="${PKG:-com.ateflaw.agenda}"
APK="${APK:-app-release.apk}"
OUT=shots

mkdir -p "$OUT"
adb wait-for-device

adb install -r "$APK"
adb shell am start -W -n "$PKG/.MainActivity" || adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1
sleep 12
adb shell am force-stop "$PKG"

# Put sample entries in the app's own database so the screens show real content.
adb root || true
sleep 3
adb wait-for-device
python3 .github/scripts/seed_db.py
UID_APP=$(adb shell stat -c %u "/data/data/$PKG" | tr -d '\r')
adb shell mkdir -p "/data/data/$PKG/databases"
adb shell rm -f "/data/data/$PKG/databases/judicial_agenda.db-wal" "/data/data/$PKG/databases/judicial_agenda.db-shm"
adb push /tmp/judicial_agenda.db "/data/data/$PKG/databases/judicial_agenda.db"
adb shell chown "$UID_APP:$UID_APP" "/data/data/$PKG/databases/judicial_agenda.db"
adb shell chmod 660 "/data/data/$PKG/databases/judicial_agenda.db"

adb shell am start -W -n "$PKG/.MainActivity"
sleep 14

SIZE=$(adb shell wm size | tr -d '\r' | grep -o '[0-9]*x[0-9]*' | tail -1)
W=${SIZE%x*}
H=${SIZE#x*}
echo "screen ${W}x${H}"

shot() { adb exec-out screencap -p > "$OUT/$1.png"; echo "captured $1"; }

shot 01-home

# Open the first session card to show one case with its data.
adb shell input tap $((W / 2)) $((H * 45 / 100))
sleep 4
shot 02-session
adb shell input keyevent KEYCODE_BACK
sleep 3

# Walk the four sections of the shell (RTL page view).
for i in 1 2 3; do
  adb shell input swipe $((W * 85 / 100)) $((H / 2)) $((W * 15 / 100)) $((H / 2)) 350
  sleep 4
  shot "0$((i + 2))-section$i"
done

ls -l "$OUT"
