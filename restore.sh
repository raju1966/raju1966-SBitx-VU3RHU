#!/bin/bash
# =====================================================================
#  Go back to an earlier sBitx - from any backup the installer made.
#
#      bash restore.sh
#
#  Lists every backup it can find, newest first:
#    - folders on the Pi        ~/sbitx_backup_*
#    - files on the Pi          ~/sbitx_backup_*.tar.gz  (also one copied
#                               back from the laptop with WinSCP)
#    - files on a USB stick     /media/.../sbitx_backup_*.tar.gz
#  You type the number of the one you want. The radio is stopped, the
#  current ~/sbitx is kept as ~/sbitx_replaced_<date>_<time> (nothing is
#  deleted), the backup is put in its place, and the radio is started.
#
#      bash restore.sh 1       restore number 1 without asking
#
#      bash restore.sh --settings
#            brings back ONLY your settings, logbook and recordings
#            (~/sbitx/data and ~/sbitx/audio) from a backup, into the
#            radio software you have now - for a new SD card, after the
#            installer has been run on it. Nothing else is touched.
# =====================================================================
set -u
DEST="$HOME/sbitx"
NOW=$(date +%Y%m%d_%H%M%S)
k=1; while [ -e "$HOME/sbitx_replaced_$NOW" ]; do NOW="$(date +%Y%m%d_%H%M%S)_$k"; k=$((k+1)); done
die(){ echo; echo "!!! $*"; exit 1; }
MODE=full
if [ "${1:-}" = "--settings" ]; then MODE=settings; shift; fi

# ---- find the backups --------------------------------------------------
LIST=()
for d in "$HOME"/sbitx_backup_*; do
  [ -d "$d" ] && [ -f "$d/sbitx.c" ] && LIST+=("$d")
done
for f in "$HOME"/sbitx_backup_*.tar.gz /media/*/sbitx_backup_*.tar.gz /media/*/*/sbitx_backup_*.tar.gz; do
  [ -f "$f" ] && LIST+=("$f")
done
[ ${#LIST[@]} -gt 0 ] || die "No backups found in $HOME or on a USB stick."

# newest first (the date is in the name)
mapfile -t LIST < <(for x in "${LIST[@]}"; do echo "$(basename "$x" .tar.gz)|$x"; done | sort -r | cut -d'|' -f2)

echo
echo "Backups found (newest first):"
echo
OLDEST=$(for x in "${LIST[@]}"; do basename "$x" .tar.gz; done | sort | head -1)
i=1
for x in "${LIST[@]}"; do
  case "$x" in
    /media/*) where="USB stick";;
    *.tar.gz) where="file on the Pi";;
    *)        where="folder on the Pi";;
  esac
  name=$(basename "$x" .tar.gz | sed 's/^sbitx_backup_//')
  note=""; [ "$(basename "$x" .tar.gz)" = "$OLDEST" ] && note="  <- oldest: before your first install"
  printf "  %2d   %-22s %-17s %5s%s\n" $i "$name" "$where" "$(du -sh "$x" 2>/dev/null | cut -f1)" "$note"
  i=$((i+1))
done
echo
echo "  (a folder and a file with the same date are the same backup)"
echo "  Each backup is the radio as it was just BEFORE that install."
echo

N="${1:-}"
if [ -z "$N" ]; then
  read -r -p "Type the number to restore (or press Enter to cancel): " N
fi
[ -n "$N" ] || { echo "Cancelled - nothing changed."; exit 0; }
[[ "$N" =~ ^[0-9]+$ ]] && [ "$N" -ge 1 ] && [ "$N" -le ${#LIST[@]} ] || die "No backup number $N."
SRC="${LIST[$((N-1))]}"
echo
echo "=== Restoring $SRC"

# ---- unpack a file backup first, so a bad file changes nothing -----------
STAGE=""
if [ -f "$SRC" ]; then
  STAGE="$HOME/.sbitx_restore_$NOW"
  mkdir -p "$STAGE" && tar xzf "$SRC" -C "$STAGE" || { rm -rf "$STAGE"; die "could not unpack $SRC - nothing changed."; }
  SRCDIR=$(find "$STAGE" -mindepth 1 -maxdepth 1 -type d | head -1)
  [ -f "$SRCDIR/sbitx.c" ] || { rm -rf "$STAGE"; die "$SRC does not hold an sbitx folder - nothing changed."; }
else
  SRCDIR="$SRC"
fi

# ---- settings only ----------------------------------------------------------
if [ "$MODE" = settings ]; then
  [ -d "$DEST" ] || die "No ~/sbitx yet - run the installer first, then this."
  KEEP="$HOME/sbitx_settings_before_$NOW"
  mkdir -p "$KEEP"
  for d in data audio; do [ -d "$DEST/$d" ] && cp -a "$DEST/$d" "$KEEP/"; done
  for P in $(ps -eo pid=,comm= | awk '$2=="sbitx"{print $1}'); do kill "$P" 2>/dev/null; sleep 1; done
  for d in data audio; do
    [ -d "$SRCDIR/$d" ] && mkdir -p "$DEST/$d" && cp -a "$SRCDIR/$d/." "$DEST/$d/" && echo "    restored ~/sbitx/$d"
  done
  [ -n "$STAGE" ] && rm -rf "$STAGE"
  ( cd "$DEST" && exec env DISPLAY=":0" setsid nohup ./sbitx ) >>"$HOME/sbitx-restore.log" 2>&1 < /dev/null &
  echo
  echo "=== Done. Settings, logbook and recordings are back; the radio is started."
  echo "    The ones you had before this are in $KEEP"
  exit 0
fi

# ---- stop the radio -------------------------------------------------------
RUN_DISPLAY=":0"
for P in $(ps -eo pid=,comm= | awk '$2=="sbitx"{print $1}'); do
  D=$( { tr '\0' '\n' < /proc/$P/environ; } 2>/dev/null | sed -n 's/^DISPLAY=//p'); [ -n "$D" ] && RUN_DISPLAY="$D"
  kill "$P" 2>/dev/null || sudo -n kill "$P" 2>/dev/null
  for k in 1 2 3 4 5 6 7 8 9 10; do [ -d /proc/$P ] || break; sleep 0.5; done
  [ -d /proc/$P ] && { kill -9 "$P" 2>/dev/null || sudo -n kill -9 "$P" 2>/dev/null; sleep 0.5; }
  echo "    stopped the radio (pid $P)"
done

# ---- swap -----------------------------------------------------------------
if [ -d "$DEST" ]; then
  mv "$DEST" "$HOME/sbitx_replaced_$NOW" || die "could not move the current sbitx aside - nothing changed."
  echo "    current version kept as ~/sbitx_replaced_$NOW"
fi
if [ -n "$STAGE" ]; then mv "$SRCDIR" "$DEST"; rm -rf "$STAGE"
else cp -a "$SRCDIR" "$DEST"; fi
[ -f "$DEST/sbitx.c" ] || { mv "$HOME/sbitx_replaced_$NOW" "$DEST"; die "restore failed - the current version has been put back."; }
echo "    restored into ~/sbitx"

# ---- start it again -------------------------------------------------------------
if [ -x "$DEST/sbitx" ]; then
  ( cd "$DEST" && exec env DISPLAY="$RUN_DISPLAY" setsid nohup ./sbitx ) >>"$HOME/sbitx-restore.log" 2>&1 < /dev/null &
  echo "    radio started"
else
  echo "    this backup has no built radio program; build it with:  cd ~/sbitx && make"
fi
echo
echo "=== Done. The version you replaced is in ~/sbitx_replaced_$NOW"
echo "    (delete it with  rm -rf ~/sbitx_replaced_$NOW  once you are happy)"
