=====================================================================
 sBitx remote operation - VU3RHU
=====================================================================

WHAT THIS IS

 One build. It gives you the radio's own screen on a phone, tablet or
 laptop - the same layout, the same boxes, in the same places - with
 receive audio, transmit, and all nine menu pages working.


HOW TO INSTALL

 1. Copy this whole folder to the radio with WinSCP, into /home/pi.
    You should end up with /home/pi/sbitx-remote containing this file.

 2. On the radio's terminal:

        cd ~/sbitx-remote
        bash install.sh

    It backs up webserver.c, sbitx.c and the Makefile first, patches
    them, rebuilds, and sets up HTTPS. If anything does not match what
    it expects it stops and changes nothing.

 3. Start the radio program:

        cd ~/sbitx && ./sbitx

 4. On the tablet or phone, open:

        https://<the radio's address>:8443/m.html

    Your browser will warn about the certificate because the radio
    signed it itself. Accept it once.

    HTTPS is not optional for transmitting: browsers refuse to give a
    page the microphone over plain http. Over http you can receive and
    operate every control, but the PTT will not have a voice to send.


THE THREE WAYS TO TRANSMIT

 PTT button      Hold it. Release to go back to receive.
                 LOCK turns it into press-once-on, press-again-off.

 TX box          The radio's own TX box on screen keys the same way.
                 TX turns red while transmitting; RX is red whenever
                 you are not.

 Headset button  Turn HSET on. The button on your earphone cable then
                 keys and unkeys. The page plays a silent track so the
                 phone routes that button to it - this is why HSET has
                 to be switched on deliberately.

 VOX still works as it always did, from the radio itself.

 Three things protect you from a stuck transmitter: releasing the
 button, leaving the page, and a watchdog on the radio that drops the
 transmitter if the audio stops arriving for 1.5 seconds.


THE SCREEN FOLLOWS THE MODE

 The page reshapes itself exactly as the radio does, from the radio's own
 layout_ui():

   USB LSB AM NBFM   MIC LOW HIGH TX RX, and the nine menu pages
   CW and CWR        ESC, F1-F10, WPM PITCH DELAY CW_INPUT SIDETONE
   FT8               ESC, F1-F8, REPEAT TX1ST AUTO TX_PITCH SIDETONE
   DIGITAL 2TONE     two rows of F-keys, LOW HIGH PITCH SIDETONE

 The left panel carries the decoder text in every mode, as it does on the
 radio. Long labels lose their prefix when the box is too narrow, the same
 rule the radio uses - so FT8_REPEAT reads REPEAT and CW_DELAY reads DELAY,
 while CW_INPUT and TX_PITCH keep their names because their boxes are wide
 enough.


THE SPECTRUM AND WATERFALL

 The spectrum runs -20 to +20 dB with a line every 10 dB. The radio sends
 spectrum_plot[] with waterfall_offset added, so a received bin converts
 straight back to dB and the scale is the radio's own, not a guess.

 The noise floor sits in the waterfall's top left corner and the NRVL
 setting in its top right. The floor is worked out the way the radio works
 it out, in wf_update_noise_floor(): the 20th percentile of the row plus
 1.7 dB, re-locked if it jumps more than 8 dB and otherwise tracked a
 quarter of the way each row. It is also drawn as a dashed line across the
 spectrum.

 The waterfall is your two-colour one: blue is noise, red is signal above
 it, with the hue changing 7 dB over the floor and brightness still
 following level inside each colour.


IT FITS THE SCREEN IT IS ON

 The radio's 800x480 is scaled to whatever is in front of it - phone,
 tablet or laptop - and rescaled when you turn the device or the mode
 changes. Held upright, a phone would show it too small to read, so the
 page turns it a quarter turn and uses the long side instead. A tablet
 held upright is already big enough, so it stays as it is.


MOVING ANY CONTROL

 Every control on the screen takes the same four gestures, not just the
 equalizer:

   touch        press a control and drag up or down
   mouse        drag it, or hover and turn the wheel - one notch, one step
   trackpad     two fingers up and down over the control
   arrow keys   click a control to aim the keys at it (it outlines blue),
                then up and down move it one step, Page Up and Page Down
                five. The number pad works with Num Lock off, its 8 and 2
                being read as up and down.

 A step is whatever that control's own step is, from the radio's field
 table - 1 for MIC, 10 for NFRQ, 50 for LOW and HIGH - and each stops at
 its own limits. A selection control such as AGC or CW_INPUT walks its
 list; a switch such as SPLIT goes on with up and off with down; a plain
 button such as SAVE does not step at all, it is only ever pressed.

 With nothing picked, the keys tune the radio, and so does the wheel over
 the frequency itself - by whatever STEP is showing, so 100H moves 100 Hz
 a notch. SWFR moves the VFO too, since that is all it ever reflects.

 CALL, SENT, RECV, EXCH, NR and the TEXT box take typing: tap one and
 enter the callsign, the report, the exchange or the line to send. The
 radio uppercases what it is given for these, exactly as it does for its
 own keyboard, so VU2ABC lands the same either way. Cancelling leaves the
 field as it was.

 There are no slider popups anywhere. A tap on a knob-like control only
 aims the arrow keys at it; a tap on a switch flips it, on a button
 presses it, on a band moves there. A drag never counts as a tap.

 A drag is held to the control it started on, so it keeps working after
 your finger leaves the box - which it will, since the boxes are 40
 pixels and the movement is not.

 While a change is in flight the radio's older value cannot undo it on
 screen. The radio re-sends every field ten times a second, so without
 that guard the value from before your change would land a moment after
 it and the control would visibly bounce back. If the radio disagrees for
 longer than two seconds - it clamped the value, or refused it - the
 radio wins and the screen follows it.

 While the equalizer is open it keeps the arrow keys to itself, and hands
 them back when you close it.


THE EQUALIZER

 RX and TX side by side, six bands each - 300, 600, 1k, 1.5k, 2k, 2.8k -
 laid out like the zBitx panel: a bar either side of the 0 dB line, marks
 every 5 dB, numbers every 10, the -20 to +20 range the fields themselves
 allow. Each side has its own EQ ON and its own Flat; one never touches
 the other. They write ERB0-ERB5 and ETB0-ETB5, the same fields the
 radio's own equalizer panel writes.

 There are no sliders and no handles - the bar is the control, and there
 are four ways to move it:

   touch        drag the bar up or down, on phone or tablet
   mouse        drag it, or put the pointer over it and turn the wheel,
                one notch to a dB
   trackpad     two fingers up and down over the bar
   arrow keys   tap a bar to pick it, then up and down move it a dB at a
                time, Page Up and Page Down five, left and right step to
                the next band and across to the other side, 0 returns the
                band to flat, Esc closes. The number pad works too: with
                Num Lock off its 8 and 2 are read the same as up and down.

 Whichever you use, the bar follows at once and the radio is told at most
 twenty times a second, with a final message when you stop - so a long
 trackpad sweep costs the radio one or two messages, not three hundred,
 and the value that lands is always the one left on screen.

THE TRANSMITTED VOICE

 The sideband is the radio's own: in LSB and CWR it zeroes the upper half
 of the bins, in USB and the rest the lower half, from the MODE setting.
 Your voice goes into input_mic at the same point the USB microphone does,
 so it passes through the identical transmit chain and lands on the right
 sideband without the page doing anything.

 The bandwidth needs saying plainly: the radio's transmit filter is fixed
 at 300-3000 Hz (-3000..-300 in LSB). The BW field tunes the RECEIVE
 filter, not that one. So the page band-limits the voice before it leaves
 your phone, to whatever LOW..HIGH is showing, clamped inside the radio's
 own passband - a 4th-order roll-off either side, about 14 dB down at 4
 kHz and 41 dB at 8 kHz. Two things come of that: nothing you send exceeds
 the bandwidth on screen, and the TX equalizer and compressor - which both
 run BEFORE the radio's filter - stop being driven by microphone energy
 that was only going to be thrown away.


WAKE and VOL

 WAKE stops the screen sleeping while you operate. VOL sets the volume
 on your device. The radio's AUDIO control cannot change what you hear
 remotely - the radio fills the remote audio queue before its volume
 control is applied - so the page has its own.


WHAT CHANGED ON THE RADIO

 remote_mic.c/.h  new. Voice from the browser into the transmit path,
                  16 kHz up to 96 kHz, with the watchdog.

 webserver.c      accepts microphone audio, the rptt command, and
                  reports transmit state back to the page.

 sbitx.c          microphone injected into the transmit path, and the
                  remote audio scaling corrected. The stock line was

                      samples[i] = q_read(&qremote) / 32786;

                  into an int16_t. output_speaker is 32-bit full scale,
                  so that divisor gives about 65,500 where an int16_t
                  stops at 32,767: anything past half scale wrapped
                  round instead of getting louder. A 1 kHz tone came
                  out as 5 kHz. The divisor is now 65536, with the ends
                  clamped.

 Makefile         remote_mic added beside webserver.

 Your old files are kept in ~/sbitx-backup-remote-<date>.


IF SOMETHING IS WRONG

 No audio          Check the page says "connected" top left. The page
                   asks the radio for audio ten times a second; nothing
                   arrives until it does.

 No microphone     You are on http. Use the https address.

 Page will not     The radio program must be running: cd ~/sbitx &&
 load              ./sbitx

 To go back        cp ~/sbitx-backup-remote-<date>/* ~/sbitx/ then
                   cd ~/sbitx && make clean && make
