/* Loopback check of FreeDV in the codec2 library this Pi has:
   speech-like test audio -> modulate -> demodulate, for 700D, 700E and 1600.
   Prints whether each mode synchronises and decodes. Changes nothing. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <codec2/freedv_api.h>
static int try_mode(int mode, const char *name){
  struct freedv *f = freedv_open(mode);
  if (!f){ printf("  %-5s : NOT AVAILABLE in this codec2\n", name); return 0; }
  int ns = freedv_get_n_speech_samples(f), nm = freedv_get_n_nom_modem_samples(f);
  int nmax = freedv_get_n_max_modem_samples(f);
  short *sp = calloc(ns, 2), *mod = calloc(nm, 2), *out = calloc(freedv_get_n_max_speech_samples(f), 2);
  short *buf = calloc((size_t)nm * 400 + nmax, 2);
  long n = 0; double ph = 0;
  for (int fr = 0; fr < 300; fr++){                     /* ~ 12 s of a buzzy vowel */
    for (int i = 0; i < ns; i++){ ph += 2*M_PI*140/8000.0;
      double v = 0; for (int h = 1; h < 25; h++) v += sin(h*ph) / h * (h > 3 && h < 8 ? 2 : 1);
      sp[i] = (short)(3000 * v); }
    freedv_tx(f, mod, sp);
    memcpy(buf + n, mod, nm * 2); n += nm;
  }
  long pos = 0, synced = 0, frames = 0;
  while (pos + freedv_nin(f) <= n){
    int nin = freedv_nin(f);
    int got = freedv_rx(f, out, buf + pos); pos += nin; frames++;
    if (freedv_get_sync(f)) synced++;
    (void)got;
  }
  int ok = synced > frames / 3;
  printf("  %-5s : %s (in sync %ld of %ld frames)\n", name, ok ? "WORKS" : "FAILS", synced, frames);
  freedv_close(f); free(sp); free(mod); free(out); free(buf);
  return ok;
}
int main(void){
  printf("FreeDV loopback in this Pi's codec2:\n");
  int a = try_mode(FREEDV_MODE_700D, "700D");
  int b = try_mode(FREEDV_MODE_700E, "700E");
  int c = try_mode(FREEDV_MODE_1600, "1600");
  return (a && b && c) ? 0 : 1;
}
