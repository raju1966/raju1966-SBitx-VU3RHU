// RADE loopback check through the radio's own wrapper (libradex.so):
// speech -> radex_tx -> modem -> radex_rx -> speech, for V1 and V2.
// Prints how much of the signal was in sync and how much of real time
// each direction took on this Pi.   rade_loopback <libradex.so> <16k mono wav>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <dlfcn.h>
#include <time.h>
static double now(){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec*1e-9;}
int main(int c,char**v){
 void*L=dlopen(v[1],RTLD_NOW|RTLD_LOCAL); if(!L){printf("dlopen: %s\n",dlerror());return 1;}
 void*(*op)(int)=dlsym(L,"radex_open"); void(*cl)(void*)=dlsym(L,"radex_close");
 int(*nin)(void*)=dlsym(L,"radex_nin"); int(*rx)(void*,const short*,int,short*)=dlsym(L,"radex_rx");
 int(*sy)(void*)=dlsym(L,"radex_sync"); float(*snr)(void*)=dlsym(L,"radex_snr");
 int(*tx)(void*,const short*,short*)=dlsym(L,"radex_tx"); float(*fo)(void*)=dlsym(L,"radex_foff");
 FILE*f=fopen(v[2],"rb"); fseek(f,0,2); long n=(ftell(f)-44)/2; fseek(f,44,0); short*in=malloc(n*2); if(fread(in,2,n,f)!=(size_t)n){printf("short wav\n");return 1;} fclose(f);
 for(int v2=0;v2<2;v2++){
  void*h=op(v2); if(!h){printf("open v%d failed\n",v2+1);return 1;}
  int reps=2; long N=n*reps; short*mod=malloc(sizeof(short)*(N)); long m=0; short o[4096];
  double t0=now();
  for(int r=0;r<reps;r++) for(long i=0;i+160<=n;i+=160){int k=tx(h,in+i,o); memcpy(mod+m,o,k*2); m+=k;}
  double t1=now();
  // modem at 8k: add 0.5 s silence then mod
  short*sp=malloc(sizeof(short)*N*2+100000); long sn=0; long p=0; int syncf=0,fr=0; short buf[16*160];
  void*hr=op(v2);
  while(p+nin(hr)<=m){int k=nin(hr); int s=rx(hr,mod+p,k,buf); p+=k; fr++; if(sy(hr))syncf++; memcpy(sp+sn,buf,s*2); sn+=s;}
  double t2=now();
  double ei=0,eo=0; for(long i=0;i<n;i++)ei+=(double)in[i]*in[i]; for(long i=0;i<sn;i++)eo+=(double)sp[i]*sp[i];
  double sec=(double)n*reps/16000;
  printf("RADE V%d: modem %ld samples, rx frames %d in sync %d (%.0f%%), speech out %.1f s of %.1f s, rms in %.0f out %.0f, snr %.1f dB, foff %.1f Hz, tx %.0f%% rx %.0f%% of real time\n",
   v2+1,m,fr,syncf,100.0*syncf/fr,sn/16000.0,sec,sqrt(ei/n),sqrt(eo/(sn?sn:1)),snr(hr),fo(hr),100*(t1-t0)/sec,100*(t2-t1)/sec);
    cl(h);cl(hr);
 }
 return 0;}
