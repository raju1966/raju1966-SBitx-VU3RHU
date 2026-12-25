// Remote microphone and PTT for the sBitx web interface.
//
// Carries voice from a phone or tablet to the transmitter, mirroring the
// path remote_audio_output() already provides in the other direction:
// 16000 samples/sec, mono, signed 16-bit.
//
// Everything here is self-contained. Two hooks are needed in existing code
// and nothing else:
//
//   sbitx.c, top of sound_process(), beside the USB microphone:
//       if (remote_mic_active())
//           remote_mic_read(input_mic, n_samples);
//
//   webserver.c, where an inbound WebSocket frame arrives:
//       if (wm->flags & WEBSOCKET_OP_BINARY)
//           remote_mic_write((const int16_t *)wm->data.buf,
//                            wm->data.len / sizeof(int16_t));

#ifndef REMOTE_MIC_H
#define REMOTE_MIC_H

#include <stdint.h>

#define REMOTE_MIC_RATE 16000     // what the browser sends, matching the RX stream

// Audio arriving from the browser. Safe to call from the web server thread.
void remote_mic_write(const int16_t *samples, int count);

// Fills n_samples of 96 kHz mic audio. Call only when remote_mic_active().
void remote_mic_read(int32_t *samples, int n_samples);

// True while a remote transmission is in progress and trusted.
int  remote_mic_active(void);

// Remote PTT. on = 1 to key, 0 to unkey. Returns 1 if the radio keyed.
int  remote_ptt(int on);

// Called often from the audio path. Unkeys if the link has gone quiet,
// so a dropped connection cannot leave the radio transmitting.
void remote_mic_watchdog(void);

// Registered once at startup. remote_mic.c does not know how the radio keys,
// so the integration supplies it.
void remote_mic_set_ptt_handler(void (*fn)(int on));

// Diagnostics for the status line.
int  remote_mic_fill_ms(void);
int  remote_mic_underruns(void);

#endif
