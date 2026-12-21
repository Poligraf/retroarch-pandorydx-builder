/* minimal libretro runner: runner core.so game.zip system_dir frames out.ppm */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <dlfcn.h>
#include <stdarg.h>
struct info { const char *lib, *ver, *ext; int need_full, block; };
struct game { const char *path; const void *data; size_t size; const char *meta; };
static int fmt = 0; static unsigned W,H; static uint8_t *last; static size_t pitchl; static const char *sysdir, *savedir="/tmp";
static void logcb(int lvl, const char *f, ...) { va_list a; va_start(a,f); fprintf(stderr,"[core %d] ",lvl); vfprintf(stderr,f,a); va_end(a); }
struct var { const char *key, *value; };
static char *optlookup(const char *k){ static char buf[256]; const char *p=getenv("OPTS"); if(!p) return NULL; FILE*f=fopen(p,"r"); if(!f) return NULL; char line[512]; size_t n=strlen(k);
  while(fgets(line,sizeof line,f)){ if(!strncmp(line,k,n) && !strncmp(line+n," = \"",4)){ char*q=line+n+4; char*e=strrchr(q,'"'); if(e){*e=0; strncpy(buf,q,255); fclose(f); return buf;} } } fclose(f); return NULL; }
static int env(unsigned cmd, void *d) {
  switch (cmd & 0xffff) {
  case 3: *(int*)d = 1; return 1;           /* CAN_DUPE */
  case 9: *(const char**)d = sysdir; return 1;
  case 10: fmt = *(int*)d; fprintf(stderr,"pixel format %d\n",fmt); return 1;
  case 15: { struct var *v = d; fprintf(stderr,"GET_VARIABLE %s\n", v->key); v->value = optlookup(v->key); if(v->value) fprintf(stderr,"  -> %s\n",v->value); return v->value?1:0; }
  case 16: case 17: *(int*)d = 0; return cmd==17?1:0;
  case 27: *(void**)d = (void*)logcb; return 1;
  case 31: *(const char**)d = savedir; return 1;
  case 32: return 0;
  default: return 0; }
}
static void video(const void *d, unsigned w, unsigned h, size_t p) { if (!d) return; W=w;H=h;pitchl=p; last=realloc(last,p*h); memcpy(last,d,p*h); }
static void audio1(int16_t l,int16_t r){} static size_t audio(const int16_t *d,size_t n){return n;}
static void poll(void){} static int16_t inp(unsigned a,unsigned b,unsigned c,unsigned d){return 0;}
int main(int argc,char**argv){
  void *h = dlopen(argv[1], RTLD_NOW); if(!h){fprintf(stderr,"dlopen: %s\n",dlerror());return 2;}
#define S(n) void *n##_ = dlsym(h,"retro_" #n); if(!n##_){fprintf(stderr,"no retro_" #n "\n");return 2;}
  S(set_environment) S(set_video_refresh) S(set_audio_sample) S(set_audio_sample_batch) S(set_input_poll) S(set_input_state) S(init) S(load_game) S(run) S(get_system_info)
  sysdir = argv[3]; int frames = atoi(argv[4]);
  ((void(*)(void*))set_environment_)(env); ((void(*)(void*))set_video_refresh_)(video); ((void(*)(void*))set_audio_sample_)(audio1);
  ((void(*)(void*))set_audio_sample_batch_)(audio); ((void(*)(void*))set_input_poll_)(poll); ((void(*)(void*))set_input_state_)(inp);
  ((void(*)(void))init_)();
  struct info si; ((void(*)(void*))get_system_info_)(&si); fprintf(stderr,"core: %s %s\n",si.lib,si.ver);
  struct game g = { argv[2], NULL, 0, NULL };
  if(!((int(*)(void*))load_game_)(&g)){ fprintf(stderr,"LOAD FAILED\n"); return 1; }
  for(int i=0;i<frames;i++){ ((void(*)(void))run_)(); if(i%100==0) fprintf(stderr,"frame %d\n",i);
    if (argc>6 && last && (i % atoi(argv[6]) == 0)) { char fn[512]; snprintf(fn,sizeof fn,"%s.%04d.ppm",argv[5],i); FILE*f=fopen(fn,"wb"); fprintf(f,"P6\n%u %u\n255\n",W,H);
      for(unsigned y=0;y<H;y++)for(unsigned x=0;x<W;x++){ uint8_t r,gg,b; if(fmt==2){uint16_t p=((uint16_t*)(last+y*pitchl))[x]; r=((p>>11)&31)*255/31;gg=((p>>5)&63)*255/63;b=(p&31)*255/31;} else {uint32_t p=((uint32_t*)(last+y*pitchl))[x]; r=p>>16;gg=p>>8;b=p;} fputc(r,f);fputc(gg,f);fputc(b,f);} fclose(f);} }
  return 0; }
