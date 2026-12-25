// ainr.c -- AI noise reduction (RNNoise) for the sBitx RX audio path.
// See ainr.h for the interface.
//
// Data flow, per audio block (normally 1024 samples at 96 kHz):
//
//   speaker audio (96k) --lowpass+decimate--> 48k --> input ring
//                                                        |
//                                          worker thread: RNNoise, 480-sample frames
//                                                        |
//   mix <-- lowpass+interpolate <-- 48k <-- output ring (primed with silence)
//    ^
//    +-- original audio, delayed by exactly the same amount as the wet path
//
// The audio side waits until the output ring holds one block plus one frame
// before it draws on it at all, which gives the worker a block of slack: as
// long as it finishes each 10 ms frame within about 20 ms, nothing is missed.
// If it does fall behind, the missing stretch is filled with the time-aligned
// original audio and crossfaded at both ends, so the radio never goes silent
// or glitches.
//
// Nothing the worker produces is ever thrown away. An earlier version marked
// late samples to be discarded so the two paths "stayed in step", and that
// quietly guaranteed the pipeline could never fill: see the long note in
// ainr_process(). It is the reason AI noise reduction appeared to do nothing
// for a fortnight.

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <pthread.h>
#include <sched.h>
#include <errno.h>
#include <stdarg.h>
#include <time.h>
#include <stdint.h>
#include <sys/stat.h>
#include "rnnoise.h"
#include "ainr.h"

#define AINR_FRAME        480          // RNNoise frame: 10 ms at 48 kHz
#define AINR_MAX_BLOCK    4096         // largest 96 kHz block we accept
#define AINR_RING         32768        // power of two, 48 kHz samples
#define AINR_RING_MASK    (AINR_RING - 1)
#define AINR_PRIME48      1024         // silence pre-loaded into the output ring (~21 ms)
#define AINR_RNN_DELAY48  959          // RNNoise's own algorithmic delay at 48 kHz (~20 ms, measured)
#define AINR_TAPS         63           // anti-alias / anti-image lowpass, odd
#define AINR_FIR_GD       ((AINR_TAPS - 1) / 2)
// total delay of the wet path in 96 kHz samples: decimation FIR + silence
// prime + RNNoise delay + interpolation FIR. The dry path is delayed by the same.
#define AINR_DRY_DELAY    (2 * (AINR_FIR_GD) + 2 * (AINR_PRIME48 + AINR_RNN_DELAY48))
#define AINR_MAKEUP_MAX   3.0f         // most make-up gain (3.0 = +9.5 dB)
// RNNoise was trained on speech at normal levels. Weak speech (a distant
// station) looks like noise to it and is removed with the noise, so the audio
// is first brought to a steady level for the network, and the loudness is put
// back afterwards. Both gains move slowly, so nothing pumps.
#define AINR_TARGET_RMS   3000.0f      // wanted level at the network input (about -21 dBFS)
#define AINR_IN_GAIN_MAX  10.0f        // most pre-gain (+20 dB)
#define AINR_GHIST        32           // blocks of pre-gain history
#define AINR_XFADE        384          // 4 ms crossfade from live to cleaned audio
#define AINR_SPLICE_XF    192          // 2 ms crossfade at an underrun patch joint
#define AINR_FL_WINDOWS    16          // 16 x 0.25 s = 4 s of noise-floor history
#define AINR_FL_FRAMES     25          // frames per window (10 ms each)
#define AINR_SPEECH_RATIO 1.6          // how far above the floor counts as speech
#define AINR_FLOOR_DB_STEP 0.9         // dB of original audio left in per level step
#define AINR_SCALE        (1.0f / 65536.0f)   // int32 audio -> RNNoise's +/-32768 range
#define AINR_GU_RESETS    4            // restarts within the window that mean "give up"
#define AINR_GU_WINDOW_MS 10000        // the window they have to fall inside
#define AINR_GU_RETRY_MS  60000        // how long to pass audio through before retrying
#define AINR_GU_FADE      384          // 4 ms fade-in on the live audio, so no click

static struct {
	pthread_t thread;
	pthread_mutex_t lock;
	pthread_cond_t  cond;
	int   started;
	volatile int model_ready;
	volatile int failed;
	volatile int stop;

	// shared between audio thread and worker (protected by lock)
	float    in_ring[AINR_RING];
	float    out_ring[AINR_RING];
	uint64_t in_wr, in_rd, out_wr, out_rd;
	unsigned gen;            // bumped on every reset so the worker drops stale work

	// audio-thread only
	int      active;
	int64_t  last_ms;
	float    fir[AINR_TAPS];
	float    dec_hist[AINR_TAPS - 1];
	float    int_hist[AINR_TAPS - 1];
	int32_t  dry[AINR_DRY_DELAY];
	int      dry_pos;
	unsigned long underruns, blocks;
	int64_t  last_report_ms;
	double   e_dry, e_mix, wet_floor;   // loudness make-up tracking
	float    sp_gate;                   // 0 on noise alone, 1 on speech
	float    gain;
	double   in_env;                    // input power tracked for the pre-gain
	float    in_gain;
	int      res_left, xf_left;         // resume: live audio while the cleaning path fills, then a short crossfade
	int      patch_tail;                // last block ended in an underrun patch: fade back in
	int      primed;                    // the cleaned path has built its lead and can be drawn on
	double   fl_ring[AINR_FL_WINDOWS];  // per-window minima, for the noise floor
	int      fl_index;                  // which window is filling
	int      fl_count;                  // frames into the current window
	double   fl_win_min;                // minimum within the current window
	double   kdry_prev;                 // mix coefficient at the end of the previous block
	float    gain_prev;                 // make-up gain at the end of the previous block
	unsigned long resets;               // times the backlog had to be thrown away
	float    ghist[AINR_GHIST];         // pre-gain used for each recent block
	int      ghist_pos;

	// --- scheduling and throughput instrumentation -------------------------
	// Shared with the worker under lock. The point of these is to tell apart
	// the only two reasons the cleaned audio can arrive late: the network is
	// too slow for this processor (compute-bound), or the thread running it
	// is not being given the CPU (starved). Until build k the log reported
	// only the symptom, so the distinction had to be inferred, and it was
	// inferred wrong twice.
	// If the worker cannot sustain 100 frames/s, the pipeline used to throw
	// the backlog away and start again, about once a second. That restart
	// loop is what the fluttering sound was. Thrashing is worse than not
	// running at all, so after a few restarts in quick succession the
	// cleaning path steps aside and the original audio is passed through
	// untouched -- quietly, with one 4 ms fade instead of a click -- and it
	// tries again a minute later in case the load was momentary.
	int           giveup;               // passing audio through, not cleaning it
	int           giveup_fade;          // samples of fade-in left on the live audio
	int           gu_resets;            // restarts counted towards giving up
	int64_t       gu_since_ms;          // when that count started
	int64_t       gu_until_ms;          // when to try the cleaning path again
	unsigned long frames_done;          // frames the worker finished this window

	// How much the network is actually removing, measured on the same
	// samples: live96[] going in against the finished output going out.
	// Split by AINR's own speech flag, because the two numbers mean
	// different things -- in the gaps it is noise removed, during speech it
	// is whatever the make-up gain has put back, and the gap between them is
	// the signal-to-noise improvement the listener hears.
	double eff_in_sp, eff_out_sp;
	double eff_in_gp, eff_out_gp;
	unsigned long eff_n_sp, eff_n_gp;
	uint64_t      busy_ns;              // CPU time inside rnnoise this window
	int           aud_policy;           // the sound (DSP) thread's scheduling policy
	int           aud_prio;             // ...and its priority
	int           wrk_policy;           // what the worker actually ended up with
	int           wrk_prio;
	int           wrk_sched_errno;      // 0 if the priority request succeeded
} g = { .lock = PTHREAD_MUTEX_INITIALIZER, .cond = PTHREAD_COND_INITIALIZER };

static int64_t now_ms(void){
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

// ---------------------------------------------------- worker scheduling --
//
// THE BUG THIS FIXES.
//
// The AINR worker was created with
//
//     pthread_create(&g.thread, NULL, ainr_worker, NULL);
//
// i.e. default attributes: SCHED_OTHER, the ordinary time-sharing class.
// Meanwhile sbitx_sound.c puts the sound and loopback threads on SCHED_FIFO
// at sched_get_priority_max(SCHED_FIFO) -- priority 99, the highest
// realtime priority Linux offers. They run in preference to every ordinary
// thread in the process, always, with no time slicing between the classes,
// and the AINR worker was one of those ordinary threads.
//
// RNNoise needs 100 frames a second, every second, and it is the only part
// of this radio with a hard deadline and no priority to meet it with. The
// worker was measured managing about a third of that. It was not three times
// too slow; it was being handed about a third of the CPU it needed. That is
// also why enabling NEON changed the figures not at all -- the network was
// already fast enough, it just was not being allowed to run.
//
// The fix is to put the worker in the realtime class as well, at
// sched_get_priority_min(SCHED_FIFO) + 1 -- priority 2 of 99. That choice is
// deliberate:
//
//   * It is below ANY other realtime thread in this process, including the
//     sound threads at 99. Audio keeps winning every contest with the
//     worker.
//
//   * It is above every SCHED_OTHER thread, so ordinary work can no longer
//     hold it off, which is the whole point.
//
// This cannot run away with the machine. The worker blocks on a condition
// variable whenever fewer than 480 samples are waiting, so its duty cycle is
// bounded by the audio input rate however high its priority is; and the
// kernel's realtime throttle (sched_rt_runtime_us, 950000 of 1000000 by
// default) caps the whole realtime class regardless.
//
// The request can be refused with EPERM when the process has no rtprio
// allowance. That must not be fatal and must not be silent: it is recorded
// and printed in ainr.log, and install.sh now grants the allowance so a
// normal user login has it.
//
static void ainr_worker_setprio(void){
	struct sched_param sp;
	int pol = SCHED_OTHER;

	memset(&sp, 0, sizeof(sp));
	g.wrk_sched_errno = 0;

	{
		int lo = sched_get_priority_min(SCHED_FIFO);
		int hi = sched_get_priority_max(SCHED_FIFO);
		int want = lo + 1;
		if (want > hi) want = hi;
		sp.sched_priority = want;
		int rc = pthread_setschedparam(pthread_self(), SCHED_FIFO, &sp);
		if (rc != 0)
			g.wrk_sched_errno = rc;          // pthread_* returns the error, it does not set errno
	}

	// Record what actually took effect, not what was asked for.
	memset(&sp, 0, sizeof(sp));
	if (pthread_getschedparam(pthread_self(), &pol, &sp) == 0){
		g.wrk_policy = pol;
		g.wrk_prio = sp.sched_priority;
	} else {
		g.wrk_policy = -1;
		g.wrk_prio = -1;
	}
}

static const char *sched_name(int pol){
	switch (pol){
	case SCHED_FIFO:  return "FIFO";
	case SCHED_RR:    return "RR";
	case SCHED_OTHER: return "OTHER";
#ifdef SCHED_BATCH
	case SCHED_BATCH: return "BATCH";
#endif
#ifdef SCHED_IDLE
	case SCHED_IDLE:  return "IDLE";
#endif
	default:          return "?";
	}
}

// One place that writes to ~/sbitx/ainr.log. On this radio stdout goes to
// whichever terminal started sbitx, which is not a terminal anyone can read
// later over SSH, so anything worth knowing has to reach a file. Kept small:
// it starts over once it passes a quarter megabyte.
// The radio's own clock (ntputil.c, reached through sbitx.c), formatted as
// UTC, so this log agrees with the screen, with FT8 and with dsp.log rather
// than with whatever the operating system's clock happens to say. Declared
// weak so the offline test harnesses, which link ainr.c on its own, still
// build and fall back to the ordinary clock.
extern time_t dsp_log_now(void) __attribute__((weak));

static time_t ainr_now_utc(void){
	if (dsp_log_now)
		return dsp_log_now();
	return time(NULL);
}

static void ainr_log_line(const char *fmt, ...){
	const char *home = getenv("HOME");
	char path[256];
	struct stat st;
	va_list ap;

	snprintf(path, sizeof(path), "%s/sbitx/ainr.log", home ? home : "/home/pi");
	const char *mode = (stat(path, &st) == 0 && st.st_size > 262144) ? "w" : "a";
	FILE *f = fopen(path, mode);
	if (!f)
		return;

	time_t tt = ainr_now_utc();
	struct tm tmv;
	char when[32];
	gmtime_r(&tt, &tmv);
	strftime(when, sizeof(when), "%H:%M:%SZ", &tmv);
	fprintf(f, "%s  ", when);

	va_start(ap, fmt);
	vfprintf(f, fmt, ap);
	va_end(ap);

	fputc('\n', f);
	fclose(f);
}

static void weights_path(char *buf, size_t len){
	const char *env = getenv("AINR_WEIGHTS");
	if (env && *env){
		snprintf(buf, len, "%s", env);
		return;
	}
	const char *home = getenv("HOME");
	snprintf(buf, len, "%s/sbitx/data/rnnoise_weights.bin", home ? home : ".");
}

// ---------------------------------------------------------------- worker --

static void *ainr_worker(void *arg){
	(void)arg;
	char path[512];
	ainr_worker_setprio();
	weights_path(path, sizeof(path));

	RNNModel *model = rnnoise_model_from_filename(path);
	if (!model){
		printf("[AINR] cannot load RNNoise weights from %s -- AI noise reduction disabled\n", path);
		g.failed = 1;
		return NULL;
	}
	DenoiseState *st = rnnoise_create(model);
	if (!st){
		printf("[AINR] rnnoise_create failed -- AI noise reduction disabled\n");
		g.failed = 1;
		return NULL;
	}
	printf("[AINR] RNNoise model loaded from %s\n", path);
	g.model_ready = 1;

	float in[AINR_FRAME], out[AINR_FRAME];
	unsigned my_gen = 0;

	for (;;){
		unsigned gen_taken;
		pthread_mutex_lock(&g.lock);
		while (!g.stop && g.in_wr - g.in_rd < AINR_FRAME)
			pthread_cond_wait(&g.cond, &g.lock);
		if (g.stop){
			pthread_mutex_unlock(&g.lock);
			break;
		}
		for (int i = 0; i < AINR_FRAME; i++)
			in[i] = g.in_ring[(g.in_rd + i) & AINR_RING_MASK];
		g.in_rd += AINR_FRAME;
		gen_taken = g.gen;
		pthread_mutex_unlock(&g.lock);

		if (gen_taken != my_gen){
			// the audio side was reset: start RNNoise's memory fresh too
			rnnoise_init(st, model);
			my_gen = gen_taken;
		}

		struct timespec t0, t1;
		clock_gettime(CLOCK_MONOTONIC, &t0);
		rnnoise_process_frame(st, out, in);
		clock_gettime(CLOCK_MONOTONIC, &t1);

		pthread_mutex_lock(&g.lock);
		g.frames_done++;
		g.busy_ns += (uint64_t)(t1.tv_sec - t0.tv_sec) * 1000000000ull
		           + (uint64_t)(t1.tv_nsec - t0.tv_nsec);
		if (g.gen == gen_taken){
			// Every sample the worker produces is kept. Nothing is skipped to
			// "catch up" -- that was the feedback loop described in
			// ainr_process(), and it could not catch up by definition.
			for (int i = 0; i < AINR_FRAME; i++)
				g.out_ring[(g.out_wr++) & AINR_RING_MASK] = out[i];
		}
		pthread_mutex_unlock(&g.lock);
	}

	rnnoise_destroy(st);
	rnnoise_model_free(model);
	return NULL;
}

// ------------------------------------------------------------ audio side --

static void design_fir(void){
	// Blackman-windowed sinc, cutoff 11 kHz at 96 kHz: well above any audio the
	// speaker path carries, well below the 24 kHz Nyquist of the 48 kHz stage.
	const double fc = 11000.0 / 96000.0;
	double sum = 0;
	for (int i = 0; i < AINR_TAPS; i++){
		double m = i - AINR_FIR_GD;
		double s = (m == 0) ? 2.0 * fc : sin(2.0 * M_PI * fc * m) / (M_PI * m);
		double w = 0.42 - 0.5 * cos(2.0 * M_PI * i / (AINR_TAPS - 1))
		              + 0.08 * cos(4.0 * M_PI * i / (AINR_TAPS - 1));
		g.fir[i] = (float)(s * w);
		sum += s * w;
	}
	for (int i = 0; i < AINR_TAPS; i++)
		g.fir[i] = (float)(g.fir[i] / sum);
}

// Called from the audio thread only.
static void ainr_reset(void){
	pthread_mutex_lock(&g.lock);
	g.gen++;
	g.in_rd = g.in_wr = 0;
	memset(g.out_ring, 0, sizeof(float) * AINR_PRIME48);
	g.out_rd = 0;
	g.out_wr = AINR_PRIME48;
	pthread_mutex_unlock(&g.lock);

	memset(g.dec_hist, 0, sizeof(g.dec_hist));
	memset(g.int_hist, 0, sizeof(g.int_hist));
	memset(g.dry, 0, sizeof(g.dry));
	g.dry_pos = 0;
	g.e_dry = g.e_mix = 0;
	g.wet_floor = 0;
	g.sp_gate = 0;
	g.gain = 1.0f;
	g.in_env = 0;
	g.in_gain = 1.0f;
	for (int q = 0; q < AINR_GHIST; q++) g.ghist[q] = 1.0f;
	g.ghist_pos = 0;
	g.res_left = AINR_DRY_DELAY;     // the cleaned path needs this long to produce its first audio
	g.xf_left = 0;
	g.patch_tail = 0;
	g.primed = 0;
	g.kdry_prev = -1.0;
	g.gain_prev = 1.0f;
	for (int i = 0; i < AINR_FL_WINDOWS; i++)
		g.fl_ring[i] = 0.0;
	g.fl_index = 0;
	g.fl_count = 0;
	g.fl_win_min = 0.0;
}

int ainr_ready(void){
	return g.model_ready && g.active;
}

void ainr_process(int32_t *s, int n, int level){
	if (level <= 0){
		g.active = 0;
		return;
	}
	if (g.failed || n <= 0 || (n & 1) || n > AINR_MAX_BLOCK)
		return;

	if (!g.started){
		g.started = 1;
		design_fir();
		// We are on the sound (DSP) thread here, so this records the policy
		// that thread actually holds. It is reported in ainr.log: if it ever
		// shows FIFO, the worker must stay below it, which is why the worker
		// asks for the realtime floor. See ainr_worker_setprio().
		{
			struct sched_param sp;
			int pol = SCHED_OTHER;
			memset(&sp, 0, sizeof(sp));
			if (pthread_getschedparam(pthread_self(), &pol, &sp) == 0){
				g.aud_policy = pol;
				g.aud_prio = sp.sched_priority;
			} else {
				g.aud_policy = SCHED_OTHER;
				g.aud_prio = 0;
			}
		}
		pthread_create(&g.thread, NULL, ainr_worker, NULL);
	}
	if (!g.model_ready)
		return;                  // still loading: audio passes through

	int64_t now = now_ms();

	if (g.giveup){
		if (now < g.gu_until_ms){
			// Pass the audio through untouched. The first few milliseconds are
			// faded up, so the handover from cleaned to live audio -- which is
			// a jump in time, the two paths being differently delayed -- is a
			// short dip rather than a click.
			if (g.giveup_fade > 0){
				int f = g.giveup_fade < n ? g.giveup_fade : n;
				int base = AINR_GU_FADE - g.giveup_fade;
				for (int q = 0; q < f; q++)
					s[q] = (int32_t)((double)s[q] * (base + q + 1) / AINR_GU_FADE);
				g.giveup_fade -= f;
			}
			g.last_ms = now;
			return;
		}
		// The retry interval is up: try the cleaning path again. If the
		// machine is still too slow it will stand down again, which costs
		// one quiet second a minute rather than a permanent flutter.
		g.giveup = 0;
		g.active = 0;
		printf("[AINR] retrying the cleaning path\n");
	}

	if (!g.active || now - g.last_ms > 300){
		ainr_reset();            // just switched on, or audio paused (TX, other mode)
		g.active = 1;
	}
	g.last_ms = now;

	int half = n / 2;
	static int32_t live96[AINR_MAX_BLOCK];
	memcpy(live96, s, sizeof(int32_t) * n);
	static float xbuf[AINR_TAPS - 1 + AINR_MAX_BLOCK];
	static float x48[AINR_MAX_BLOCK / 2];
	static float w48[AINR_MAX_BLOCK / 2];
	static float ubuf[AINR_TAPS - 1 + AINR_MAX_BLOCK];
	static float wet96[AINR_MAX_BLOCK];
	static int32_t dry96[AINR_MAX_BLOCK];
	int i, k;

	// --- original audio, delayed to line up with the wet path -----------------
	for (i = 0; i < n; i++){
		dry96[i] = g.dry[g.dry_pos];
		g.dry[g.dry_pos] = s[i];
		if (++g.dry_pos >= AINR_DRY_DELAY)
			g.dry_pos = 0;
	}

	// --- decimate 96k -> 48k ------------------------------------------------
	memcpy(xbuf, g.dec_hist, sizeof(float) * (AINR_TAPS - 1));
	for (i = 0; i < n; i++)
		xbuf[AINR_TAPS - 1 + i] = (float)s[i] * AINR_SCALE;
	for (i = 0; i < half; i++){
		const float *p = &xbuf[2 * i];
		float acc = 0;
		for (k = 0; k < AINR_TAPS; k++)
			acc += g.fir[k] * p[AINR_TAPS - 1 - k];
		x48[i] = acc;
	}
	memcpy(g.dec_hist, &xbuf[n], sizeof(float) * (AINR_TAPS - 1));

	// --- steady input level for the network ---------------------------------
	{
		double pw = 0;
		for (i = 0; i < half; i++) pw += (double)x48[i] * x48[i];
		pw /= half;
		if (g.in_env == 0) g.in_env = pw;
		else if (pw > g.in_env) g.in_env += 0.3 * (pw - g.in_env);    // loud: follow quickly
		else g.in_env += 0.0015 * (pw - g.in_env);                    // quiet: about 7 s, so noise alone never raises the gain
		float want = AINR_TARGET_RMS / (float)sqrt(g.in_env + 1.0);
		if (want > AINR_IN_GAIN_MAX) want = AINR_IN_GAIN_MAX;
		if (want < 1.0f) want = 1.0f;
		float g0 = g.in_gain, g1;
		if (want < g0) g1 = g0 + 0.5f * (want - g0);       // too loud: come down quickly
		else           g1 = g0 + 0.02f * (want - g0);      // too quiet: rise slowly
		for (i = 0; i < half; i++)
			x48[i] *= g0 + (g1 - g0) * (float)(i + 1) / half;
		g.in_gain = g1;
		g.ghist[g.ghist_pos] = g1;
		g.ghist_pos = (g.ghist_pos + 1) % AINR_GHIST;
	}

	// --- hand to the worker, collect what it has finished -----------------------
	int missing = 0;
	pthread_mutex_lock(&g.lock);
	if (g.in_wr - g.in_rd + half > AINR_RING - AINR_FRAME){
		// worker is hopelessly behind (e.g. starved of CPU): drop the backlog
		pthread_mutex_unlock(&g.lock);
		g.resets++;

		// Count the restarts. Several in quick succession mean this processor
		// is not going to keep up, and restarting again only prolongs the
		// flutter, so stand down for a while and let the audio through clean.
		if (now - g.gu_since_ms > AINR_GU_WINDOW_MS){
			g.gu_since_ms = now;
			g.gu_resets = 0;
		}
		if (++g.gu_resets >= AINR_GU_RESETS){
			g.giveup = 1;
			g.giveup_fade = AINR_GU_FADE;
			g.gu_until_ms = now + AINR_GU_RETRY_MS;
			g.gu_resets = 0;
			printf("[AINR] cannot keep up - passing audio through for %d s\n",
				AINR_GU_RETRY_MS / 1000);
			ainr_log_line("AINR cannot keep up on this processor - audio passed "
			              "through untouched, retrying in %d s",
			              AINR_GU_RETRY_MS / 1000);
			g.active = 0;
			return;
		}
		ainr_reset();
		return;
	}
	for (i = 0; i < half; i++)
		g.in_ring[(g.in_wr++) & AINR_RING_MASK] = x48[i];
	// WAIT FOR THE PIPELINE TO BUILD A LEAD BEFORE DRAWING ON IT.
	//
	// What used to happen here was the single worst bug in this file. When the
	// output ring was short, the shortfall was added to g.discard, and the
	// worker then threw away exactly that much of its NEXT output "because it
	// arrived late". But the ring is short at the start by construction -- the
	// worker cannot have finished a frame it has not been given yet. So the
	// discard began accumulating immediately, the worker binned the very
	// output that would have filled the ring, the ring stayed empty, and the
	// next block was short again. It fed itself and never recovered.
	//
	// Modelled in ainrsim/sim.c: with that logic, 100% of blocks are late even
	// with a worker running at 400 frames/s, four times what is needed. CPU
	// speed was irrelevant -- the loop was discarding correct work rather than
	// failing to do it, which is why enabling NEON changed the figures not at
	// all.
	//
	// Now the ring is simply allowed to fill to one block plus one frame
	// before anything is taken from it. Until then the original audio is used,
	// which is what the crossfade below is for. Same model: 0.1% late, no
	// resets.
	uint64_t avail = g.out_wr - g.out_rd;
	if (!g.primed){
		if (avail >= (uint64_t)(half + AINR_FRAME))
			g.primed = 1;
	}
	int take = 0;
	if (g.primed)
		take = (avail >= (uint64_t)half) ? half : (int)avail;
	for (i = 0; i < take; i++)
		w48[i] = g.out_ring[(g.out_rd++) & AINR_RING_MASK];
	missing = half - take;
	for (i = take; i < half; i++)
		w48[i] = 0;
	pthread_cond_signal(&g.cond);
	pthread_mutex_unlock(&g.lock);

	g.blocks++;
	if (missing > 0){
		g.underruns++;
#ifdef AINR_DEBUG
		printf("[AINR] underrun: %d of %d samples missing\n", missing, half);
#endif
	}

	// --- interpolate 48k -> 96k ------------------------------------------------
	memcpy(ubuf, g.int_hist, sizeof(float) * (AINR_TAPS - 1));
	for (i = 0; i < half; i++){
		ubuf[AINR_TAPS - 1 + 2 * i]     = 2.0f * w48[i];
		ubuf[AINR_TAPS - 1 + 2 * i + 1] = 0.0f;
	}
	for (i = 0; i < n; i++){
		const float *p = &ubuf[i];
		float acc = 0;
		for (k = 0; k < AINR_TAPS; k++)
			acc += g.fir[k] * p[AINR_TAPS - 1 - k];
		wet96[i] = acc * 65536.0f;
	}
	memcpy(g.int_hist, &ubuf[n], sizeof(float) * (AINR_TAPS - 1));

	// Undo the pre-gain. The wet audio is about AINR_DRY_DELAY samples late, so
	// the gain that was applied to it is the one from that many samples ago.
	{
		int back = (AINR_DRY_DELAY + n / 2) / n;
		if (back >= AINR_GHIST) back = AINR_GHIST - 1;
		static float prev_inv = 1.0f;
		int idx = ((g.ghist_pos - 1 - back) % AINR_GHIST + AINR_GHIST) % AINR_GHIST;
		float inv = 1.0f / g.ghist[idx];
		for (i = 0; i < n; i++)
			wet96[i] *= prev_inv + (inv - prev_inv) * (float)(i + 1) / n;
		prev_inv = inv;
	}

	// The previous block ended inside an underrun patch, so it finished on
	// the original audio while this one starts on the cleaned audio. Fade
	// between them rather than letting the waveform jump at the boundary.
	if (g.patch_tail){
		int xf = (AINR_SPLICE_XF < n) ? AINR_SPLICE_XF : n;
		for (i = 0; i < xf; i++){
			double t = (double)(i + 1) / xf;
			wet96[i] = (float)((1.0 - t) * (double)dry96[i] + t * (double)wet96[i]);
		}
		g.patch_tail = 0;
	}

	// A stretch the worker did not deliver in time: use the original there.
	//
	// This used to be a hard splice. The two paths are time-aligned but
	// they are not the same waveform -- one has been noise-reduced -- so
	// cutting from one to the other mid-block is a step in the audio. One
	// step is a click; a block that is late every block is a click every
	// 10.7 ms, which is heard as a stuttering, mechanical voice. So the
	// joint is crossfaded, at both ends.
	if (missing > 0){
		int patch = 2 * missing;
		int from = n - patch;
		if (from < 0){ from = 0; patch = n; }
		int xf = (patch < AINR_SPLICE_XF) ? patch : AINR_SPLICE_XF;
		for (i = 0; i < patch; i++){
			int j = from + i;
			double t = (i < xf) ? (double)(i + 1) / xf : 1.0;
			wet96[j] = (float)((1.0 - t) * (double)wet96[j] + t * (double)dry96[j]);
		}
		g.patch_tail = 1;
	}

	// --- mix, then give back the loudness the noise reduction took away -------
	// The cleaned audio plus a little of the original, which keeps the sound
	// natural. The original is left in at -0.9 dB per level step, so level 10 is
	// 9 dB below it and level 20 is 18 dB below it. Speech stays at full level.
	double kdry = pow(10.0, -AINR_FLOOR_DB_STEP * level / 20.0);

	// On noise alone, lean back on the original audio.
	//
	// The network is trained on speech. Given nothing but band noise it
	// still produces an output, and that output shifts from block to
	// block - which is heard as a drone, worse on a noisy band than a
	// quiet one. The speech test below already exists for the make-up
	// gain; it is now used to decide how much of the cleaned audio to
	// use at all. With speech, the mix is as it was. Without, it
	// returns to the original and the drone has nothing to come from.
	// The gate is one block behind, which at this block size is about
	// ten milliseconds.
	double kdry_eff = kdry + (1.0 - kdry) * (1.0 - (double)g.sp_gate);

	// RAMP IT ACROSS THE BLOCK, do not step it.
	//
	// g.sp_gate moves by up to 30% of its remaining distance per block, so
	// kdry_eff can change substantially from one block to the next. Held
	// constant across a block and then changed at the boundary, that is a
	// step in the mixing coefficient every 1024 samples -- 10.7 ms, or
	// 94 Hz. It is only moving while the gate is moving, which is during
	// speech onsets and decays, so what it sounds like is the voice
	// stuttering. The pre-gain above is already ramped this way; the mix
	// was not.
	if (g.kdry_prev < 0.0)
		g.kdry_prev = kdry_eff;
	static int32_t mix96[AINR_MAX_BLOCK];
	double ed = 0, em = 0, ew = 0;
	for (i = 0; i < n; i++){
		double kd = g.kdry_prev + (kdry_eff - g.kdry_prev) * (double)(i + 1) / n;
		double v = (wet96[i] + kd * dry96[i]) / (1.0 + kd);
		mix96[i] = (int32_t)v;
		ed += (double)dry96[i] * dry96[i];
		em += v * v;
		ew += (double)wet96[i] * wet96[i];
	}
	g.kdry_prev = kdry_eff;
	ed /= n; em /= n; ew /= n;
	// IS SOMEBODY SPEAKING?
	//
	// The previous version of this snapped the floor down to the quietest
	// frame seen and then let it creep up by 0.05% per block for ever. Two
	// faults followed from that, and together they stopped AINR doing
	// anything useful on a real signal:
	//
	//   1. Continuous speech sets its own floor. The troughs between
	//      syllables ARE the quietest recent frames, so the floor lands
	//      halfway up the speech itself. Measured against that, speech
	//      shows a ratio of about 2 -- and the threshold was 4. On a
	//      broadcast station the detector reported no speech for a solid
	//      minute, every minute, and the gate never left zero.
	//   2. The unbounded 1.0005 creep meant that even where the ratio did
	//      clear 4, it would not stay cleared.
	//
	// So the floor is now the minimum over a four-second window, held in
	// sixteen quarter-second buckets. A syllable trough no longer drags it
	// down, because the bucket it lands in ages out. And the threshold is
	// 1.6, which continuous speech can actually reach.
	//
	// Verified by simulation over all three cases that matter -- continuous
	// speech, speech with pauses, and noise with no signal. Average gate:
	// 0.96, 0.72 and 0.00 respectively. The last of those is what stops the
	// drone on an empty band, so it still has to be zero.
	if (g.fl_count == 0 || ew < g.fl_win_min)
		g.fl_win_min = ew;
	if (++g.fl_count >= AINR_FL_FRAMES){
		g.fl_ring[g.fl_index] = g.fl_win_min;
		g.fl_index = (g.fl_index + 1) % AINR_FL_WINDOWS;
		g.fl_count = 0;
	}
	{
		double fl = 0.0;
		for (int i = 0; i < AINR_FL_WINDOWS; i++)
			if (g.fl_ring[i] > 0.0 && (fl == 0.0 || g.fl_ring[i] < fl))
				fl = g.fl_ring[i];
		if (fl <= 0.0)
			fl = ew;                 // first few seconds: nothing to compare against yet
		g.wet_floor = fl;            // kept for the diagnostic line
	}
	int speech = (ew > AINR_SPEECH_RATIO * g.wet_floor) && (ew > 1.0e10);

	// Opens quickly so the first syllable is not lost, closes slowly so
	// it does not chatter between words.
	{
		float want = speech ? 1.0f : 0.0f;
		float a = (want > g.sp_gate) ? 0.30f : 0.015f;
		g.sp_gate += a * (want - g.sp_gate);
	}

	if (speech){
		g.e_dry += 0.05 * (ed - g.e_dry);
		g.e_mix += 0.05 * (em - g.e_mix);
		if (g.e_mix > 1.0){
			float target = (float)sqrt(g.e_dry / g.e_mix);
			if (target < 1.0f) target = 1.0f;
			if (target > AINR_MAKEUP_MAX) target = AINR_MAKEUP_MAX;
			g.gain += 0.03f * (target - g.gain);      // slow, so it never pumps
		}
	}
	else
		g.gain += 0.0005f * (1.0f - g.gain);          // noise only: drift back down very slowly
	// Ramped across the block for the same reason as the mix above. This one
	// moves slowly (3% of the gap per block), so each step was small -- but
	// at up to +9.5 dB of make-up, small steps at 94 Hz are still audible.
	double eff_in = 0.0, eff_out = 0.0;
	for (i = 0; i < n; i++){
		double gg = (double)g.gain_prev
		          + ((double)g.gain - (double)g.gain_prev) * (double)(i + 1) / n;
		double v = (double)mix96[i] * gg;
		// gentle limiter above 60% of full scale so the extra gain cannot clip
		const double knee = 1.2e9, top = 2.0e9;
		double a = fabs(v);
		if (a > knee) a = knee + (top - knee) * tanh((a - knee) / (top - knee));
		double outv = v < 0 ? -a : a;
		// Right after switching on, or coming back from transmit, the cleaned path is
		// still empty. Play the live audio meanwhile instead of 40 ms of silence, then
		// fade over to the cleaned audio.
		if (g.res_left > 0){
			outv = live96[i];
			if (--g.res_left == 0) g.xf_left = AINR_XFADE;
		}
		else if (g.xf_left > 0){
			double t = 1.0 - (double)g.xf_left / AINR_XFADE;
			outv = live96[i] * (1.0 - t) + outv * t;
			g.xf_left--;
		}
		s[i] = (int32_t)outv;
		eff_in  += (double)live96[i] * (double)live96[i];
		eff_out += outv * outv;
	}
	g.gain_prev = g.gain;

	if (n > 0){
		double ri = sqrt(eff_in / n), ro = sqrt(eff_out / n);
		if (speech){ g.eff_in_sp += ri; g.eff_out_sp += ro; g.eff_n_sp++; }
		else       { g.eff_in_gp += ri; g.eff_out_gp += ro; g.eff_n_gp++; }
	}

	// Reported every 30 s whenever AINR is running, and reported even when
	// the count is zero. Whether this radio's processor can run the network
	// in real time is the first thing to know when the audio is wrong, and a
	// diagnostic that stays silent on success cannot answer it. 0 late and
	// 0 restarts means the CPU is keeping up and anything still audible is
	// in the code; anything else means it is not.
	if (g.last_report_ms == 0)
		g.last_report_ms = now;
	else if (now - g.last_report_ms > 30000){
		// Collect the worker's own figures. These are what say whether the
		// network is too slow for this processor or simply not getting the
		// CPU, which is the one question the earlier logs could not answer.
		unsigned long fr;
		uint64_t bns;
		pthread_mutex_lock(&g.lock);
		fr = g.frames_done;  g.frames_done = 0;
		bns = g.busy_ns;     g.busy_ns = 0;
		pthread_mutex_unlock(&g.lock);

		double win_s = (double)(now - g.last_report_ms) / 1000.0;
		double fps = win_s > 0 ? (double)fr / win_s : 0.0;
		double ms_per_frame = fr ? (double)bns / (double)fr / 1.0e6 : 0.0;
		// RNNoise consumes 480 samples at 48 kHz per frame = exactly 10 ms of
		// audio, so 100 frames/s is the requirement and the per-frame cost in
		// milliseconds is also the percentage of one core the network needs.
		double need_pct = ms_per_frame * 10.0;
		double got_pct  = win_s > 0 ? (double)bns / (win_s * 1.0e9) * 100.0 : 0.0;

		printf("[AINR] %lu of %lu blocks late, %lu restarts, in the last 30s\n",
			g.underruns, g.blocks, g.resets);
		printf("[AINR] worker %.1f fr/s (needs 100.0), %.2f ms/frame -> needs %.0f%% of a core, got %.0f%%\n",
			fps, ms_per_frame, need_pct, got_pct);
		printf("[AINR] sched: sound %s/%d, worker %s/%d%s\n",
			sched_name(g.aud_policy), g.aud_prio,
			sched_name(g.wrk_policy), g.wrk_prio,
			g.wrk_sched_errno ? " (REALTIME REQUEST REFUSED)" : "");

		ainr_log_line("level %2d   %lu of %lu blocks late   %lu restarts",
			level, g.underruns, g.blocks, g.resets);
		ainr_log_line("          worker %.1f fr/s (needs 100.0)   %.2f ms/frame"
		              "   needs %.0f%% of a core, got %.0f%%",
			fps, ms_per_frame, need_pct, got_pct);
		ainr_log_line("          sched  sound %s/%d   worker %s/%d%s",
			sched_name(g.aud_policy), g.aud_prio,
			sched_name(g.wrk_policy), g.wrk_prio,
			g.wrk_sched_errno ? "   REALTIME REQUEST REFUSED" : "");

		{
			double sp_db = (g.eff_n_sp && g.eff_out_sp > 0.0)
				? 20.0 * log10(g.eff_in_sp / g.eff_out_sp) : 0.0;
			double gp_db = (g.eff_n_gp && g.eff_out_gp > 0.0)
				? 20.0 * log10(g.eff_in_gp / g.eff_out_gp) : 0.0;
			ainr_log_line("          removed %+.1f dB in the gaps"
			              "   %+.1f dB during speech"
			              "   -> %+.1f dB SNR gain   (%lu gap / %lu speech blocks)",
				gp_db, sp_db, gp_db - sp_db, g.eff_n_gp, g.eff_n_sp);
		}
		g.eff_in_sp = g.eff_out_sp = g.eff_in_gp = g.eff_out_gp = 0.0;
		g.eff_n_sp = g.eff_n_gp = 0;

		g.underruns = 0;
		g.blocks = 0;
		g.resets = 0;
		g.last_report_ms = now;
	}
}
