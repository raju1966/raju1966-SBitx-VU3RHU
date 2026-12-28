#!/bin/bash
# =====================================================================
#  RADE V1 and V2 (FreeDV's newest modes) for the sBitx.
#
#      bash build_rade.sh            (install.sh runs this for you)
#
#  NOTHING IS DOWNLOADED and cmake is NOT needed. Everything is in this
#  folder:
#      parts/opus-1.6.1.tar.gz.*.part   Opus 1.6.1 with its model data
#      parts/rade-src.tar.xz.*.part     RADE source (freedv/rade_c)
#      parts/SHA256SUMS                 checksums of the joined files
#  (split into 8 MB parts only because GitHub's web upload refuses big files)
#      rade-nocmake/               builds it all with plain make
#      radex.c                     the radio's RADE wrapper
#  Only gcc, make, tar and xz are needed; an sBitx already has them, on
#  Debian Buster as well as later releases.
#
#  Result: ~/sbitx/rade/libradex.so (one file, RADE and Opus inside).
#  An older libradex.so is kept as libradex.so.old.
#  It then runs speech through RADE V1 and V2 and back, and times it.
#  If anything fails the radio is unchanged; 700D, 700E and 1600 still work.
# =====================================================================
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/sbitx/rade"
W="$HOME/rade_build"
say(){ echo; echo "=== $*"; }
fail(){ echo; echo "!!! RADE: $*"; echo "    The radio is unchanged. 700D, 700E and 1600 still work."; exit 1; }

for f in parts/SHA256SUMS parts/opus-1.6.1.tar.gz.00.part parts/rade-src.tar.xz.00.part radex.c rade-nocmake/Makefile rade-nocmake/rade_loopback.c; do
  [ -f "$HERE/$f" ] || fail "$f is missing from $HERE"
done
for t in gcc make tar xz sha256sum; do command -v $t >/dev/null || fail "$t is not installed"; done

say "Joining and checking the bundled RADE and Opus source"
rm -rf "$W"; mkdir -p "$W" || fail "could not create $W"
cat "$HERE"/parts/opus-1.6.1.tar.gz.*.part > "$W/opus-1.6.1.tar.gz" &&
cat "$HERE"/parts/rade-src.tar.xz.*.part   > "$W/rade-src.tar.xz" || fail "could not join the parts"
( cd "$W" && sha256sum -c "$HERE/parts/SHA256SUMS" ) || fail "a part is missing or damaged - download the repository again"
tar xJf "$W/rade-src.tar.xz" -C "$W" || fail "the RADE source did not unpack"

# Pi 4 and newer have NEON. Opus 1.6.1's ARMv8 NEON code does not compile
# for 32-bit ARM, so ARMv7 NEON is used, tuned for the Pi's CPU. If that
# build fails for any reason, the plain build is used instead.
PLAIN="-O3 -DNDEBUG"
NEON=""
if [ "$(uname -m)" != "aarch64" ] && grep -qw neon /proc/cpuinfo 2>/dev/null; then
  NEON="-O3 -DNDEBUG -march=armv7-a -mfpu=neon-vfpv4 -mfloat-abi=hard"
fi

build(){  # $1 = compiler flags
  say "Building RADE and Opus (about 10-20 minutes on a Pi 4 - leave it running)"
  echo "    flags: $1"
  ( cd "$HERE/rade-nocmake" && make RADE_SRC="$W/rade_c" OPUS_TGZ="$W/opus-1.6.1.tar.gz" \
        B="$W/build" OPT="$1" -j2 >"$W/build.log" 2>&1 )
}
OK=0
if [ -n "$NEON" ] && build "$NEON"; then OK=1
else
  [ -n "$NEON" ] && { echo "    NEON build did not finish - building without it"; rm -rf "$W/build"; }
  build "$PLAIN" && OK=1
fi
[ $OK = 1 ] && [ -f "$W/build/libradex.so" ] || { tail -15 "$W/build.log"; fail "the build failed (log: $W/build.log)"; }

say "Checking RADE V1 and V2 on this Pi"
RES=$("$W/build/rade_loopback" "$W/build/libradex.so" "$W/rade_c/input_sample.wav" 2>/dev/null | grep '^RADE')
[ -n "$RES" ] || fail "the loopback check did not run"
echo "$RES" | sed 's/^/    /'
python3 - "$RES" <<'PY'
import re,sys
bad=0
for l in sys.argv[1].splitlines():
    m=re.search(r'RADE (V\d).*\((\d+)%\).*tx (\d+)% rx (\d+)% of real time',l)
    if not m: continue
    v,s,tx,rx=m.group(1),int(m.group(2)),int(m.group(3)),int(m.group(4))
    ok = s>=90
    fast = max(tx,rx) < 60
    print("    %s: %s, %s" % (v, "decodes correctly" if ok else "DID NOT DECODE",
          "keeps up in real time" if fast else "TOO SLOW for real time on this Pi"))
    bad |= not ok
sys.exit(1 if bad else 0)
PY
[ $? = 0 ] || fail "RADE did not decode its own test signal"

mkdir -p "$DEST"
[ -f "$DEST/libradex.so" ] && mv -f "$DEST/libradex.so" "$DEST/libradex.so.old" && echo "    previous libradex.so kept as libradex.so.old"
cp -f "$W/build/libradex.so" "$DEST/libradex.so" || fail "could not install libradex.so"
cp -f "$W/build/rade_loopback" "$DEST/" 2>/dev/null
echo "    installed $DEST/libradex.so"
echo "    RADE and RAD2 are on FDVM (menu page M9)."
exit 0
