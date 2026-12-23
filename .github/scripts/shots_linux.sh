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

# First run creates the database; then stop it and seed sample rows.
"$BIN" >/tmp/app1.log 2>&1 &
APP_PID=$!
sleep 12
kill $APP_PID || true
sleep 2

DB=$(find "$HOME" -name 'judicial_agenda.db' 2>/dev/null | head -1)
echo "database: $DB"
python3 .github/scripts/seed_db.py
if [ -n "$DB" ]; then
  cp /tmp/judicial_agenda.db "$DB"
else
  mkdir -p "$HOME/.local/share/com.ateflaw.agenda"
  cp /tmp/judicial_agenda.db "$HOME/.local/share/com.ateflaw.agenda/judicial_agenda.db"
fi

"$BIN" >/tmp/app2.log 2>&1 &
APP_PID=$!
sleep 14

WIN=$(xdotool search --onlyvisible --class . | tail -1)
echo "window: $WIN"
xdotool windowsize "$WIN" "$W" "$H"
xdotool windowmove "$WIN" 0 0
sleep 4

shot() { import -window root -crop "${W}x${H}+0+0" +repage "$OUT/$1.png"; echo "captured $1"; }

shot 01-home

# Open the first session card.
xdotool mousemove $((W / 2)) $((H * 45 / 100)) click 1
sleep 4
shot 02-session
xdotool key Escape
sleep 2

# Walk the four sections with horizontal drags (RTL page view).
for i in 1 2 3; do
  xdotool mousemove $((W * 85 / 100)) $((H / 2)) mousedown 1
  for x in 60 50 40 30 20 15; do
    xdotool mousemove $((W * x / 100)) $((H / 2))
    sleep 0.05
  done
  xdotool mouseup 1
  sleep 4
  shot "0$((i + 2))-section$i"
done

kill $APP_PID || true
ls -l "$OUT"
