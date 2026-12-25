#!/bin/bash
# Checks FreeDV (700D, 700E, 1600) and RADE on this sBitx.
# Read-only: it changes nothing in ~/sbitx and does not touch the radio program.
#   cd ~/sbitx-fdv-check && bash check.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
. /etc/os-release 2>/dev/null
echo "System          : ${PRETTY_NAME:-unknown}, $(uname -m)"
S="$HOME/sbitx/sbitx"
if [ ! -x "$S" ]; then echo "Radio program   : MISSING ($S)"
elif ldd "$S" 2>/dev/null | grep -q codec2; then echo "Radio program   : built WITH FreeDV ($(ldd "$S" | awk '/codec2/{print $3; exit}'))"
else echo "Radio program   : built WITHOUT FreeDV (not linked to codec2)"; fi

H=$(ls /usr/local/include/codec2/freedv_api.h /usr/include/codec2/freedv_api.h 2>/dev/null | head -1)
LIB=$(ldconfig -p 2>/dev/null | awk '/libcodec2\.so /{print $NF; exit}')
if [ -z "$H" ] || [ -z "$LIB" ]; then
  echo "codec2          : NOT installed - FreeDV cannot run"
else
  I=$(dirname "$(dirname "$H")"); L=$(dirname "$LIB")
  echo "codec2          : $LIB"
  if gcc -O2 -o /tmp/fdvcheck "$HERE/fdvcheck.c" -I"$I" -L"$L" -Wl,-rpath,"$L" -lcodec2 -lm 2>/tmp/fdvcheck.err; then
    timeout 120 /tmp/fdvcheck
  else echo "FreeDV test     : could not be built:"; head -3 /tmp/fdvcheck.err; fi
fi

R=""; for p in "$HOME/sbitx/rade/libradex.so" "$HOME/sbitx/libradex.so"; do [ -f "$p" ] && R="$p"; done
if [ -z "$R" ]; then echo "RADE            : NOT built (no libradex.so)"
else
  MISS=$(ldd "$R" 2>/dev/null | grep "not found")
  if [ -n "$MISS" ]; then echo "RADE            : built but CANNOT LOAD - missing: $(echo "$MISS" | awk '{print $1}' | tr '\n' ' ')"
  else echo "RADE            : built and loads ($R)"; fi
fi
LB="$HOME/sbitx/rade/rade_loopback"; WAV="$HOME/rade_build/rade_c/input_sample.wav"
[ -f "$WAV" ] || WAV="$HOME/rade_c/input_sample.wav"
if [ -n "$R" ] && [ -x "$LB" ] && [ -f "$WAV" ]; then
  timeout 600 "$LB" "$R" "$WAV" 2>/dev/null | grep '^RADE' | python3 -c "
import re,sys
for l in sys.stdin:
    m=re.search(r'RADE (V\d).*\((\d+)%\).*tx (\d+)% rx (\d+)% of real time',l)
    if m:
        v,s,tx,rx=m.group(1),int(m.group(2)),int(m.group(3)),int(m.group(4))
        n='RADE ' if v=='V1' else 'RAD2 '
        print('%s (%s)    : %s, transmit %d%% / receive %d%% of real time - %s' % (n,v,'WORKS' if s>=90 else 'DOES NOT DECODE',tx,rx,'OK' if max(tx,rx)<60 else 'TOO SLOW for this Pi'))
"
else echo "RADE test       : skipped (RADE not installed by the VU3RHU installer)"; fi
echo "Done - nothing was changed."
