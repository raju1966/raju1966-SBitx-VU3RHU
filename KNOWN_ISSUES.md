# Known issues and limits

## USB sound card
- **Fixed on 2026-11-13:** the radio lost its audio when switched on with a USB sound card plugged in.
  The installers now run `fix_usb_audio.sh`, which keeps a USB sound card at number 5. Restart the Pi once
  after installing, then check with `cat /proc/asound/cards` (radio card 0, Loopback 1 to 3, USB card 5).
  This was confirmed on the author's radio with one USB card; other cards and Pi models are untested.
- If you installed before that date, run `bash fix_usb_audio.sh` once and restart the Pi.
- Switch USBS and USBM off before unplugging the card.
- USBS ON mutes the radio's own speaker and earphone output.

## Audio at switch-on
- On some starts the radio comes up with no audio until it is switched off and on again. The cause is not
  confirmed yet (possibly the radio program starting before the sound cards are ready). Under investigation.

## Audio after transmit
- After releasing PTT the receive audio level returns quickly in testing on the author's radio, but some users may
  still notice a slow return on busy bands. Reports with the console `[TXRX]` lines are welcome.

## FreeDV
- 700D, 700E and 1600 install from the bundled codec2, with no download.
- RADE and RAD2 are built from the bundled source and checked by a loopback test at install.
  They have not yet been tried on the air.
- RADE needs a Pi fast enough to run it in real time; the installer reports whether yours is,
  and so does `tools/sbitx-fdv-check/check.sh`.
- Building RADE needs about 1 GB of free memory for a few minutes.

## Not implemented yet
- BW shift display on the screen during RX and TX.
- Separate RX and TX bandwidth selection.

## Remote operation
- The browser allows the microphone only over HTTPS. The certificate is made on the
  radio and is self-signed, so each browser warns once; accept it.
- On Windows, a USB speaker or microphone that Windows has set to "Don't allow"
  (Settings > System > Sound) is not offered to the page. Set it to Allow.
- After every update press Ctrl-F5 on the page so the browser loads the new version.
