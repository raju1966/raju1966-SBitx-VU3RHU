#!/bin/bash
# =====================================================================
#  Grant this radio permission to use realtime scheduling priorities.
#
#  WHY THIS IS NEEDED
#
#  The AI noise reduction has a hard deadline: RNNoise must process 100
#  frames every second, for as long as it is switched on. It runs on its
#  own thread, and until now that thread was created with ordinary
#  scheduling priority -- while sbitx puts its sound threads on SCHED_FIFO
#  at priority 99, the highest realtime priority Linux has. An ordinary thread gets the CPU only when
#  no realtime thread wants it, so the noise reduction was managing about
#  a third of the frame rate it needs, and the audio fluttered.
#
#  The code now asks for realtime priority 2 -- the realtime floor, below
#  every other realtime thread in the radio, above all ordinary work.
#  Linux only grants that if the account has an rtprio allowance. A stock
#  Raspberry Pi OS login has none, so this file gives it one.
#
#  Undo:  sudo rm /etc/security/limits.d/95-sbitx-realtime.conf
#         then restart the radio.
# =====================================================================

CONF=/etc/security/limits.d/95-sbitx-realtime.conf
WHO="${SUDO_USER:-${USER:-}}"
[ -n "$WHO" ] && [ "$WHO" != root ] || WHO="$(id -un)"
[ -n "$WHO" ] || WHO=pi

echo "Granting realtime scheduling to user '$WHO'"

{
  echo "# Installed by the sBitx VU3RHU build. Lets sbitx put its audio and"
  echo "# noise-reduction threads on realtime priorities. See enable_realtime.sh."
  echo "$WHO            -       rtprio          95"
  echo "$WHO            -       nice           -19"
  echo "@audio          -       rtprio          95"
  echo "@audio          -       nice           -19"
} | sudo tee "$CONF" >/dev/null 2>&1

if [ -f "$CONF" ]; then
  echo "    wrote $CONF"
else
  echo "    WARNING: could not write $CONF."
  echo "    AI noise reduction will still run, but may not keep up."
  echo "    To do it by hand:"
  echo "        sudo sh -c 'printf \"$WHO - rtprio 95\\n$WHO - nice -19\\n\" > $CONF'"
  exit 1
fi

# PAM applies limits.conf at login, so a restart of the radio is what makes
# it take effect. If sbitx is instead started by a systemd service, PAM
# limits are bypassed and the unit needs telling separately.
for U in $(systemctl list-unit-files --type=service --no-legend 2>/dev/null \
           | awk '{print $1}' | grep -i sbitx); do
  D="/etc/systemd/system/${U}.d"
  echo "    found service $U - raising its limits too"
  sudo mkdir -p "$D" 2>/dev/null
  { echo "[Service]"; echo "LimitRTPRIO=95"; echo "LimitNICE=-19"; } \
    | sudo tee "$D/95-sbitx-realtime.conf" >/dev/null 2>&1
  sudo systemctl daemon-reload 2>/dev/null
done

echo "    takes effect when the radio is restarted"
exit 0
