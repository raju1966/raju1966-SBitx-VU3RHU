#!/bin/bash
# Switches the radio's own screen off or on. Only the screen: the radio
# program keeps running, so the laptop page keeps working.
#   bash ~/sbitx/screen.sh off
#   bash ~/sbitx/screen.sh on
A="$1"
if [ "$A" != off ] && [ "$A" != on ]; then
  echo "use:  bash ~/sbitx/screen.sh off    or    bash ~/sbitx/screen.sh on"; exit 1
fi
BL="${BL_DIR:-/sys/class/backlight}"
done=""

# 1. a panel with its own backlight (the Pi touch displays): switch the light
for b in "$BL"/*; do
  [ -e "$b/bl_power" ] || continue
  v=0; [ "$A" = off ] && v=4          # 0 = lit, 4 = dark
  if { echo $v > "$b/bl_power"; } 2>/dev/null || echo $v | sudo -n tee "$b/bl_power" >/dev/null 2>&1; then
    done="backlight $(basename "$b")"
  fi
done

# 2. otherwise ask the desktop to blank the monitor
if [ -z "$done" ]; then
  U=$(id -u); export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$U}"
  if command -v wlopm >/dev/null 2>&1; then
    for w in "$XDG_RUNTIME_DIR"/wayland-[0-9]; do
      [ -S "$w" ] || continue
      WAYLAND_DISPLAY=$(basename "$w") wlopm --$A '*' >/dev/null 2>&1 && done="monitor power (wlopm)" && break
    done
  fi
fi
if [ -z "$done" ] && command -v xset >/dev/null 2>&1; then
  if [ "$A" = off ]; then DISPLAY=:0 xset dpms force off 2>/dev/null && done="monitor power (xset)"
  else DISPLAY=:0 xset dpms force on 2>/dev/null && DISPLAY=:0 xset s reset 2>/dev/null; done="monitor power (xset)"; fi
fi

if [ -z "$done" ]; then
  echo "!!! could not switch the screen $A - nothing on this radio controls its power."
  echo "    Backlights seen: $(ls "$BL" 2>/dev/null | tr '\n' ' ')"
  exit 1
fi
echo "Screen $A ($done)."
[ "$A" = off ] && echo "The touch screen still works while dark - keep fingers off it."
pgrep -x sbitx >/dev/null && echo "Radio program: running (pid $(pgrep -x sbitx | head -1))" || echo "!!! the radio program is not running"
exit 0
