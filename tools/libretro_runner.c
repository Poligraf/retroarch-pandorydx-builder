/* Minimal libretro runner for ARM cores (run it with qemu-arm-static and the device's libraries on a PC).
 *   runner core.so game.zip system_dir frames out_prefix dump_every
 * env: PRESS="frame,len,mask;..." holds retropad buttons (bit = id: 2 Select/coin, 3 Start) for player 1 at those frames.
 * env: OPTS=<retroarch core options file> (answers GET_VARIABLE), SAVEDIR=<folder>, HOLD0/HOLD1=<retropad bitmask held>.
 * Writes <out_prefix>.<frame>.ppm every dump_every frames. Reads only what it is given; writes only the PPM files and the core's own saves. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <dlfcn.h>
#include <stdarg.h>
struct info { const char *lib, *ver, *ext; int need_full, block; };
struct game { const char *path; const void *data; size_t size; const char *meta; };
struct var { const char *key, *value; };
static int fmt = 0; static unsigned W,H; static uint8_t *last; static size_t pitchl; static const char *sysdir, *savedir="/tmp";
static unsigned hold0, hold1, curframe; static int np; static unsigned pr[64][3];
static unsigned pressmask(void){ unsigned m=0; for(int i=0;i<np;i++) if(curframe>=pr[i][0] && curframe<pr[i][0]+pr[i][1]) m|=pr[i][2]; return m; }
static void logcb(int lvl, const char *f, ...) { va_list a; va_start(a,f); fprintf(stderr,"[core %d] ",lvl); vfprintf(stderr,f,a); va_end(a); }
static char *optlookup(const char *k){ static char buf[256]; const char *p=getenv("OPTS"); if(!p) return NULL; FILE*f=fopen(p,"r"); if(!f) return NULL; char line[512]; size_t n=strlen(k);
  while(fgets(line,sizeof line,f)){ if(!strncmp(line,k,n) && !strncmp(line+n," = \"",4)){ char*q=line+n+4; char*e=strrchr(q,'"'); if(e){*e=0; strncpy(buf,q,255); fclose(f); return buf;} } } fclose(f); return NULL; }
static int env(unsigned cmd, void *d) {
  switch (cmd & 0xffff) {
  case 3: *(int*)d = 1; return 1;
  case 9: *(const char**)d = sysdir; return 1;
  case 10: fmt = *(int*)d; return 1;
  case 15: { struct var *v = d; v->value = optlookup(v->key); fprintf(stderr,"option %s = %s\n", v->key, v->value?v->value:"(default)"); return v->value?1:0; }
  case 16: if(getenv("SHOWVARS")){ for(struct var *v=d; v->key; v++) printf("VAR %s | %s\n", v->key, v->value); } *(int*)d = 0; return 1;
  case 17: *(int*)d = 0; return cmd==17?1:0;
  case 27: *(void**)d = (void*)logcb; return 1;
  case 31: *(const char**)d = savedir; return 1;
  default: return 0; }
}
static void video(const void *d, unsigned w, unsigned h, size_t p) { if (!d) return; W=w;H=h;pitchl=p; last=realloc(last,p*h); memcpy(last,d,p*h); }
static void audio1(int16_t l,int16_t r){} static size_t audio(const int16_t *d,size_t n){return n;} static void poll(void){}
static int16_t inp(unsigned port,unsigned dev,unsigned idx,unsigned id){ if(dev!=1) return 0; unsigned m = (port==0?hold0:hold1) | (port==0?pressmask():0); if(id==256) return m&0xffff; return (m>>id)&1; }
static void dump(const char *pre,int i){ char fn[512]; snprintf(fn,sizeof fn,"%s.%04d.ppm",pre,i); FILE*f=fopen(fn,"wb"); if(!f) return; fprintf(f,"P6\n%u %u\n255\n",W,H);
  for(unsigned y=0;y<H;y++)for(unsigned x=0;x<W;x++){ uint8_t r,g,b; if(fmt==2){uint16_t p=((uint16_t*)(last+y*pitchl))[x]; r=((p>>11)&31)*255/31;g=((p>>5)&63)*255/63;b=(p&31)*255/31;} else {uint32_t p=((uint32_t*)(last+y*pitchl))[x]; r=p>>16;g=p>>8;b=p;} fputc(r,f);fputc(g,f);fputc(b,f);} fclose(f); }
int main(int argc,char**argv){
  if(argc<5){fprintf(stderr,"usage: runner core.so game system_dir frames [out_prefix dump_every]\n");return 2;}
  void *h = dlopen(argv[1], RTLD_NOW); if(!h){fprintf(stderr,"dlopen: %s\n",dlerror());return 2;}
#define S(n) void *n##_ = dlsym(h,"retro_" #n); if(!n##_){fprintf(stderr,"no retro_" #n "\n");return 2;}
  S(set_environment) S(set_video_refresh) S(set_audio_sample) S(set_audio_sample_batch) S(set_input_poll) S(set_input_state) S(init) S(load_game) S(run) S(get_system_info)
  sysdir = argv[3]; if(getenv("SAVEDIR")) savedir=getenv("SAVEDIR"); if(getenv("HOLD0")) hold0=strtoul(getenv("HOLD0"),0,0); if(getenv("HOLD1")) hold1=strtoul(getenv("HOLD1"),0,0);
  int frames = atoi(argv[4]);
  if(getenv("PRESS")){ char *t=strdup(getenv("PRESS")); for(char*q=strtok(t,";");q&&np<64;q=strtok(NULL,";")){ unsigned a,b,c; if(sscanf(q,"%u,%u,%u",&a,&b,&c)==3){pr[np][0]=a;pr[np][1]=b;pr[np][2]=c;np++;} } }
  ((void(*)(void*))set_environment_)(env); ((void(*)(void*))set_video_refresh_)(video); ((void(*)(void*))set_audio_sample_)(audio1);
  ((void(*)(void*))set_audio_sample_batch_)(audio); ((void(*)(void*))set_input_poll_)(poll); ((void(*)(void*))set_input_state_)(inp);
  ((void(*)(void))init_)();
  struct info si; ((void(*)(void*))get_system_info_)(&si); fprintf(stderr,"core: %s %s\n",si.lib,si.ver);
  struct game g = { argv[2], NULL, 0, NULL };
  if(!((int(*)(void*))load_game_)(&g)){ fprintf(stderr,"LOAD FAILED\n"); return 1; }
  for(int i=0;i<frames;i++){ curframe=i; ((void(*)(void))run_)(); if(argc>6 && last && i%atoi(argv[6])==0) dump(argv[5],i); }
  void *u=dlsym(h,"retro_unload_game"); if(u) ((void(*)(void))u)();
  return 0; }
