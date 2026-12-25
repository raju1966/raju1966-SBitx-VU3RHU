#!/bin/bash
# =====================================================================
#  Run the radio without needing its own screen.
#
#      cd ~/sbitx-remote && bash run_headless.sh
#
#  The sBitx program is a GTK application and the web server lives
#  inside it, so it has to draw somewhere - but that somewhere does not
#  have to be the panel on the radio. This picks the best available:
#
#    1. a virtual screen (Xvfb), if the radio has it, so the panel is
#       not involved at all
#    2. otherwise the real X session with the panel blanked, which keeps
#       the program alive while the screen is dark
#
#  Either way it is started detached, so closing WinSCP or the terminal
#  does not take the radio down.
#
#  SBITX_NO_XVFB=1 forces route 2.
# =====================================================================
set -u
SB="$HOME/sbitx"
LOG="$HOME/sbitx-remote.log"
PIDF="$HOME/.sbitx-remote.pid"

[ -x "$SB/sbitx" ] || { echo "!!! $SB/sbitx not found - build it first"; exit 1; }

if [ "${1:-}" = "stop" ]; then
  if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null; then
    kill "$(cat "$PIDF")" 2>/dev/null; sleep 1
    kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null && kill -9 "$(cat "$PIDF")" 2>/dev/null
    rm -f "$PIDF"; echo "=== stopped"
  else
    rm -f "$PIDF"; echo "=== it was not running"
  fi
  exit 0
fi

# Is it already up? Checked by pid, so this works even on a radio without
# pgrep - an earlier version leaned on pgrep and called a healthy start a
# failure when it was missing.
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null; then
  echo "=== the radio is already running (pid $(cat "$PIDF"))"
  echo "    stop it with:  bash $0 stop"
  exit 0
fi

start_on(){                       # $1 = display
  cd "$SB" || exit 1
  DISPLAY="$1" nohup ./sbitx >>"$LOG" 2>&1 &
  local pid=$!
  echo "$pid" > "$PIDF"
  sleep 4
  if kill -0 "$pid" 2>/dev/null; then
    echo "=== running on display $1, detached (pid $pid, log: $LOG)"
    return 0
  fi
  rm -f "$PIDF"
  echo "!!! it did not stay up on $1. The end of $LOG says:"
  tail -5 "$LOG" 2>/dev/null | sed 's/^/    /'
  return 1
}

if [ "${SBITX_NO_XVFB:-0}" != "1" ] && command -v Xvfb >/dev/null 2>&1; then
  echo "=== Xvfb is here - giving the radio a virtual screen, the panel is not used"
  if ! [ -e /tmp/.X11-unix/X7 ]; then
    Xvfb :7 -screen 0 800x480x24 >/dev/null 2>&1 &
    sleep 2
  fi
  if ! start_on ":7"; then
    echo "=== the virtual screen did not work, falling back to the panel"
    start_on ":0" || exit 1
    BLANK=1
  fi
else
  echo "=== no Xvfb on this radio, so using the real session with the panel blanked"
  echo "    (the program needs X; blanking is safe, switching the panel off is not)"
  start_on ":0" || exit 1
  BLANK=1
fi

if [ "${BLANK:-0}" = "1" ] && command -v xset >/dev/null 2>&1; then
  DISPLAY=:0 xset s off          2>/dev/null
  DISPLAY=:0 xset -dpms          2>/dev/null
  DISPLAY=:0 xset dpms force off 2>/dev/null
  echo "=== panel blanked. Touching it wakes it; the program runs either way."
fi

IP=$(hostname -I 2>/dev/null | awk '{print $1}')
[ -n "${IP:-}" ] || IP="<the radio's address>"
echo
echo "  The radio is up without you needing its screen."
echo "      https://$IP:8443/m.html"
echo
echo "  stop it   : bash ~/sbitx-remote/run_headless.sh stop"
echo "  its log   : tail -f $LOG"
