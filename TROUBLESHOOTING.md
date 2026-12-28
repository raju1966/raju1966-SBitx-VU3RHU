# Troubleshooting

| Problem | What to do |
|---|---|
| Audio garbled or gone after switching on with a USB card plugged in | Unplug the USB card and restart the Pi. Then run `bash fix_usb_audio.sh` once and restart. Check with `cat /proc/asound/cards`: the USB card must be number 5. |
| Audio is garbled (other cases) | Close every sbitx window and run one copy. Switch off NRVL, NBVL, FMNT, FVLY, AINR and the equalizers to test. Restart if needed. |
| No audio at all | Check USBS is OFF and AUDIO is not 0. Then check the sound card volume: `amixer -c 0 sset Master 95%`. |
| USB speaker or microphone will not switch on | Check the card is listed by `cat /proc/asound/cards`, then tap USBS or USBM again. The console line starting with `[USB]` says why. |
| "Device or resource busy" on the USB speaker | The desktop sound system holds the USB card. Switch USBS off, wait 10 seconds and tap it again; if it persists, unplug and replug the card. |
| Stray lines inside the menu boxes, or meter readings hidden behind MENU | Fixed on 2026-11-13. Run the installer again (manual, section 2.3 A). |
| FT8 does not decode | Switch off all speech filters and equalizers. Use USB mode. |
| Voice boomy or distorted | Lower MIC gain, then lower MCMP, then reduce the 300 Hz band of the TX equalizer. |
| TX trace on the wrong side | USB is on the right and LSB on the left. If reversed, you have an old `sbitx.c`; run the installer again. |
| Slow audio return after transmit | Run the installer again (manual, section 2.3 A). |
| FreeDV stays on | Set FDVM to OFF and close the window with FDVW. |
| FDVM returns to OFF | codec2 is not installed. Run the installer again; step 4/7 builds it. |
| A new file seems to do nothing | Run the installer again. It rebuilds what changed and restarts the radio. Never run `make clean` yourself. |
| Install stopped part way (power cut, window closed) | Switch on and run the same install command again. The working radio is kept until a new one has built. |
| Remote page does not open, or shows an old layout | Check `https://` and `:8443`, then press Ctrl+F5. Run the installer again if needed; it sets up HTTPS at the end. |
| USBS / USBM on the remote page do not find the laptop's USB card | In Windows, Settings > System > Sound > the device > **Allow**. Then Ctrl+F5. |
| Radio screen dark and no speaker | SCRN is off. Tap SCRN on the remote page. |
| After a new SD card, settings and logbook are gone | `bash ~/sbitx-restore.sh --settings` (manual, section 2.3 C). |

## Install again, update, or go back
The installer backs up the radio by itself every time (folder and `.tar.gz` file in
`/home/pi`, and on a USB stick if one is plugged in).

| Situation | Do |
|---|---|
| Run the install again | `D=$(ls -t ~/raju1966-SBitx-VU3RHU*/install.sh ~/raju1966-SBitx-VU3RHU*/raju1966-SBitx-VU3RHU*/install.sh 2>/dev/null \| head -1); if [ -n "$D" ]; then cd "$(dirname "$D")" && bash install.sh; else echo "Installer folder not found in your home folder - copy raju1966-SBitx-VU3RHU into /home/pi first"; fi` |
| Newer version from GitHub | In WinSCP delete the old `raju1966-SBitx-VU3RHU...` folder(s) in `/home/pi`, copy the new one in, run the install |
| New SD card | Standard sBitx software, then the install, then `bash ~/sbitx-restore.sh --settings` |
| Back to the earlier radio | `bash ~/sbitx-restore.sh` and pick the backup (the oldest is marked) |

Full steps: manual, sections 2.2 and 2.3.

More detail: `docs/sBitx_User_Manual.pdf`.
