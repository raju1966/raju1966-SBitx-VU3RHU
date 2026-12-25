# Test plan - sBitx remote page

Every control, every parameter, the number of tests for each.

| control | kind | tests |
|---|---|---|
| 10M | band | 4 |
| 12M | band | 4 |
| 15M | band | 4 |
| 17M | band | 4 |
| 20M | band | 4 |
| 30M | band | 4 |
| 40M | band | 4 |
| 80M | band | 4 |
| ABST | num | 23 |
| AGC | sel | 16 |
| AINR | num | 23 |
| AUDIO | num | 23 |
| BW | num | 23 |
| CALL | txt | 5 |
| CFRQ | num | 23 |
| CHAN | num | 23 |
| CONT | tog | 14 |
| CONW | sel | 16 |
| CW_DELAY | num | 23 |
| CW_INPUT | sel | 16 |
| DRIVE | num | 23 |
| EQRX | act | 2 |
| EQTX | act | 2 |
| ERAS | act | 4 |
| ESC | act | 4 |
| EXCH | txt | 5 |
| EXPT | act | 4 |
| F1 | act | 4 |
| F10 | act | 4 |
| F11 | act | 4 |
| F12 | act | 4 |
| F2 | act | 4 |
| F3 | act | 4 |
| F4 | act | 4 |
| F5 | act | 4 |
| F6 | act | 4 |
| F7 | act | 4 |
| F8 | act | 4 |
| F9 | act | 4 |
| FDVM | num | 23 |
| FDVS | act | 4 |
| FDVW | act | 4 |
| FMNT | num | 23 |
| FT8_AUTO | tog | 14 |
| FT8_REPEAT | num | 23 |
| FT8_TX1ST | tog | 14 |
| FVLY | num | 23 |
| HIGH | num | 23 |
| IF | num | 23 |
| LOG | act | 4 |
| LOW | num | 23 |
| MCMP | num | 23 |
| MIC | num | 23 |
| MODE | sel | 16 |
| NBVL | num | 23 |
| NFRQ | num | 23 |
| NOTC | tog | 14 |
| NR | txt | 5 |
| NRVL | num | 23 |
| NWTH | sel | 16 |
| PITCH | num | 23 |
| PLAY | act | 4 |
| QRZ | act | 4 |
| REC | tog | 14 |
| RECD | act | 4 |
| RECV | txt | 5 |
| RIT | tog | 14 |
| SAVE | act | 4 |
| SENT | txt | 5 |
| SET | act | 4 |
| SIDETONE | num | 23 |
| SPAN | sel | 16 |
| SPLIT | tog | 14 |
| STEP | sel | 16 |
| SWFR | freq | 5 |
| SWIT | num | 23 |
| SWPT | act | 4 |
| SWPW | num | 23 |
| TEXT | txt | 5 |
| TX_PITCH | num | 23 |
| UPTT | num | 23 |
| USBM | tog | 14 |
| USBS | tog | 14 |
| VFO | sel | 16 |
| VOLM | num | 23 |
| VOXT | tog | 14 |
| VXHT | num | 23 |
| VXTH | num | 23 |
| WEB | tog | 14 |
| WIPE | act | 4 |
| WPM | num | 23 |
| TX/RX (the PTT) | ptt | 6 |
| RX equalizer 300 | eqbar | 8 |
| RX equalizer 600 | eqbar | 8 |
| RX equalizer 1k | eqbar | 8 |
| RX equalizer 1.5k | eqbar | 8 |
| RX equalizer 2k | eqbar | 8 |
| RX equalizer 2.8k | eqbar | 8 |
| RX equalizer switch | eqsw | 3 |
| RX equalizer Flat | eqflat | 2 |
| TX equalizer 300 | eqbar | 8 |
| TX equalizer 600 | eqbar | 8 |
| TX equalizer 1k | eqbar | 8 |
| TX equalizer 1.5k | eqbar | 8 |
| TX equalizer 2k | eqbar | 8 |
| TX equalizer 2.8k | eqbar | 8 |
| TX equalizer switch | eqsw | 3 |
| TX equalizer Flat | eqflat | 2 |

**108 controls, 1255 tests.**

## The tests for each kind

### num  (23 tests)
- tap aims the keys
- wheel up one notch
- wheel up three notches
- wheel down two notches
- trackpad up
- trackpad down
- drag up
- drag down
- ArrowUp
- ArrowDown
- PageUp is five steps
- PageDown is five steps
- clamps at its maximum
- clamps at its minimum
- value is always legal
- what is shown is what was sent
- echo of our own value holds
- stale echo is ignored
- radio wins after two seconds
- unsolicited update lands
- survives a page or mode change
- silent when untouched
- operable at phone size

### sel  (16 tests)
- tap aims the keys
- wheel to the next
- wheel to the previous
- trackpad
- drag
- ArrowUp
- clamps at the first
- clamps at the last
- what is shown is what was sent
- echo of our own value holds
- stale echo is ignored
- radio wins after two seconds
- unsolicited update lands
- survives a page or mode change
- silent when untouched
- operable at phone size

### tog  (14 tests)
- tap flips it
- wheel up turns it on
- wheel down turns it off
- drag up
- drag down
- what is shown is what was sent
- reports even when already in that state
- echo of our own value holds
- stale echo is ignored
- radio wins after two seconds
- unsolicited update lands
- survives a page or mode change
- silent when untouched
- operable at phone size

### act  (4 tests)
- tap sends LABEL 1
- wheel does nothing
- drag does nothing
- operable at phone size

### band  (4 tests)
- tap sends its frequency
- the frequency is the right one
- wheel does nothing
- operable at phone size

### txt  (5 tests)
- typing is sent
- what is shown is the uppercase form
- cancel changes nothing
- trimmed to fit the 99-byte frame
- operable at phone size

### freq  (5 tests)
- wheel tunes by STEP
- tap prompts and sets the VFO
- cancel changes nothing
- nonsense is rejected
- operable at phone size

### eqbar  (8 tests)
- wheel
- trackpad
- ArrowUp
- ArrowDown
- drag
- clamps at +20
- clamps at -20
- what is shown is what was sent

### eqsw  (3 tests)
- turns on
- turns off
- is independent of the other side

### eqflat  (2 tests)
- zeroes its own six bands
- leaves the other side alone

### ptt  (6 tests)
- keys the radio
- unkeys the radio
- lamps follow the radio
- unkeys when the page is hidden
- unkeys when the link drops
- microphone frames reach the radio

---

## Round 11 - the radio's own parse chain (new)

Every test before this one ran against a mock radio that accepted anything and
echoed it back. A well-formed message sent to a radio that ignores it passed.
That is exactly how `dsp nr=ON`, `ERON ON`, `MODE DIGI` and `FDVS 1` all passed
while doing nothing on the air.

This round closes that gap. The real parse chain - `web_despatcher()` from
webserver.c, the `exec`/`args` split and dispatch from `cmd_exec()`, and
`sdr_request()`'s `=` parse - was copied statement for statement into a C
program, together with:

  - the 143 field labels that really exist, with each one's type, options and range
  - the 55 commands `sdr_request()` actually handles
  - the 42 fields whose handler has a `GDK_BUTTON_PRESS` branch

Every frame the page emitted during the full plan run (1178 distinct) was then
followed through that chain and checked for whether it reaches a real function
and whether `set_field()` would accept its value.

    frames followed through the real chain : 1178
    frames that reach nothing              : 0

The harness was proved to catch what it was built for, by feeding it the old
mistakes:

    dsp nr=ON          sdr_request("nr ON") -> returns immediately, does nothing
    ERON ON            "ON" is not a number - atoi() gives 0, the field is set to 0
    MODE DIGI          not in USB/LSB/CW/CWR/FT8/AM/DIGITAL/2TONE - set_field
                       returns 1 and leaves the field on "2TONE"
    STEP 1H            not in 10K/1K/500H/100H/10H - leaves the field on "10H"
    CALL <87 chars>    over the 11 the field accepts - set_field rejects it
    FDVW 1             outside 0..0, set_field clamps it to 0
    press=FDVS         the handler has no press branch - draw only
