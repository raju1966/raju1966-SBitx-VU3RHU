# Changelog

All notable changes to this project. Dates are in the format YYYY-MM-DD.

## Update 2026-12-25
One-command install of everything, the December DSP refinements, and remote operation.

### Added
- **Remote operation** from a laptop, phone or tablet (`remote/`). The page `m.html`,
  served by the radio over HTTPS on port 8443, is an exact copy of the radio's screen:
  all nine menu pages, the spectrum and waterfall, receive audio in the browser, and
  transmit from the browser's microphone (TX/RX button, VOX, headset).
  - USBS / USBM on the page switch the laptop's own USB speaker and microphone.
  - HSET routes receive and transmit audio through a headset on the laptop.
  - SCRN (below SET) turns the radio's own screen and speaker off, so only the
    laptop is heard and seen; restored when switched back on, also after a restart.
  - Spectrum trace in two colours (blue for noise, red for signals well above it),
    with a +/-20 dB scale and white frequency figures.
  - Choosing FT8 moves to the band's FT8 frequency, as on the radio.
  - 2TONE has TX and RX buttons, for antenna tuning.
  - EQRX / EQTX: EQ ON (light blue, bands adjustable) or FLAT (bands at 0, locked).
  - Controls at 0 read OFF, as on the radio (FMNT, NRVL, NBVL, VOLM, VXTH, VXHT, FreeDV).
  - SWPT refuses to start a sweep until SWPW has been set, so a stray tap cannot transmit.
- **One-command install** (`install.sh`) for everything in the repository, including
  FreeDV. codec2 is bundled (`freedv/codec2-main.zip`) and built with plain `make`
  (`freedv/codec2-nocmake/`), so nothing is downloaded and cmake is not needed.
- **Backups you can go back to.** Before changing anything the installer backs up the whole
  `~/sbitx` as a folder and as a single `.tar.gz` file on the Pi, and copies the file to a
  USB stick if one is plugged in. `restore.sh` lists every backup (Pi, USB stick, or a file
  copied back from the laptop) and restores the chosen one; the current version is kept.
  `restore.sh --settings` brings back only the settings, logbook and recordings, for a new SD card.
- Manual section 2.3: step-by-step for installing again, updating, a new SD card and going back.
- `enable_realtime.sh`: lets the AI noise reduction run at realtime priority (run by the installer).
- `tools/sbitx-fdv-check/`: read-only check of FreeDV and RADE on a radio.

### Changed
- **FMNT / FVLY** rewritten: the formant and valley bands are found from the spectrum
  itself (prominence measured against fine and broad smoothing), applied only while
  speech is present, and measured in `~/sbitx/dsp.log`. This replaces the LPC envelope,
  which lifted almost none of the passband.
- **AINR** worker now runs at realtime priority 2, just above ordinary work and below the
  sound threads; it was getting about a third of the CPU time it needs, which made the
  audio flutter. Messages go to `~/sbitx/ainr.log`.
- Voice recorder WAV export: files opened in binary mode and checked; "record off"
  closes the file properly.
- The installer no longer runs `make clean`; a failed build leaves the working radio in place.
- **RADE V1 and V2 (RADE, RAD2) bundled.** The RADE source (freedv/rade_c, Dec 2026) and
  Opus 1.6.1 ship in `freedv/rade/`, and `freedv/rade/rade-nocmake/` builds them with plain
  `make` - no download and no cmake, so it works on Debian Buster. The installer builds
  them, runs speech through V1 and V2 and back to check they decode, and times them.
  A previous `libradex.so` is kept as `libradex.so.old`.

### Fixed
- Remote: USB microphone and speaker on the laptop could not both be on.
- Remote: VOX did not respond to the browser microphone.
- Remote: the radio's speaker could still be heard in FT8 with SCRN off.
- Remote: frequency shown on the page could differ from the radio after choosing FT8.

## Update 2026-11-13
Files changed: `sbitx_gtk.c`, the install scripts, the new `fix_usb_audio.sh`, the manual and these documents.
`sbitx.c` and `usbaudio.c` are unchanged.

### Fixed
- **No audio, or garbled audio, when the radio was switched on with a USB sound card plugged in.**
  The USB card could take one of the sound-card numbers the radio needs (its own card at 0, the Loopback
  cards at 1, 2 and 3). The new `fix_usb_audio.sh` (run by every installer) makes the Pi give a USB sound
  card number 5 every time, through `/etc/modprobe.d/sbitx-usb-audio.conf`. The card can now stay plugged in.
  Confirmed on the author's radio. Restart the Pi once after installing.
- **Stray vertical lines inside the menu boxes after changing menu page** (seen on M6 after M5, and on M5 after M4).
  Pages with six narrow boxes and pages with four wider boxes left parts of each other's outlines on screen.
  The whole menu row is now redrawn in one piece on every page change (`sbitx_gtk.c`).
- **SWR, ALC and DRV readings partly hidden behind the MENU box.** The meter bars now stop short of the
  MENU box (`sbitx_gtk.c`).

### Changed
- Manual revised (section 10, USB audio; troubleshooting), now titled "with New Features".

## Release v3.021-vu3rhu-nov2026 (2026-11-11)
Based on sBitx v3.021 (https://github.com/afarhan/sbitx).

### Added
- Six-band RX equalizer and six-band TX equalizer (300, 600, 1000, 1500, 2000, 2800 Hz, +/-20 dB), in a touch-screen popup (menu M8).
- Noise reduction without the metallic sound: NRVL (spectral noise reducer), NBVL (impulse blanker), FMNT and FVLY (formant filters).
- AINR: AI noise reduction using RNNoise, for SSB and AM speech.
- PWR, SWR, ALC and DRV meters shown together on the main screen.
- SWR sweep reports the average SWR and the standard deviation.
- USB speaker, USB microphone and USB PTT key (menu M4).
- Five-channel voice recorder (60 s per channel) with waveform, erase and WAV export to a USB stick (menu M5).
- TX spectrum trace on the main screen (USB to the right of the centre line, LSB to the left).
- Optional FreeDV (700D, 700E, 1600) inside the radio (menu M9), and a standalone FreeDV program.
- One-command installers with automatic backup, and an illustrated user manual (`docs/`).

### Changed
- TX to RX release shortened to about 10 ms.
- Faster audio recovery (AGC) after releasing PTT.
- Microphone gain for the USB microphone no longer changes the radio's own codec "Capture" level.

### Fixed
- TX spectrum trace appeared on the wrong side of the centre line.
- USB speaker and microphone start-up: retries and release of the desktop sound system when the card is busy.

### Not done yet
- BW shift display on the screen during RX and TX.
- Separate RX and TX bandwidth selection.
