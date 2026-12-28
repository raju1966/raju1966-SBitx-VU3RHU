#!/bin/bash
# =====================================================================
#  sBitx remote operation - install
#
#  Run it on the radio, from inside this folder:
#
#      bash install.sh
#
#  Adds the tablet/phone operating page and the microphone path that
#  lets you transmit from it. Everything it changes is backed up first,
#  and it refuses to touch a file it does not recognise rather than
#  half-applying and leaving you with a radio that will not build.
# =====================================================================
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# Inside the full repository this script is one step of ../install.sh, which
# copies in the radio files it patches. Run on its own there, it would patch
# the wrong files - so send the user to the right one.
if [ -z "${SBITX_BUILD:-}" ] && [ -f "$HERE/../install.sh" ] && [ -f "$HERE/../restore.sh" ]; then
  echo
  echo "!!! This is one step of the full install. Run this instead:"
  echo "    cd \"$(dirname "$HERE")\" && bash install.sh"
  exit 1
fi
SRC="$HERE/files"; [ -f "$SRC/remote_mic.c" ] || SRC="$HERE"
WEB="$HERE/web";   [ -f "$WEB/m.html" ]       || WEB="$HERE"
DEST="$HOME/sbitx"
BUILD="${SBITX_BUILD:-$(basename "$HERE" | sed 's/^sbitx-remote-//' | tr -cd 'A-Za-z0-9._-')}"
[ -n "$BUILD" ] || BUILD=unknown
STAMP=$(date +%Y%m%d-%H%M)
BACKUP="$HOME/sbitx-backup-remote-$STAMP"

die(){ echo; echo "!!! $*"; echo "Nothing has been changed."; exit 1; }

[ -f "$SRC/remote_mic.c" ]   || die "remote_mic.c not found next to this script."
[ -f "$WEB/m.html" ]         || die "m.html not found next to this script."
[ -d "$DEST" ]               || die "No sbitx folder at $DEST - is this the radio?"
[ -f "$DEST/webserver.c" ]   || die "$DEST does not look like the sBitx source."
[ -f "$DEST/sbitx.c" ]       || die "sbitx.c missing from $DEST."

mkdir -p "$BACKUP" || die "could not create $BACKUP"
cp -p "$DEST/webserver.c" "$DEST/sbitx.c" "$DEST/sbitx_gtk.c" "$DEST/Makefile" "$BACKUP/" 2>/dev/null
[ -f "$DEST/usbaudio.c" ] && cp -p "$DEST/usbaudio.c" "$BACKUP/"
echo "=== Backed up webserver.c, sbitx.c, sbitx_gtk.c and Makefile to $BACKUP"

cp "$SRC/remote_mic.c" "$SRC/remote_mic.h" "$SRC/screen.sh" "$DEST/" || die "could not copy the new files"
echo "=== Copied remote_mic.c, remote_mic.h and screen.sh (the page goes in after a good build)"

python3 - "$DEST" "$BUILD" <<'PY' || die "the source patch did not apply - see the message above"
import sys, os, re
d = sys.argv[1]
BUILD = sys.argv[2] if len(sys.argv) > 2 else "unknown"

def edit(path, pairs, once_each=True):
    p = os.path.join(d, path)
    s = open(p).read()
    # Each edit carries its own marker: a token that exists ONLY once the
    # edit has been made. Deriving one from the replacement text does not
    # work - its first line is usually the anchor, and its last is often a
    # closing brace. Both match a file that has never been touched, and the
    # edit is thrown away while reporting success.
    for old, new, why, marker in pairs:
        if marker and marker in s:
            print("    already present: %s" % why); continue
        if old not in s:
            print("!!! could not find the anchor for: %s" % why); return False
        s = s.replace(old, new, 1)
        print("    patched: %s" % why)
    open(p, 'w').write(s)
    return True

def drop_old_block(path, start_token, fn_signature):
    """An earlier run of this installer wrote a send_tx_state() that read the
    wrong in_tx (the real one is static in sbitx.c, so the extern bound to
    hamlib's). Its marker is still in the file, so the edit below would be
    skipped as 'already present' and the radio would keep reporting the wrong
    transmit state. Take the old block out so the current one can go in."""
    p = os.path.join(d, path)
    s = open(p).read()
    i = s.find(start_token)
    j = s.find(fn_signature)
    if i < 0 or j < 0:
        return False
    k = s.find('{', j)
    if k < 0:
        return False
    depth, n = 1, k + 1
    while n < len(s) and depth:
        if s[n] == '{': depth += 1
        elif s[n] == '}': depth -= 1
        n += 1
    while n < len(s) and s[n] == '\n':
        n += 1
    open(p, 'w').write(s[:i] + s[n:])
    print("    replacing the transmit-state patch from an earlier run")
    return True

ok = True

# an earlier install wrote this against the wrong in_tx - take it out first
drop_old_block('webserver.c', 'extern int in_tx;',
               'static void send_tx_state(struct mg_connection *c){')

# ---- webserver.c -------------------------------------------------------
ok &= edit('webserver.c', [
 ('#include "sdr_ui.h"',
  '#include "sdr_ui.h"\n#include "remote_mic.h"\n\n'
  '// Declared here because get_updates() calls it earlier in this file\n'
  '// than the definition appears.\n'
  'struct mg_connection;\n'
  'static void send_tx_state(struct mg_connection *c);',
  'webserver.c: include remote_mic.h and declare send_tx_state',
  'static void send_tx_state(struct mg_connection *c);'),

 # Binary frames carry microphone audio. They are accepted only while a
 # remote transmission is already in progress, which can only have been
 # started by a logged-in client, so audio cannot be injected by anyone
 # who has not authenticated.
 ('    struct mg_ws_message *wm = (struct mg_ws_message *) ev_data;',
  '    struct mg_ws_message *wm = (struct mg_ws_message *) ev_data;\n'
  '    if ((wm->flags & 0x0F) == WEBSOCKET_OP_BINARY){\n'
  '      if (remote_mic_active())\n'
  '        remote_mic_write((const int16_t *)wm->data.ptr,\n'
  '                         wm->data.len / sizeof(int16_t));\n'
  '      return;\n'
  '    }',
  'webserver.c: accept microphone audio',
  'remote_mic_write'),

 # The radio never reports whether it is transmitting: #tx and #rx are
 # buttons with no value. Without this the lamps on the tablet would be
 # wrong whenever something other than the tablet keyed the radio -- VOX,
 # the front panel, or a straight key.
 ('static void get_spectrum(struct mg_connection *c){',
  'void sdr_request(char *request, char *response);\n\n'
  'static void send_tx_state(struct mg_connection *c){\n'
  '\t//in_tx is static in sbitx.c, so an extern here bound to hamlib.c\n'
  '\t//instead and reported that unrelated flag. sdr_request answers\n'
  '\t//"stat:tx=" with the real state.\n'
  '\tstatic int last = -1;\n'
  '\tchar b[16], resp[64];\n'
  '\tresp[0] = 0;\n'
  '\tsdr_request("stat:tx=", resp);\n'
  '\tint tx_now = (strstr(resp, "on") != NULL);\n'
  '\tif (tx_now == last) return;\n'
  '\tlast = tx_now;\n'
  '\tsprintf(b, "TXST %d", tx_now ? 1 : 0);\n'
  '\tmg_ws_send(c, b, strlen(b), WEBSOCKET_OP_TEXT);\n'
  '}\n\n'
  'static void get_spectrum(struct mg_connection *c){',
  'webserver.c: report transmit state',
  'sdr_request("stat:tx='),

 ('\tget_console(c);',
  '\tget_console(c);\n\tsend_tx_state(c);',
  'webserver.c: push transmit state with each update',
  'send_tx_state(c);'),

 ('	else if (!strcmp(field, "spectrum"))',
  '	else if (!strcmp(field, "rptt")){\n'
  '		remote_ptt(value && !strcmp(value, "on"));\n'
  '		get_updates(c, 0);\n'
  '	}\n'
  '	else if (!strcmp(field, "spectrum"))',
  'webserver.c: remote PTT command',
  'remote_ptt('),
])

# The radio's own corner shows "NR -x.x dB": a live measurement of how much
# the noise filters are taking out (dsp_nr_reduction_x10, passband power
# before vs after, smoothed). It never reached the web - push it with each
# update, the same way the transmit state goes.
ok &= edit('webserver.c', [
 ('static void send_tx_state(struct mg_connection *c);',
  'static void send_tx_state(struct mg_connection *c);\n'
  'static void send_nr_state(struct mg_connection *c);',
  'webserver.c: declare the noise-reduction readout',
  'static void send_nr_state(struct mg_connection *c);'),
 ('static void send_tx_state(struct mg_connection *c){',
  'extern volatile int dsp_nr_reduction_x10;\n\n'
  'static void send_nr_state(struct mg_connection *c){\n'
  '\tstatic int last = -1;\n'
  '\tchar b[24];\n'
  '\tint v = dsp_nr_reduction_x10;\n'
  '\tif (v == last) return;\n'
  '\tlast = v;\n'
  '\tsprintf(b, "NRDB %d", v);\n'
  '\tmg_ws_send(c, b, strlen(b), WEBSOCKET_OP_TEXT);\n'
  '}\n\n'
  'static void send_tx_state(struct mg_connection *c){',
  'webserver.c: report the live noise reduction',
  'static void send_nr_state(struct mg_connection *c){'),
 ('\tsend_tx_state(c);',
  '\tsend_tx_state(c);\n\tsend_nr_state(c);',
  'webserver.c: push the noise reduction with each update',
  'send_nr_state(c);\n'),
])

# The watchdog runs in the web server's own loop: that is the thread which
# knows when audio stopped arriving. The whole line is matched and rewritten,
# never spliced by character position - the stock line is
#     for (;;) mg_mgr_poll(&mgr, 1000);
# with the body on the same line, so treating the text before the call as
# indentation produced "for (;;) remote_mic_watchdog();" as a loop of its own
# and the web server never ran at all.
body = open(os.path.join(d,'webserver.c')).read()
if 'remote_mic_watchdog' not in body:
    m = re.search(r'^([ \t]*)for\s*\(\s*;\s*;\s*\)\s*mg_mgr_poll\s*\(([^)]*)\)\s*;(.*)$',
                  body, re.M)
    if m:
        body = (body[:m.start()]
                + m.group(1) + 'for (;;) { remote_mic_watchdog(); mg_mgr_poll('
                + m.group(2) + '); }' + m.group(3)
                + body[m.end():])
        open(os.path.join(d,'webserver.c'),'w').write(body)
        print("    patched: webserver.c: watchdog inside the event loop")
    else:
        m2 = re.search(r'^([ \t]*)mg_mgr_poll\s*\(', body, re.M)
        if m2:
            body = body[:m2.start()] + m2.group(1) + 'remote_mic_watchdog();\n' + body[m2.start():]
            open(os.path.join(d,'webserver.c'),'w').write(body)
            print("    patched: webserver.c: watchdog before the poll")
        else:
            print("!!! could not find the web server's event loop"); ok = False

# The handler that actually keys. "t" and "r" are queued for the UI
# thread by remote_execute(), so nothing is called across threads.
s = open(os.path.join(d,'webserver.c')).read()
if 'remote_mic_set_ptt_handler' not in s:
    s = s.replace('static void fn(struct mg_connection *c, int ev',
      'static void web_ptt(int on){ remote_execute(on ? "t" : "r"); }\n\n'
      'static void fn(struct mg_connection *c, int ev', 1)
    i = s.find('mg_http_listen(&mgr')
    j = s.rfind('\n', 0, i) + 1
    s = s[:j] + s[j:j+(i-j)] + 'remote_mic_set_ptt_handler(web_ptt);\n  ' + s[i:]
    open(os.path.join(d,'webserver.c'),'w').write(s)
    print("    patched: webserver.c: PTT handler registered")

# VOX from the web microphone. Microphone frames were accepted only while the
# web mic was already active - and it only becomes active by receiving frames -
# so with VOX on and nobody keyed, every frame was dropped and VOX heard only
# the radio's own microphone. With VOX switched on, the frames are taken.
s = open(os.path.join(d,'webserver.c')).read()
if 'web mic feeds VOX' in s:
    print("    already : web microphone reaches VOX")
else:
    old = '      if (remote_mic_active())\n        remote_mic_write('
    chk = ('\telse if (cookie == NULL || strcmp(cookie, session_cookie)){\n'
           '\t\tweb_respond(c, "quit expired");\n'
           '\t\tprintf("Cookie not found, closing socket %s vs %s\\n", cookie, session_cookie);\n'
           '\t\tc->is_draining = 1;\n'
           '\t}\n')
    if s.count(old) != 1 or s.count(chk) != 1:
        print("!!! could not find the microphone frame gate in webserver.c"); ok = False
    else:
        # only from the connection that last sent a request with the login cookie
        s = s.replace(old, '      //web mic feeds VOX: frames are taken while keyed, or while VOX is on\n'
                           '      //and they come from the connection that is logged in\n'
                           '      if (remote_mic_active() || (vox_enabled && c == web_mic_conn))\n'
                           '        remote_mic_write(', 1)
        s = s.replace(chk, chk + '\telse if ((web_mic_conn = c) == NULL)\n'
                                 '\t\t;   // never true: notes which connection is logged in\n', 1)
        s = s.replace('#include "remote_mic.h"', '#include "remote_mic.h"\nextern int vox_enabled;\n'
                      'static struct mg_connection *web_mic_conn = NULL;   // the logged-in web client', 1)
        open(os.path.join(d,'webserver.c'),'w').write(s)
        print("    patched: webserver.c: web microphone reaches VOX")

# ---- sbitx.c -----------------------------------------------------------
s = open(os.path.join(d,'sbitx.c')).read()
if 'remote_mic_read' not in s:
    anchor = None
    for cand in ['\tif (usb_mic_active())', 'void sound_process(']:
        if cand in s: anchor = cand; break
    if anchor is None:
        print("!!! could not find sound_process() in sbitx.c"); ok = False
    elif anchor.startswith('\tif (usb_mic_active'):
        s = s.replace(anchor,
            '\tif (remote_mic_active())\n'
            '\t\tremote_mic_read(input_mic, n_samples);   // voice from the tablet\n'
            '\telse ' + anchor.lstrip('\t'), 1)
    else:
        k = s.find('{', s.find(anchor))
        k = s.find('\n', k) + 1
        s = s[:k] + ('\tif (remote_mic_active())\n'
                     '\t\tremote_mic_read(input_mic, n_samples);   // voice from the tablet\n') + s[k:]
    if ok:
        if '#include "remote_mic.h"' not in s:
            s = s.replace('#include "sdr_ui.h"', '#include "sdr_ui.h"\n#include "remote_mic.h"', 1)
        open(os.path.join(d,'sbitx.c'),'w').write(s)
        print("    patched: sbitx.c: microphone injected into the transmit path")

# The remote audio scale. output_speaker is 32-bit full scale - the USB
# speaker path clips it at +/-2,147,483,000 - but the stock remote path
# divides by 32786 into an int16_t. 2,147,483,647/32786 is about 65,500
# and an int16_t stops at 32,767, so anything past half scale wraps round
# into noise instead of getting louder. 65536 is the right divisor, and
# the clamp catches the ends.
s = open(os.path.join(d,'sbitx.c')).read()
if '/ 32786' in s and 'remote audio: 32-bit' not in s:
    s = s.replace(
        "\t\tsamples[i] = q_read(&qremote) / 32786;",
        "\t\t// remote audio: 32-bit full scale down to 16-bit, with the ends clamped\n"
        "\t\tint32_t rs = q_read(&qremote) / 65536;\n"
        "\t\tif (rs >  32767) rs =  32767;\n"
        "\t\tif (rs < -32768) rs = -32768;\n"
        "\t\tsamples[i] = (int16_t)rs;", 1)
    open(os.path.join(d,'sbitx.c'),'w').write(s)
    print("    patched: sbitx.c: remote audio scaling corrected")
elif 'remote audio: 32-bit' in s:
    print("    already : remote audio scaling")
else:
    print("    note    : remote audio scaling line not found - left alone")


# The remote listener was tapped inside the demodulator, BEFORE the whole
# post-demod chain: notch, contour, AI noise reduction, the RX equalizer and
# the audio boost all run afterwards on output_speaker. So those controls
# changed the radio's own speaker and did nothing to the laptop's audio.
# Move the tap to the end of the chain, where it carries what the operator
# at the radio actually hears.
s = open(os.path.join(d,'sbitx.c')).read()
if 'remote audio: tapped after the receive chain' not in s:
    old_tap = ("\t\t//push the samples to the remote audio queue, decimated to 16000 samples/sec\n"
               "\t\tfor (i = 0; i < MAX_BINS/2; i += 6)\n"
               "\t\t\tq_write(&qremote, output_speaker[i]);\n")
    new_tap = ("\t\t//the remote audio tap moved to the end of the receive chain, after\n"
               "\t\t//notch, contour, AI NR, the equalizer and the boost - see below\n")
    tail = ("\t\tapply_eq(&eq_rx, output_speaker, n_samples);   "
            "// RX equalizer, after Contour, before Audio Boost\n"
            "\t\tapply_audio_boost(output_speaker, n_samples);\n")
    if old_tap not in s:
        print("!!! could not find the remote audio tap in the demodulator"); ok = False
    elif tail not in s:
        print("!!! could not find the end of the receive chain in sbitx.c"); ok = False
    else:
        s = s.replace(old_tap, new_tap, 1)
        s = s.replace(tail, tail +
            "\t\t//remote audio: tapped after the receive chain, so the listener on the\n"
            "\t\t//tablet hears the same filters, equalizer and boost as the operator\n"
            "\t\t//at the radio. Decimated by 6: 96000 -> 16000 samples/sec.\n"
            "\t\tfor (int rq = 0; rq < n_samples; rq += 6)\n"
            "\t\t\tq_write(&qremote, output_speaker[rq]);\n", 1)
        open(os.path.join(d,'sbitx.c'),'w').write(s)
        print("    patched: sbitx.c: remote audio carries the full receive chain")
else:
    print("    already : remote audio tapped after the receive chain")


# usb_card_unmute() switches the USB card's playback on at 90% when USBS goes
# ON, and nothing ever reverses it: turning USBS OFF stops the radio feeding
# the card but leaves the card itself wide open, so it stays audible. Add the
# matching silence step, and clear the ok flags so a stale one cannot make
# usb_speaker_active() lie after a restart of the thread.
s = open(os.path.join(d,'usbaudio.c')).read() if os.path.exists(os.path.join(d,'usbaudio.c')) else None
if s is None:
    print("    skipped : usbaudio.c is not in this build")
elif 'usb_card_silence' in s:
    print("    already : USB card silenced when the speaker is switched off")
else:
    sig = "static void *speaker_loop(void *arg){"
    off_spk = ("\telse if (!on && spk_run){\n"
               "\t\tspk_run = 0;\n"
               "\t\tpthread_join(spk_thread, NULL);\n"
               "\t}")
    off_mic = ("\telse if (!on && mic_run){\n"
               "\t\tmic_run = 0;\n"
               "\t\tpthread_join(mic_thread, NULL);\n"
               "\t}")
    if sig not in s or off_spk not in s or off_mic not in s:
        print("!!! could not find the USB speaker/mic switch-off points"); ok = False
    else:
        silence = (
          "// The mirror of usb_card_unmute(): put the card's playback back to\n"
          "// silence when the speaker is switched off, so the USB speaker does not\n"
          "// stay live on whatever else happens to reach that card.\n"
          "static void usb_card_silence(const char *dev){\n"
          "\tint card = -1;\n"
          "\tconst char *c = strchr(dev, ':');\n"
          "\tif (c) card = atoi(c + 1);\n"
          "\tif (card < 0) return;\n"
          "\tchar name[24];\n"
          "\tsnprintf(name, sizeof(name), \"hw:%d\", card);\n"
          "\tsnd_mixer_t *m = NULL;\n"
          "\tif (snd_mixer_open(&m, 0) < 0) return;\n"
          "\tif (snd_mixer_attach(m, name) < 0 || snd_mixer_selem_register(m, NULL, NULL) < 0 || snd_mixer_load(m) < 0){\n"
          "\t\tsnd_mixer_close(m);\n"
          "\t\treturn;\n"
          "\t}\n"
          "\tfor (snd_mixer_elem_t *e = snd_mixer_first_elem(m); e; e = snd_mixer_elem_next(e)){\n"
          "\t\tif (!snd_mixer_selem_is_active(e) || !snd_mixer_selem_has_playback_switch(e))\n"
          "\t\t\tcontinue;\n"
          "\t\tsnd_mixer_selem_set_playback_switch_all(e, 0);\n"
          "\t}\n"
          "\tsnd_mixer_close(m);\n"
          "\tprintf(\"[USB] playback switched off on %s\\n\", dev);\n"
          "}\n\n")
        s = s.replace(sig, silence + sig, 1)
        s = s.replace(off_spk,
          "\telse if (!on && spk_run){\n"
          "\t\tspk_run = 0;\n"
          "\t\tpthread_join(spk_thread, NULL);\n"
          "\t\tspk_ok = 0;\n"
          "\t\tif (spk_dev[0])\n"
          "\t\t\tusb_card_silence(spk_dev);\n"
          "\t}", 1)
        s = s.replace(off_mic,
          "\telse if (!on && mic_run){\n"
          "\t\tmic_run = 0;\n"
          "\t\tpthread_join(mic_thread, NULL);\n"
          "\t\tmic_ok = 0;\n"
          "\t}", 1)
        open(os.path.join(d,'usbaudio.c'),'w').write(s)
        print("    patched: usbaudio.c: USB card silenced when the speaker is switched off")


# USBM and USBS must work independently. The speaker branch re-applies the
# radio's own Master volume, the microphone branch never did - so turning the
# microphone on while the speaker was off left Master at whatever it was,
# which is why the radio went quiet with only the microphone in use.
s = open(os.path.join(d,'sbitx.c')).read()
if 'usb_mic: keep the radio' in s:
    print("    already : USBM refreshes the radio's own audio")
else:
    old = ('\telse if (!strcmp(cmd, "usb_mic")){\n'
           '\t\tint on = !strcmp(value, "ON");\n'
           '\t\tusb_mic_enable(on);\n'
           '\t\tstrcpy(response, usb_mic_active() == on ? "ok" : "failed");\n'
           '\t}')
    if old not in s:
        print("!!! could not find the usb_mic branch in sbitx.c"); ok = False
    else:
        s = s.replace(old,
          '\telse if (!strcmp(cmd, "usb_mic")){\n'
          '\t\tint on = !strcmp(value, "ON");\n'
          '\t\tusb_mic_enable(on);\n'
          '\t\t//usb_mic: keep the radio\'s own output in step. USBS re-applies\n'
          '\t\t//Master, USBM never did, so switching the microphone on with the\n'
          '\t\t//speaker off could leave the radio silent until the next TX/RX\n'
          '\t\t//change. The two switches are meant to work independently.\n'
          '\t\tfast_mixer(audio_card, "Master", RX_MASTER_VOL);\n'
          '\t\tstrcpy(response, usb_mic_active() == on ? "ok" : "failed");\n'
          '\t}', 1)
        open(os.path.join(d,'sbitx.c'),'w').write(s)
        print("    patched: sbitx.c: USBM and USBS work independently")

# VOX with the web microphone. The web mic starts with a cushion of digital
# silence and drops out now and then; those zero blocks pulled the radio's VOX
# background estimate down to nothing, so room noise keyed the transmitter.
s = open(os.path.join(d,'sbitx.c')).read()
if 'vox: web-mic aware' in s:
    print("    already : VOX ignores web-mic gaps")
else:
    OLD1 = ('\t\tlvl /= n_samples;\n'
            '\t\tvox_smooth = 0.5 * vox_smooth + 0.5 * lvl;\n'
            '\t\tlvl = vox_smooth;\n')
    NEW1 = ('\t\tlvl /= n_samples;\n'
            '\t\t//vox: web-mic aware. The web microphone arrives in bursts, starts\n'
            '\t\t//with a cushion of digital silence and drops out for a moment now\n'
            '\t\t//and then. Those zero blocks dragged the background estimate down to\n'
            '\t\t//nothing, so ordinary room noise then keyed the transmitter, over and\n'
            '\t\t//over. Digital silence says nothing about the room: on receive it is\n'
            '\t\t//skipped, and the estimate starts afresh whenever the microphone\n'
            '\t\t//changes between the radio\'s own and the web one.\n'
            '\t\tstatic int vox_was_remote = -1;\n'
            '\t\tint vox_remote = remote_mic_active();\n'
            '\t\tif (vox_remote != vox_was_remote){\n'
            '\t\t\tvox_was_remote = vox_remote;\n'
            '\t\t\tvox_floor_rx = 0.0;\n'
            '\t\t\tvox_smooth = 0.0;\n'
            '\t\t}\n'
            '\t\tint vox_skip = !in_tx && lvl < 2.0e5;\n'
            '\t\tif (!vox_skip)\n'
            '\t\t\tvox_smooth = (vox_smooth > 0.0) ? 0.5 * vox_smooth + 0.5 * lvl : lvl;\n'
            '\t\tlvl = vox_smooth;\n')
    OLD2 = ('\t\tif (!in_tx){\n'
            '\t\t\tif (vox_floor_rx <= 0.0)\n')
    NEW2 = ('\t\tif (vox_skip){\n'
            '\t\t\t;   // digital silence on receive: nothing learned, nothing keyed\n'
            '\t\t}\n'
            '\t\telse if (!in_tx){\n'
            '\t\t\tif (vox_floor_rx <= 0.0)\n')
    if s.count(OLD1) != 1 or s.count(OLD2) != 1:
        print("!!! could not find the VOX level check in sbitx.c"); ok = False
    else:
        s = s.replace(OLD1, NEW1, 1).replace(OLD2, NEW2, 1)
        open(os.path.join(d,'sbitx.c'),'w').write(s)
        print("    patched: sbitx.c: VOX ignores web-mic gaps")

# SCRN off on the web page also silences the radio's own speaker; the laptop
# keeps its audio (that is tapped in software, before the codec).
s = open(os.path.join(d,'sbitx.c')).read()
if 'radio_speaker_muted' in s:
    print("    already : radio speaker follows SCRN")
else:
    m_old = '#define RX_MASTER_VOL (usb_speaker_active() ? 0 : rx_vol)'
    r_old = '\telse if (!strcmp(cmd, "usb_mic")){\n'
    if s.count(m_old) != 1 or s.count(r_old) != 1:
        print("!!! could not find the speaker volume in sbitx.c"); ok = False
    else:
        s = s.replace(m_old,
          'int radio_speaker_muted = 0;   //radio speaker: off while the web page has the radio screen off\n'
          '#define RX_MASTER_VOL ((usb_speaker_active() || radio_speaker_muted) ? 0 : rx_vol)', 1)
        s = s.replace(r_old,
          '\telse if (!strcmp(cmd, "radio_mute")){\n'
          '\t\t//radio speaker: SCRN off on the web page silences the radio itself;\n'
          '\t\t//the laptop audio is tapped in software and keeps playing\n'
          '\t\tradio_speaker_muted = !strcmp(value, "ON");\n'
          '\t\tfast_mixer(audio_card, "Master", RX_MASTER_VOL);\n'
          '\t\tstrcpy(response, "ok");\n'
          '\t}\n' + r_old, 1)
        open(os.path.join(d,'sbitx.c'),'w').write(s)
        print("    patched: sbitx.c: radio speaker follows SCRN")

# SCRN off must silence the radio during transmit too: Master has to stay at
# its TX level then (it also carries the transmit audio), and in FT8 the
# speaker channel carries the outgoing tones. The speaker samples are zeroed
# instead; the laptop's audio was taken earlier in the chain.
s = open(os.path.join(d,'sbitx.c')).read()
if 'speaker silent with SCRN off' in s:
    print("    already : radio speaker silent in TX with SCRN off")
else:
    old = '\t\tusb_speaker_write(output_speaker, n_samples, g);\n\t}\n}\n'
    if s.count(old) != 1:
        print("!!! could not find the end of sound_process in sbitx.c"); ok = False
    else:
        s = s.replace(old, '\t\tusb_speaker_write(output_speaker, n_samples, g);\n\t}\n'
          '\t//radio speaker silent with SCRN off - in TX as well, where Master stays up\n'
          '\t//for the transmit audio and FT8 sends its tones to the speaker\n'
          '\tif (radio_speaker_muted)\n'
          '\t\tmemset(output_speaker, 0, n_samples * sizeof(int32_t));\n'
          '}\n', 1)
        open(os.path.join(d,'sbitx.c'),'w').write(s)
        print("    patched: sbitx.c: radio speaker silent in TX with SCRN off")


# "USB speaker: no USB sound device found" was printed for every failure -
# card not listed, card busy, card refusing 48 kHz alike - while the real
# reason went to stdout where nobody sees it. Keep the real reason and show it.
s = open(os.path.join(d,'usbaudio.c')).read() if os.path.exists(os.path.join(d,'usbaudio.c')) else None
if s is None:
    print("    skipped : usbaudio.c is not in this build")
elif 'usb_last_error' in s:
    print("    already : USB failures report their real reason")
else:
    reps = [
     ('static snd_pcm_t *open_pcm(const char *dev, snd_pcm_stream_t stream, int channels){',
      '// the reason the last USB switch-on failed, for the console\n'
      'static char usb_err[160];\n'
      'const char *usb_last_error(void){ return usb_err; }\n\n'
      'static snd_pcm_t *open_pcm(const char *dev, snd_pcm_stream_t stream, int channels){'),
     ('\t\tprintf("[USB] cannot open %s: %s%s\\n", dev, snd_strerror(e),\n'
      '\t\t\te == -EBUSY ? " (another program is using it, for example PulseAudio)" : "");',
      '\t\tprintf("[USB] cannot open %s: %s%s\\n", dev, snd_strerror(e),\n'
      '\t\t\te == -EBUSY ? " (another program is using it, for example PulseAudio)" : "");\n'
      '\t\tsnprintf(usb_err, sizeof(usb_err), "%s found but cannot be opened: %s%s", dev, snd_strerror(e),\n'
      '\t\t\te == -EBUSY ? " - the desktop sound server (PipeWire/PulseAudio) is holding it" : "");'),
     ('\t\tprintf("[USB] %s did not accept 48 kHz, %d channels\\n", dev, channels);',
      '\t\tprintf("[USB] %s did not accept 48 kHz, %d channels\\n", dev, channels);\n'
      '\t\tsnprintf(usb_err, sizeof(usb_err), "%s found but refuses 48 kHz, %d channel%s", dev, channels, channels > 1 ? "s" : "");'),
    ]
    ok_all = True
    for a, b in reps:
        if a not in s: ok_all = False; break
        s = s.replace(a, b, 1)
    nf = '\t\t\tprintf("[USB] no USB sound device found (checked /proc/asound/cards)\\n");\n'
    if ok_all and s.count(nf) == 2:
        s = s.replace(nf, nf + '\t\t\tsnprintf(usb_err, sizeof(usb_err), "no USB sound card listed in /proc/asound/cards - is it plugged in?");\n')
        s = s.replace('int usb_speaker_enable(int on){\n\tif (on && !spk_run){\n',
                      'int usb_speaker_enable(int on){\n\tif (on && !spk_run){\n\t\tusb_err[0] = 0;\n', 1)
        s = s.replace('int usb_mic_enable(int on){\n\tif (on && !mic_run){\n',
                      'int usb_mic_enable(int on){\n\tif (on && !mic_run){\n\t\tusb_err[0] = 0;\n', 1)
        open(os.path.join(d,'usbaudio.c'),'w').write(s)
        print("    patched: usbaudio.c: USB failures keep their real reason")
    else:
        print("!!! could not find the USB error points in usbaudio.c"); ok = False

s = open(os.path.join(d,'sbitx_gtk.c')).read()
if 'usb_last_error()' in s:
    print("    already : the console shows the real USB reason")
else:
    old = '\t\tsprintf(msg, "USB %s: no USB sound device found\\r\\n", what);'
    if old not in s:
        print("!!! could not find the USB message in sbitx_gtk.c"); ok = False
    else:
        s = s.replace('static int usb_toggle_press(struct field *f, const char *cmd, const char *what){',
                      'const char *usb_last_error(void);\n'
                      'static int usb_toggle_press(struct field *f, const char *cmd, const char *what){', 1)
        s = s.replace('\t\tchar msg[100];\n' + old,
                      '\t\tchar msg[220];\n'
                      '\t\tconst char *why = usb_last_error();\n'
                      '\t\tif (why && why[0])\n'
                      '\t\t\tsnprintf(msg, sizeof(msg), "USB %s: %s\\r\\n", what, why);\n'
                      '\t\telse\n'
                      '\t\t\tsprintf(msg, "USB %s: no USB sound device found\\r\\n", what);', 1)
        open(os.path.join(d,'sbitx_gtk.c'),'w').write(s)
        print("    patched: sbitx_gtk.c: the console shows the real USB reason")

# ---- sbitx_gtk.c : let the web reach the DSP ---------------------------
# The DSP filters are switched on from the touchscreen's own handlers, which
# call sdr_request() directly - do_nr_threshold() and friends. cmd_exec had
# no path to them, so a web client could set NRVL's level while the filter
# itself stayed off, and nothing it did changed the audio. These two
# commands give the web the same reach the touchscreen has:
#     dsp nr=ON          anything sdr_request() understands
#     dspstate           reports which filters are on, to the console
s = open(os.path.join(d,'sbitx_gtk.c')).read()
# An earlier run may have put an older version of this block in. Its marker
# made every later run report "already" and keep the old code - which is how
# the focus_field fix never reached the radio. Take the old block out first,
# so the current one always goes in.
_start = s.find('\telse if (!strcmp(exec, "dsp")){')
_anchor = s.find("\telse if (exec[0] == 'F' && isdigit(exec[1])){")
if 0 <= _start < _anchor:
    s = s[:_start] + s[_anchor:]
    print("    replacing the cmd_exec additions from an earlier run")
if 'DSPSTATE' not in s:
    anchor_c = "\telse if (exec[0] == 'F' && isdigit(exec[1])){"
    if anchor_c not in s:
        print("!!! could not find the macro branch in cmd_exec"); ok = False
    else:
        add = (
          '\telse if (!strcmp(exec, "dsp")){\n'
          '\t\t//the same reach the touchscreen has: nr=ON, nb_threshold=4, notch=OFF ...\n'
          '\t\tchar dsp_response[100];\n'
          '\t\tsdr_request(args, dsp_response);\n'
          '\t}\n'
          '\telse if (!strcmp(exec, "press")){\n'
          '\t\t//RECD, PLAY, ERAS, EXPT, SWPT and FDVW are FIELD_NUMBER with\n'
          '\t\t//min=max=0: set_field() clamps any value to 0 and does nothing,\n'
          '\t\t//so the only way to work them is the way the touchscreen does -\n'
          '\t\t//call the handler with GDK_BUTTON_PRESS.\n'
          '\t\tfor (char *p = args; *p; p++) *p = toupper(*p);\n'
          '\t\tstruct field *pf = get_field_by_label(args);\n'
          '\t\tif (pf){\n'
          '\t\t\t//exactly what a finger on the screen does: the button handler\n'
          '\t\t\t//calls focus_field() first, which is what flips a TOGGLE and\n'
          '\t\t\t//steps a SELECTION before the field handler sees it. USBS and\n'
          '\t\t\t//USBM depend on that - their real work is in the press handler,\n'
          '\t\t\t//so setting the field value alone changed the label and nothing\n'
          '\t\t\t//else.\n'
          '\t\t\tstruct field *keep_focus = f_focus, *keep_hover = f_hover;\n'
          '\t\t\tfocus_field(pf);\n'
          '\t\t\tif (pf->fn)\n'
          '\t\t\t\tpf->fn(pf, NULL, GDK_BUTTON_PRESS,\n'
          '\t\t\t\t\tpf->x + pf->width/2, pf->y + pf->height/2, 1);\n'
          '\t\t\t//focus_field() also hands the radio\'s knob to this field. A press\n'
          '\t\t\t//from the web must not: with USBS left focused, turning the knob\n'
          '\t\t\t//to raise the volume flipped USBS off instead. Give it back.\n'
          '\t\t\tf_focus = keep_focus;\n'
          '\t\t\tf_hover = keep_hover;\n'
          '\t\t\tupdate_field(pf);\n'
          '\t\t\tif (keep_focus) update_field(keep_focus);\n'
          '\t\t}\n'
          '\t}\n'
          '\telse if (!strcmp(exec, "screen")){\n'
          '\t\t//RADIO SCREEN on the web page: the radio\'s own display dark or lit.\n'
          '\t\t//Only the screen - the radio keeps running. screen.sh says what it did.\n'
          '\t\tchar sc_cmd[400], sc_line[200];\n'
          '\t\tconst char *sc_home = getenv("HOME");\n'
          '\t\tsnprintf(sc_cmd, sizeof(sc_cmd), "bash \\"%s/sbitx/screen.sh\\" %s 2>&1",\n'
          '\t\t\tsc_home ? sc_home : "/home/pi", strcmp(args, "on") ? "off" : "on");\n'
          '\t\tchar sc_r[40], sc_q[40];\n'
          '\t\tstrcpy(sc_q, strcmp(args, "on") ? "radio_mute=ON" : "radio_mute=OFF");\n'
          '\t\tsdr_request(sc_q, sc_r);\n'
          '\t\twrite_console(FONT_LOG, strcmp(args, "on") ? "Radio speaker muted - laptop audio only\\n"\n'
          '\t\t\t: "Radio speaker on\\n");\n'
          '\t\tFILE *sc_p = popen(sc_cmd, "r");\n'
          '\t\tif (!sc_p)\n'
          '\t\t\twrite_console(FONT_LOG, "screen: could not run screen.sh\\n");\n'
          '\t\telse {\n'
          '\t\t\twhile (fgets(sc_line, sizeof(sc_line), sc_p))\n'
          '\t\t\t\twrite_console(FONT_LOG, sc_line);\n'
          '\t\t\tpclose(sc_p);\n'
          '\t\t}\n'
          '\t}\n'
          '\telse if (!strcmp(exec, "dspstate")){\n'
          '\t\t//which filters are actually switched on - the web cannot see\n'
          '\t\t//these otherwise, they are not fields\n'
          '\t\tchar dsp_state[220];\n'
          '\t\tsprintf(dsp_state, "DSPSTATE build=' + BUILD + ' nr=%d nb=%d notch=%d contour=%d "\n'
          '\t\t\t"formant=%d valley=%d miccomp=%d boost=%d ainr=%d scrnoff=%d\\n",\n'
          '\t\t\tbaseline_nr_enabled, noise_blanker_enabled, notch_enabled,\n'
          '\t\t\tcontour_enabled, formant_protect_enabled, formant_valley_enabled,\n'
          '\t\t\tmic_comp_enabled, audio_boost_enabled, ai_nr_level, radio_speaker_muted);\n'
          '\t\twrite_console(FONT_LOG, dsp_state);\n'
          '\t}\n')
        s = s.replace(anchor_c, add + anchor_c, 1)
        if 'extern int radio_speaker_muted;' not in s:
            s = s.replace('extern int audio_boost_enabled;',
                          'extern int audio_boost_enabled;\nextern int radio_speaker_muted;', 1)
        if 'extern int ai_nr_level;' not in s:
            s = s.replace('extern int audio_boost_enabled;',
                          'extern int audio_boost_enabled;\nextern int ai_nr_level;', 1)
        open(os.path.join(d,'sbitx_gtk.c'),'w').write(s)
        print("    patched: sbitx_gtk.c: web access to the DSP filters")
else:
    print("    already : web access to the DSP filters")

# Check what actually landed, rather than trusting that it did.
print("--- verifying")
need = [('webserver.c', '#include "remote_mic.h"',  'microphone header'),
        ('webserver.c', 'remote_mic_write',          'microphone audio accepted'),
        ('webserver.c', 'remote_ptt',                'remote PTT'),
        ('webserver.c', 'remote_mic_watchdog',       'transmit watchdog'),
        ('webserver.c', 'send_tx_state',             'transmit state reported'),
        ('sbitx.c',     'remote_mic_read',           'microphone into transmit'),
        ('sbitx.c',     'remote audio: 32-bit',      'remote audio scaling'),
        ('sbitx_gtk.c', 'DSPSTATE',                  'web access to the DSP'),
        ('sbitx_gtk.c', 'focus_field(pf)',           'press works the way a finger does'),
        ('sbitx_gtk.c', 'f_focus = keep_focus',      'a web press leaves the knob where it was'),
        ('webserver.c', 'send_nr_state(c);',         'live noise reduction reported'),
        ('sbitx_gtk.c', 'build=' + BUILD,            'build stamp ' + BUILD),
        ('sbitx.c',     'tapped after the receive chain', 'remote audio after the DSP chain'),
        ('sbitx.c',     "usb_mic: keep the radio",     'USBM and USBS independent'),
        ('sbitx.c',     'vox: web-mic aware',          'VOX ignores web-mic gaps'),
        ('webserver.c', 'web mic feeds VOX',           'web microphone reaches VOX'),
        ('sbitx_gtk.c', 'strcmp(exec, "screen")',     'radio screen switch'),
        ('sbitx.c',     'radio_speaker_muted',         'radio speaker follows SCRN'),
        ('sbitx.c',     'speaker silent with SCRN off', 'radio silent in TX with SCRN off'),
        ('sbitx_gtk.c', 'radio_mute=ON',               'SCRN mutes the radio speaker'),
        ('usbaudio.c',  'usb_last_error',              'USB failures keep their reason'),
        ('sbitx_gtk.c', 'usb_last_error()',            'console shows the real USB reason'),
        ('sbitx_gtk.c', 'strcmp(exec, "press")',      'press for the action fields'),
        ('webserver.c', 'stat:tx',                    'transmit state read from the DSP')]
for fn, token, why in need:
    body = open(os.path.join(d, fn)).read()
    if token in body:
        print("    ok      : %s" % why)
    else:
        print("    MISSING : %s  (%s in %s)" % (why, token, fn)); ok = False

# The watchdog must be INSIDE the event loop, not in a loop of its own.
body = open(os.path.join(d, 'webserver.c')).read()
if 'for (;;) remote_mic_watchdog' in body:
    print("    MISSING : watchdog is in its own loop - the web server would never run"); ok = False

sys.exit(0 if ok else 1)
PY

# ---- Makefile ----------------------------------------------------------
if ! grep -q "remote_mic" "$DEST/Makefile" 2>/dev/null; then
  if grep -qE "webserver\.(c|o)" "$DEST/Makefile"; then
    sed -i -E 's/\bwebserver\.o\b/webserver.o remote_mic.o/; s/\bwebserver\.c\b/webserver.c remote_mic.c/' "$DEST/Makefile"
    echo "=== Added remote_mic to the Makefile"
  else
    echo "!!! Could not add remote_mic to the Makefile automatically."
    echo "    Add remote_mic.c (or remote_mic.o) beside webserver and rebuild."
  fi
fi

echo "=== Rebuilding (only the files that changed)"
cd "$DEST" || die "could not enter $DEST"
# No "make clean": it deleted the working program BEFORE building the new one,
# so a failed or interrupted build left the radio with no program at all. The
# Makefile already rebuilds exactly the files the patches touched. And the
# working program is kept aside, to be put back if this build fails.
[ -f sbitx ] && cp -p sbitx "$BACKUP/sbitx.working"
set -o pipefail
if make 2>&1 | tail -8 && [ -x sbitx ]; then
  set +o pipefail
  echo
  echo "  Old files are in $BACKUP"
  echo

  # A new binary on disk does nothing while the old program keeps running -
  # and "restart the radio" was a step that could quietly not happen, which
  # left every fix in this build invisible. So restart it here, on the same
  # display it was using, and check the new one actually stays up.
  # The page goes in only now, after the build worked. Copying it first left
  # a new page talking to an old radio whenever the build or restart failed.
  mkdir -p "$DEST/web" && cp "$WEB/m.html" "$DEST/web/" && \
    sed -i "s/const PAGE_BUILD = \"dev\";/const PAGE_BUILD = \"$BUILD\";/" "$DEST/web/m.html" && \
    echo "=== Page installed (build $BUILD)"

  echo "=== Restarting the radio program"
  # every running copy, with its owner: one started with sudo belongs to root,
  # and a plain kill from this console cannot stop it
  OLD_PIDS=$(ps -eo pid=,comm= | awk '$2=="sbitx"{print $1}')
  RUN_DISPLAY=":0"
  for P in $OLD_PIDS; do
    D=$(tr '\0' '\n' < /proc/$P/environ 2>/dev/null | sed -n 's/^DISPLAY=//p')
    [ -n "$D" ] && RUN_DISPLAY="$D"
    OWNER=$(ps -o user= -p "$P" 2>/dev/null | tr -d ' ')
    kill "$P" 2>/dev/null || sudo -n kill "$P" 2>/dev/null
    for i in 1 2 3 4 5 6 7 8 9 10; do [ -d /proc/$P ] || break; sleep 0.5; done
    # "is it still there" must not use kill -0: on another user's process that
    # fails with "not permitted", which reads exactly like "gone"
    if [ -d /proc/$P ]; then
      kill -9 "$P" 2>/dev/null || sudo -n kill -9 "$P" 2>/dev/null
      sleep 0.5
    fi
    if [ -d /proc/$P ]; then
      echo "  !!! could not stop the running radio (pid $P, owner $OWNER)."
      echo "      Stop it with:  sudo kill $P    then run this installer again."
      STUCK=1
    else
      echo "    stopped the old one (pid $P, owner $OWNER, display $RUN_DISPLAY)"
    fi
  done
  [ -z "$OLD_PIDS" ] && echo "    it was not running"
  if [ -z "${STUCK:-}" ]; then
    # The whole group is redirected and the subshell exec's into the radio, so
    # nothing is left holding this console's output open.
    ( cd "$DEST" && exec env DISPLAY="$RUN_DISPLAY" setsid nohup ./sbitx ) >>"$HOME/sbitx-remote.log" 2>&1 < /dev/null &
    sleep 5
    # it must be a NEW process: finding the old one by name proves nothing
    NEW_PID=""
    for P in $(ps -eo pid=,comm= | awk '$2=="sbitx"{print $1}'); do
      case " $OLD_PIDS " in *" $P "*) ;; *) NEW_PID=$P ;; esac
    done
    if [ -n "$NEW_PID" ]; then
      echo "    new build $BUILD running (pid $NEW_PID, display $RUN_DISPLAY)"
    else
      echo "  !!! the new program did not stay up. The end of its log:"
      tail -6 "$HOME/sbitx-remote.log" 2>/dev/null | sed 's/^/      /'
      echo "      Start it by hand with:  cd ~/sbitx && DISPLAY=:0 ./sbitx"
    fi
  fi
  echo
  echo "=== Sound cards the radio can see"
  sed 's/^/    /' /proc/asound/cards 2>/dev/null
  ps -e 2>/dev/null | grep -qE "pipewire|pulseaudio" && echo "    (a desktop sound server is running - it can hold a USB card)"
  echo
  echo "  Open:  https://$(hostname -I | awk '{print $1}'):8443/m.html"
  echo "  The status line on the page shows: radio $BUILD"
  echo

  # HTTPS is not a nice-to-have here. Browsers refuse a page the microphone
  # unless it arrived over https, so without this the tablet can listen but
  # cannot transmit - which is half the point. Done here rather than left as
  # a second command to remember.
  if [ -f "$HERE/enable_https.sh" ]; then
    echo "=== Setting up HTTPS, which transmitting requires"
    if sudo bash "$HERE/enable_https.sh"; then
      :
    else
      echo
      echo "  !!! HTTPS setup did not finish. The page will receive but not"
      echo "      transmit until it does. Run it again with:"
      echo "          sudo bash $HERE/enable_https.sh"
    fi
  else
    echo "  !!! enable_https.sh is missing from this folder. Transmit needs it."
  fi
else
  set +o pipefail
  echo
  echo "  BUILD FAILED - the lines above say why. Please send them to me."
  if [ -f "$BACKUP/sbitx.working" ] && [ ! -x sbitx ]; then
    cp -p "$BACKUP/sbitx.working" sbitx && echo "  Your previous radio program has been put back, so the radio still starts."
  fi
  echo "  The page was NOT changed and the running radio was NOT touched."
  echo "  To put the sources back exactly as they were:"
  echo "      cd $DEST && cp $BACKUP/*.c $BACKUP/Makefile . && make"
  exit 1
fi
