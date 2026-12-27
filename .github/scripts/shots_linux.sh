#!/usr/bin/env bash
# Run the Linux build of the app in a phone-sized window under Xvfb and capture
# the real screens. Used when the Android emulator cannot boot (no KVM).
set -euxo pipefail

OUT=shots
W=430
H=932
mkdir -p "$OUT"

export DISPLAY=:99
Xvfb :99 -screen 0 520x1000x24 >/tmp/xvfb.log 2>&1 &
sleep 3

BIN=$(find build/linux -type f -name agenda -perm -u+x | head -1)
echo "binary: $BIN"

# First run creates the database file; then stop the app and seed sample rows.
"$BIN" >/tmp/app1.log 2>&1 &
APP_PID=$!
sleep 15
kill $APP_PID || true
sleep 2

DB=$(find "$HOME" -name 'judicial_agenda.db' 2>/dev/null | head -1 || true)
echo "database found at: ${DB:-none}"
python3 .github/scripts/seed_db.py
if [ -n "$DB" ]; then
  cp /tmp/judicial_agenda.db "$DB"
else
  mkdir -p "$HOME/.local/share/com.ateflaw.agenda"
  cp /tmp/judicial_agenda.db "$HOME/.local/share/com.ateflaw.agenda/judicial_agenda.db"
  echo "no existing database; wrote a new one"
fi

"$BIN" >/tmp/app2.log 2>&1 &
APP_PID=$!
sleep 18

WIN=$(xdotool search --onlyvisible --class . | tail -1)
echo "window: $WIN"
xdotool windowsize "$WIN" "$W" "$H"
xdotool windowmove "$WIN" 0 0
sleep 5

shot() { import -window root -crop "${W}x${H}+0+0" +repage "$OUT/$1.png"; md5sum "$OUT/$1.png"; }

shot 01-home

# The four shell sections live in a horizontal page view: drag it three times
# to reach التوكيلات، المحضرين، أعمال إدارية.
i=2
for step in 1 2 3; do
  xdotool mousemove 380 470 mousedown 1
  for x in 340 300 260 220 180 140 100 60; do
    xdotool mousemove "$x" 470
    sleep 0.06
  done
  xdotool mouseup 1
  sleep 6
  shot "0$i-section$step"
  i=$((i + 1))
done
