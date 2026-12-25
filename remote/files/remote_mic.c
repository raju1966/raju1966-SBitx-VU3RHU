// Remote microphone and PTT for the sBitx web interface. See remote_mic.h.
//
// The browser sends 16000 samples/sec mono 16-bit, the same rate and format
// remote_audio_output() sends in the other direction. Here it is buffered
// against network jitter, upsampled six times to the radio's 96 kHz, and
// handed to the transmitter through the same seam the USB microphone uses.
//
// Nothing in this file knows how the radio keys. The integration registers a
// handler, so adding remote operation touches two lines of existing code and
// this file carries everything else.

#include <stdio.h>
#include <string.h>
#include <time.h>
#include <stdatomic.h>
#include "remote_mic.h"

#define RING_SAMPLES   32768          // 2 s at 16 kHz, a power of two for cheap wrapping
#define RING_MASK      (RING_SAMPLES - 1)
#define UPSAMPLE       6              // 16000 -> 96000, exactly
#define PREBUFFER      1600           // 100 ms before speaking starts: covers ordinary Wi-Fi jitter
#define MAX_FILL       8000           // 500 ms: beyond this the operator hears themselves late, so catch up
#define SAMPLE_SHIFT   15             // int16 -> int32, matching the codec and USB mic paths

// A dropped connection must not leave the radio transmitting into an antenna.
// The browser sends audio continuously while keyed, so silence on the wire
// means the link is gone, not that the operator stopped talking.
#define WATCHDOG_MS    1500

// The browser also streams the microphone while the radio's VOX is switched
// on, without keying - that is the only way VOX can hear the operator. While
// that audio keeps arriving it replaces the radio's own microphone, for VOX
// and, once VOX keys, for the transmission. 300 ms of silence on the wire
// hands the microphone back to the radio.
#define LISTEN_MS      300

static int16_t  ring[RING_SAMPLES];
static atomic_uint head, tail;        // head written by the web thread, tail by the audio thread

static int      keyed;                // the radio is transmitting for us
static int      streaming;            // past prebuffer, feeding real audio
static atomic_uint last_write_ms;    // 32-bit on purpose: 64-bit atomics need libatomic on the Pi's 32-bit ARM
static int      underruns;
static int32_t  last_sample;          // for interpolation across block boundaries
static int      frac;                 // position between two input samples, 0..UPSAMPLE-1

static void (*ptt_handler)(int on);

void remote_mic_set_ptt_handler(void (*fn)(int on)){ ptt_handler = fn; }

static int64_t now_ms(void){
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

// milliseconds as a wrapping 32-bit stamp; 0 is kept for "never"
static unsigned stamp_ms(void){ unsigned t = (unsigned)now_ms(); return t ? t : 1; }
static unsigned since_ms(unsigned t){ return (unsigned)now_ms() - t; }

static unsigned fill(void){
	return (atomic_load(&head) - atomic_load(&tail)) & RING_MASK;
}

void remote_mic_write(const int16_t *samples, int count){
	if (!samples || count <= 0)
		return;

	unsigned h = atomic_load(&head);
	for (int i = 0; i < count; i++){
		ring[h & RING_MASK] = samples[i];
		h++;
	}
	atomic_store(&head, h);

	// Too far ahead means the operator is hearing their own voice late and
	// every reply arrives behind the conversation. Drop the oldest audio
	// rather than let the delay grow without limit.
	if (fill() > MAX_FILL){
		unsigned t = atomic_load(&tail);
		atomic_store(&tail, (t + (fill() - MAX_FILL)) & RING_MASK);
	}

	atomic_store(&last_write_ms, stamp_ms());
}

int remote_mic_active(void){
	if (keyed)
		return 1;
	unsigned t = atomic_load(&last_write_ms);
	return t && since_ms(t) < LISTEN_MS;
}

void remote_mic_read(int32_t *samples, int n_samples){
	if (!samples || n_samples <= 0)
		return;

	if (!remote_mic_active()){
		memset(samples, 0, n_samples * sizeof(int32_t));
		streaming = 0;
		return;
	}

	// Wait for a cushion before the first sample, then keep going until the
	// buffer actually runs dry. Starting too early turns ordinary jitter
	// into chopped speech.
	if (!streaming){
		if (fill() < PREBUFFER){
			memset(samples, 0, n_samples * sizeof(int32_t));
			return;
		}
		streaming = 1;
		frac = 0;
		last_sample = 0;
	}

	unsigned t = atomic_load(&tail);
	for (int i = 0; i < n_samples; i++){
		if (frac == 0){
			if (((atomic_load(&head) - t) & RING_MASK) == 0){
				// Nothing left. Send silence, not the last sample repeated,
				// which would put a tone on the air. Re-buffer before
				// speaking again.
				underruns++;
				streaming = 0;
				atomic_store(&tail, t);
				memset(samples + i, 0, (n_samples - i) * sizeof(int32_t));
				return;
			}
			last_sample = ring[t & RING_MASK];
			t++;
		}

		// Linear interpolation between neighbouring 16 kHz samples. The
		// images this leaves sit around 16 kHz and above, far outside the
		// transmitter's 3 kHz filter, so they never reach the air.
		int32_t next = ring[t & RING_MASK];
		int32_t v = last_sample + ((next - last_sample) * frac) / UPSAMPLE;
		samples[i] = v << SAMPLE_SHIFT;

		if (++frac >= UPSAMPLE)
			frac = 0;
	}
	atomic_store(&tail, t);
}

int remote_ptt(int on){
	if (on){
		atomic_store(&head, 0);
		atomic_store(&tail, 0);
		streaming = 0;
		underruns = 0;
		atomic_store(&last_write_ms, stamp_ms());
		keyed = 1;
		if (ptt_handler)
			ptt_handler(1);
		return 1;
	}

	keyed = 0;
	streaming = 0;
	if (ptt_handler)
		ptt_handler(0);
	return 0;
}

void remote_mic_watchdog(void){
	if (!keyed)
		return;
	if (since_ms(atomic_load(&last_write_ms)) > WATCHDOG_MS){
		printf("[REMOTE] link went quiet while transmitting - unkeying\n");
		remote_ptt(0);
	}
}

int remote_mic_fill_ms(void){ return (int)(fill() * 1000 / REMOTE_MIC_RATE); }
int remote_mic_underruns(void){ return underruns; }
