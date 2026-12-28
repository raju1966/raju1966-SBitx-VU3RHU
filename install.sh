#!/bin/bash
# =====================================================================
#  sBitx v3 - VU3RHU custom build - ONE-COMMAND INSTALL
#
#      D=$(ls -t ~/raju1966-SBitx-VU3RHU*/install.sh ~/raju1966-SBitx-VU3RHU*/raju1966-SBitx-VU3RHU*/install.sh 2>/dev/null | head -1); if [ -n "$D" ]; then cd "$(dirname "$D")" && bash install.sh; else echo "Installer folder not found in your home folder - copy raju1966-SBitx-VU3RHU into /home/pi first"; fi
#
#  That line finds this folder whatever it is called: raju1966-SBitx-VU3RHU
#  (git clone), raju1966-SBitx-VU3RHU-main (GitHub's Download ZIP), or one
#  nested inside another by Windows. If there are several, the newest wins.
#
#  Installs everything in this repository on the radio:
#    - the DSP work (FMNT/FVLY, AINR, NRVL, NBVL, equaliser, bandwidth,
#      SWR sweep, meters) and the USB sound card handling
#    - FreeDV 700D, 700E and 1600, from the codec2 source bundled here
#      (no download, no cmake)
#    - remote operation from a laptop, phone or tablet (m.html over HTTPS)
#    - RADE V1 and V2 (RADE, RAD2), from the RADE and Opus source bundled
#      here (no download, no cmake), built and checked at the end
#
#  Safe to run again. ~/sbitx is backed up first. There is no "make clean":
#  the working radio program is kept until a new one has built.
# =====================================================================
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/sbitx"
STAMP=$(date +%Y%m%d_%H%M%S)
BACKUP="$HOME/sbitx_backup_$STAMP"
BUILD="vu3rhu-$(date +%y%m%d)"
say(){ echo; echo "=================================================="; echo "  $*"; echo "=================================================="; }
die(){ echo; echo "!!! $*"; exit 1; }

# ---- checks -------------------------------------------------------------
for f in sbitx.c sbitx_gtk.c ainr.c ainr.h usbaudio.c usbaudio.h Makefile \
         freedv/rade/build_rade.sh freedv/rade/parts/SHA256SUMS freedv/rade/parts/opus-1.6.1.tar.gz.00.part freedv/rade/parts/rade-src.tar.xz.00.part \
         freedv/Makefile.freedv freedv/freedv_ext.c freedv/freedv_ext.h \
         data/rnnoise_weights.bin remote/install.sh remote/files/remote_mic.c remote/web/m.html; do
  [ -f "$HERE/$f" ] || die "$f is missing from this folder - download the repository again."
done
[ -d "$DEST" ]             || die "No $DEST folder. Install the standard sBitx software first."
[ -f "$DEST/webserver.c" ] || die "$DEST does not look like the sBitx source."
[ -f "$DEST/ft8_lib/libft8.a" ] || [ -d "$DEST/ft8_lib" ] || echo "    note: $DEST/ft8_lib not found - the build may stop there."

# ---- 1. backup ------------------------------------------------------------
say "1/7  Backing up $DEST"
# Three copies of the radio as it is now, before anything is changed:
#   1. a folder on the Pi            ~/sbitx_backup_<date>_<time>
#   2. one file on the Pi            ~/sbitx_backup_<date>_<time>.tar.gz
#      (easy to drag to the laptop with WinSCP)
#   3. the same file on a USB stick, if one is plugged in
# restore.sh puts any of them back.
cp -a "$DEST" "$BACKUP" || die "could not back up $DEST - nothing has been changed."
echo "    folder : $BACKUP"
TGZ="$BACKUP.tar.gz"
if tar czf "$TGZ" -C "$HOME" "$(basename "$BACKUP")" 2>/dev/null; then
  echo "    file   : $TGZ ($(du -h "$TGZ" | cut -f1))"
else
  rm -f "$TGZ"; echo "    (the single-file copy could not be made; the folder copy is complete)"
fi
STICK=""
for d in /media/"${USER:-pi}"/* /media/pi/* /media/*; do
  [ -d "$d" ] && [ -w "$d" ] && mountpoint -q "$d" 2>/dev/null && { STICK="$d"; break; }
done
if [ -n "$STICK" ] && [ -f "$TGZ" ]; then
  need=$(du -k "$TGZ" | cut -f1); free=$(df -Pk "$STICK" | awk 'NR==2{print $4}')
  if [ "${free:-0}" -gt $((need + 10240)) ] && cp "$TGZ" "$STICK/" && sync; then
    echo "    stick  : $STICK/$(basename "$TGZ")"
  else
    echo "    stick  : $STICK has too little space or could not be written - not copied"
  fi
else
  echo "    stick  : none plugged in (optional - copy the .tar.gz to the laptop with WinSCP instead)"
fi
# Fixed names in the home folder, so the commands in the manual work
# whatever the installer folder is called and even after it is deleted.
cp -f "$HERE/restore.sh" "$HOME/sbitx-restore.sh" 2>/dev/null
rm -rf "$HOME/sbitx-fdv-check.new" && cp -r "$HERE/tools/sbitx-fdv-check" "$HOME/sbitx-fdv-check.new" 2>/dev/null \
  && rm -rf "$HOME/sbitx-fdv-check" && mv "$HOME/sbitx-fdv-check.new" "$HOME/sbitx-fdv-check"
echo "    To go back to this version later:  bash ~/sbitx-restore.sh"

# ---- 2. realtime allowance for the AI noise reduction ---------------------------
say "2/7  Realtime priority for AINR"
bash "$HERE/enable_realtime.sh" || echo "    (not granted - AINR still works, but may stutter)"

# ---- 3. USB sound card slot ---------------------------------------------------
say "3/7  USB sound card"
bash "$HERE/fix_usb_audio.sh" || true

# ---- 4. codec2 for FreeDV -----------------------------------------------------
say "4/7  FreeDV (codec2)"
have_codec2(){ ldconfig -p 2>/dev/null | grep -q libcodec2 && \
  { [ -f /usr/local/include/codec2/freedv_api.h ] || [ -f /usr/include/codec2/freedv_api.h ]; }; }
FDV=0
if have_codec2; then
  echo "    codec2 is already installed"; FDV=1
else
  echo "    building codec2 from the bundled source (a few minutes, no download)"
  if bash "$HERE/freedv/build_codec2.sh" && have_codec2; then FDV=1
  else echo "!!! codec2 did not build. Carrying on WITHOUT FreeDV; everything else is installed."; fi
fi

# ---- 5. radio files -------------------------------------------------------------
say "5/7  Radio files"
cd "$DEST" || die "could not enter $DEST"
for f in sbitx.c sbitx_gtk.c ainr.c ainr.h usbaudio.c usbaudio.h; do cp -f "$HERE/$f" "$DEST/"; done
mkdir -p "$DEST/data" "$DEST/rade"
cp -rf "$HERE/rnnoise" "$DEST/"
cp -f "$HERE/data/rnnoise_weights.bin" "$DEST/data/"
if [ $FDV = 1 ]; then
  cp -f "$HERE/freedv/freedv_ext.c" "$HERE/freedv/freedv_ext.h" "$DEST/"
  cp -f "$HERE/freedv/Makefile.freedv" "$DEST/Makefile"
  echo "    FreeDV is ON in this build"
else
  cp -f "$HERE/Makefile" "$DEST/Makefile"
  echo "    FreeDV is OFF in this build"
fi
# these depend on whether FreeDV is compiled in; make cannot see that change
rm -f sbitx.o sbitx_gtk.o freedv_ext.o
echo "    copied"

# ---- 6. remote operation, build, restart ------------------------------------------
say "6/7  Remote operation, build and restart (a few minutes)"
if ! SBITX_BUILD="$BUILD" bash "$HERE/remote/install.sh"; then
  echo
  echo "!!! The build did not finish. The radio program you had is still in place."
  echo "    To go back to exactly what you had:  bash ~/sbitx-restore.sh"
  exit 1
fi

# ---- 7. RADE ------------------------------------------------------------------------
say "7/7  RADE and RAD2 (10-20 minutes)"
if [ $FDV = 1 ]; then
  bash "$HERE/freedv/rade/build_rade.sh" || echo "    RADE not installed; 700D, 700E and 1600 work."
else
  echo "    skipped (needs FreeDV)"
fi

say "DONE - build $BUILD"
echo "  Radio:   running on its own screen"
echo "  Remote:  https://$(hostname -I 2>/dev/null | awk '{print $1}'):8443/m.html   (then Ctrl-F5)"
echo "  Backup:  $BACKUP  (and $BACKUP.tar.gz${STICK:+, and on $STICK})"
echo "  Go back: bash ~/sbitx-restore.sh"
echo "  Check FreeDV and RADE: cd ~/sbitx-fdv-check && bash check.sh"
echo "  If a USB sound card is used, restart the Pi once:  sudo reboot"
