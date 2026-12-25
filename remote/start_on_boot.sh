#!/bin/bash
# =====================================================================
#  Make the radio start by itself when it is powered on.
#
#      cd ~/sbitx-remote && bash start_on_boot.sh
#
#  After this the radio comes up on its own and serves the page without
#  anyone logging in, and closing WinSCP can never take it down.
#  To undo:  sudo systemctl disable --now sbitx-radio.service
# =====================================================================
set -u
SB="$HOME/sbitx"
[ -x "$SB/sbitx" ] || { echo "!!! $SB/sbitx not found - build it first"; exit 1; }

sudo tee /etc/systemd/system/sbitx-radio.service >/dev/null <<UNIT
[Unit]
Description=sBitx radio
After=graphical.target network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$USER
WorkingDirectory=$SB
Environment=DISPLAY=:0
Environment=XAUTHORITY=$HOME/.Xauthority
ExecStart=$SB/sbitx
Restart=always
RestartSec=5

[Install]
WantedBy=graphical.target
UNIT

sudo systemctl daemon-reload
sudo systemctl enable sbitx-radio.service >/dev/null 2>&1
sudo systemctl restart sbitx-radio.service
sleep 4
if systemctl is-active --quiet sbitx-radio.service; then
  IP=$(hostname -I | awk '{print $1}')
  echo "=== the radio now starts on its own at power-on"
  echo "      https://$IP:8443/m.html"
  echo
  echo "  stop for now : sudo systemctl stop sbitx-radio"
  echo "  never again  : sudo systemctl disable --now sbitx-radio"
else
  echo "!!! it did not start. See why with:"
  echo "      systemctl status sbitx-radio --no-pager"
fi
