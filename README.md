# sBitx v3.021 with new features (VU3RHU)

*Firmware enhancements for the HF Signals sBitx, written with **Claude (Anthropic)** —
six-band equalizers, AI noise reduction, USB audio, a voice recorder and FreeDV,
designed and debugged in conversation against a live radio.*

New features for the HF Signals **sBitx v3** (Raspberry Pi, GTK3).
Built on https://github.com/afarhan/sbitx.

## Features
* Six-band RX and TX equalizers (touch-screen popup, +/-20 dB), with EQ ON / FLAT
* Noise reduction without the metallic sound: NRVL, NBVL, FMNT, FVLY, plus AINR (RNNoise AI).
  FMNT/FVLY and AINR carry the December 2026 refinements (see `CHANGELOG.md`)
* Notch filter (NOTC / NWTH / NFRQ) and contour filter (CONT / CONW / CFRQ), drawn on the spectrum
* Audio boost (ABST) and MIC compression (MCMP)
* PWR / SWR / ALC / DRV meters together; TX spectrum trace (USB right, LSB left)
* SWR sweep with average and standard deviation, protected against an accidental sweep
* USB speaker (USBS), USB microphone (USBM) and USB PTT, each switching on its own;
  the USB card keeps its slot at switch-on
* VOX with threshold and hang time, from the radio, USB or remote microphone
* Five-channel voice recorder with waveform, playback over the transmitter, erase,
  and **EXPT**: the recording saved as a WAV file to a USB stick
* Every filter and level set to 0 reads OFF
* About 10 ms TX to RX release and a fast AGC recovery after transmit
* FreeDV 700D, 700E, 1600, RADE and RAD2 (RADE V2) inside the radio
* **Remote operation** from a laptop, phone or tablet: an exact copy of the radio screen
  in the browser, with receive audio, transmit from the browser microphone, VOX, headset,
  USB speaker and microphone on the laptop, the voice recorder and EXPT, and a switch (SCRN)
  to turn the radio's own screen and speaker off
* **One-command install**, automatic backup (on the Pi and a USB stick) and one-command restore

## Install - one command
Needs the standard HF Signals sBitx software already working in `~/sbitx`.
The whole install takes 20-30 minutes on a Pi 4. Nothing is downloaded during it.

**Before you start:** plug a USB stick into the radio. The installer puts a backup of your
present radio on it automatically.

### Way 1 - from a Windows laptop (no internet needed on the radio)
1. On this GitHub page click the green **Code** button, then **Download ZIP**.
2. Right-click the downloaded `raju1966-SBitx-VU3RHU-main.zip`, choose **Extract All**, then
   **Extract**. You get a folder `raju1966-SBitx-VU3RHU-main`; do not rename anything.
3. Start **WinSCP** and log in to the radio (host `sbitx.local` or the radio's IP address,
   user `pi`, protocol SFTP). The right-hand panel shows `/home/pi`.
4. Drag the folder `raju1966-SBitx-VU3RHU-main` (the one that contains `install.sh`; if it
   is inside another folder of the same name, take the inner one) into `/home/pi`.
5. In WinSCP press **Ctrl+T** (Commands > Open Terminal), paste this line and press **Execute**:
```
D=$(ls -t ~/raju1966-SBitx-VU3RHU*/install.sh ~/raju1966-SBitx-VU3RHU*/raju1966-SBitx-VU3RHU*/install.sh 2>/dev/null | head -1); if [ -n "$D" ]; then cd "$(dirname "$D")" && bash install.sh; else echo "Installer folder not found in your home folder - copy raju1966-SBitx-VU3RHU into /home/pi first"; fi
```
6. Wait until the last lines say **DONE**. If a USB sound card is used, restart the Pi once
   (`sudo reboot`).

### Way 2 - on the radio itself (radio on the internet)
Open a terminal on the radio and type:
```
cd ~ && git clone https://github.com/raju1966/raju1966-SBitx-VU3RHU.git
D=$(ls -t ~/raju1966-SBitx-VU3RHU*/install.sh ~/raju1966-SBitx-VU3RHU*/raju1966-SBitx-VU3RHU*/install.sh 2>/dev/null | head -1); if [ -n "$D" ]; then cd "$(dirname "$D")" && bash install.sh; else echo "Installer folder not found in your home folder - copy raju1966-SBitx-VU3RHU into /home/pi first"; fi
```

### What the installer does
1. Backs up your whole `~/sbitx` first: a folder and a single `.tar.gz` file in `/home/pi`,
   and the file on the USB stick if one is plugged in
2. Gives the AI noise reduction realtime priority
3. Keeps a USB sound card at card number 5
4. Builds codec2 for FreeDV from the source bundled here (no download, no cmake)
5. Copies in the new radio files
6. Adds remote operation, builds the radio (no `make clean`: the working program is kept until
   the new one has built), restarts it and sets up HTTPS
7. Builds RADE and RAD2 from the source bundled here, and checks both decode

It works on Debian Buster as well as later releases, and it is safe to run again.
The installer also puts `~/sbitx-restore.sh` and `~/sbitx-fdv-check` in the home folder, so the
commands below work whatever the installer folder is called.

## Remote operation
On the laptop, phone or tablet, on the same network as the radio, open
```
https://<radio address>:8443/m.html
```
for example `https://192.168.1.17:8443/m.html`. Accept the certificate warning the first time.
Press Ctrl-F5 after every update. See the manual, section 15.

## Check FreeDV and RADE on your radio
```
cd ~/sbitx-fdv-check && bash check.sh
```
Reports the operating system, whether the radio is built with codec2, a 700D / 700E / 1600
loopback test, and whether RADE loads and keeps up in real time. It changes nothing.

## Standalone FreeDV
```
bash standalone/install_standalone.sh
```

## Installing again, updating, new SD card, going back
| Situation | Do |
|---|---|
| Install stopped part way, or something is wrong | Run the same install command again. It is always safe. |
| Newer version on GitHub | In WinSCP delete the old `raju1966-SBitx-VU3RHU...` folder(s) in `/home/pi`, copy the new one in, run the install command |
| New SD card or new Pi | Standard sBitx software first, then the install command, then `bash ~/sbitx-restore.sh --settings` to bring back your settings, logbook and recordings |
| Back to the earlier radio | `bash ~/sbitx-restore.sh`, then type the number of the backup (the oldest is marked "before your first install") |

Backups are made by the installer every time, before it changes anything: a folder and a
`.tar.gz` file in `/home/pi`, and the file on a USB stick if one is plugged in. To keep one on
the laptop, drag the `.tar.gz` file to Downloads with WinSCP. Your current version is moved
aside by `restore.sh`, never deleted. Full steps: manual, sections 2.2 and 2.3.

## Manual
Full illustrated user manual: `docs/sBitx_User_Manual.pdf` (Word version alongside).

## More information
* [User manual (PDF)](docs/sBitx_User_Manual.pdf): all features, recommended settings and install steps
* [CHANGELOG](CHANGELOG.md): what is new in each release
* [KNOWN_ISSUES](KNOWN_ISSUES.md): limits and open items
* [TROUBLESHOOTING](TROUBLESHOOTING.md): common problems and fixes
* [TESTED_ON](TESTED_ON.md): hardware and software tested
* [CONTRIBUTING](CONTRIBUTING.md) and [BUG_REPORT_TEMPLATE](BUG_REPORT_TEMPLATE.md): reporting problems and sending changes
* [NOTICE](NOTICE.md) and [LICENSE](LICENSE): credits and licences

## Credits

Based on **sBitx** by Ashhar Farhan and HF Signals, https://github.com/afarhan/sbitx (GPL-3.0).

The new features here were developed by **Rajesh Huddar (VU3RHU)** working with
**Claude (Anthropic)**. Rajesh specified what the radio needed, tested every change
on the air and judged the results; Claude wrote the code. The DSP design, the GTK
work and most of the debugging were done in conversation, against a live radio on
40 and 20 metres.

**RNNoise** (Xiph.Org, Mozilla, Jean-Marc Valin) provides the AI noise reduction.
**codec2 / FreeDV** (David Rowe) provides the digital voice modes.

## Licence

GPL-3.0. See `LICENSE` for the full text and `NOTICE.md` for what covers what.

The sBitx software this is built on is released under the GPL-3.0 by Ashhar Farhan,
so this repository is too. The source is all here, you may modify and redistribute
it, and any version you pass on must carry the same licence and its source.

RNNoise keeps its own BSD-style licence, and codec2 its LGPL-2.1.

73 de VU3RHU (MK68JW).
