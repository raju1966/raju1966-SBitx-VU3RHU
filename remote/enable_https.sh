#!/bin/bash
# =====================================================================
#  HTTPS for the sBitx remote page - no packages needed
#
#      sudo bash enable_https.sh
#
#  Phones and tablets refuse to give a web page the microphone unless
#  the page arrived over https, so without this the tablet can listen
#  but not transmit.
#
#  nginx would normally do this, but this radio runs Raspbian Buster
#  whose package archive is no longer reachable, so nothing can be
#  installed. This uses a small proxy written against the Python
#  standard library, which is already on the radio.
# =====================================================================
set -u
[ "$(id -u)" = "0" ] || { echo "Run it with sudo:   sudo bash enable_https.sh"; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
PROXY="$HERE/tls_proxy.py"
[ -f "$PROXY" ] || PROXY="$(find "$HERE" -name tls_proxy.py 2>/dev/null | head -1)"
[ -n "$PROXY" ] && [ -f "$PROXY" ] || { echo "!!! tls_proxy.py not found next to this script."; exit 1; }

PORT=8443
CERTDIR=/etc/ssl/sbitx
DEST=/usr/local/bin/sbitx_tls_proxy.py
IP=$(hostname -I | awk '{print $1}')

command -v python3 >/dev/null 2>&1 || { echo "!!! python3 is not installed."; exit 1; }
python3 -c "import ssl" 2>/dev/null || { echo "!!! this python3 has no ssl module."; exit 1; }
command -v openssl >/dev/null 2>&1 || { echo "!!! openssl is not installed, so no certificate can be made."; exit 1; }
echo "=== python3 and openssl present, nothing to download"

install -m 755 "$PROXY" "$DEST"
mkdir -p "$CERTDIR"

if [ ! -f "$CERTDIR/sbitx.crt" ]; then
  echo "=== Making a certificate for $IP"
  # The addresses go in subjectAltName as well as the common name: browsers
  # ignore the common name, and without the SAN the page is refused outright
  # rather than merely warned about. Both the WiFi address and the cable one
  # are listed so the same certificate serves either route.
  openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
    -keyout "$CERTDIR/sbitx.key" -out "$CERTDIR/sbitx.crt" \
    -subj "/CN=$IP" \
    -addext "subjectAltName=IP:$IP,IP:169.254.10.1,DNS:sbitx.local,DNS:localhost" \
    >/dev/null 2>&1 || { echo "!!! could not create the certificate"; exit 1; }
  chmod 600 "$CERTDIR/sbitx.key"
else
  echo "=== Certificate already present, keeping it"
fi

cat > /etc/systemd/system/sbitx-https.service <<EOF
[Unit]
Description=HTTPS front end for the sBitx web interface
After=network.target

[Service]
ExecStart=/usr/bin/python3 $DEST --port $PORT --cert $CERTDIR/sbitx.crt --key $CERTDIR/sbitx.key
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable sbitx-https.service >/dev/null 2>&1
systemctl restart sbitx-https.service
sleep 2

if systemctl is-active --quiet sbitx-https.service; then
  echo
  echo "  DONE. On the tablet:"
  echo "      https://$IP:$PORT/m.html"
  [ -n "$(ip -4 addr show 2>/dev/null | grep 169.254.10.1)" ] && \
  echo "      https://169.254.10.1:$PORT/m.html    (over the cable)"
  echo
  echo "  The certificate is self-signed, so the browser warns once the"
  echo "  first time. Accept it and the microphone will work from then on."
else
  echo
  echo "!!! The proxy did not start. See why with:"
  echo "      systemctl status sbitx-https --no-pager"
fi
echo
echo "  To undo:  sudo systemctl disable --now sbitx-https.service"
