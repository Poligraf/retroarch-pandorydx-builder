/* Feeds a merged RetroArch config (stdin: "pad id key joykey" lines, made by pandorydx_binds_test.sh) through the real
 * pdxkbd driver: every cabinet key must give exactly its own RetroPad button, nothing else (the reported bug: Start also
 * gave A, button 4 = D gave Select, because the stock menu's USB-pad numbers won over the driver's). Also checks the
 * hotkey modifier (Start) and the quit button (Down) on the joystick. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdbool.h>
#include <libretro.h>
#include "input/input_driver.h"
retro_keybind_set input_config_binds[MAX_USERS];
static bool down[RETROK_LAST];
bool udev_input_pandorydx_key(unsigned k) { return k < RETROK_LAST && down[k]; }
bool input_autoconfigure_connect(const char*a,const char*b,const char*c,const char*d,unsigned port,unsigned f,unsigned g){ return true; }
void input_autoconfigure_disconnect(unsigned port,const char*b){}
void RARCH_LOG(const char*f,...){}
extern input_device_driver_t pandorydx_joypad;
static unsigned keycode(const char *n){
  static const struct { const char *n; unsigned k; } t[] = {{"up",RETROK_UP},{"down",RETROK_DOWN},{"left",RETROK_LEFT},
    {"right",RETROK_RIGHT},{"pageup",RETROK_PAGEUP},{"pagedown",RETROK_PAGEDOWN},{"home",RETROK_HOME},{"end",RETROK_END}};
  unsigned i;
  if (!strcmp(n,"nul")) return RETROK_UNKNOWN;
  if (strlen(n)==1 && n[0]>='a' && n[0]<='z') return RETROK_a + (n[0]-'a');
  if (!strncmp(n,"num",3) && strlen(n)==4) return RETROK_0 + (n[3]-'0');
  for (i=0;i<sizeof t/sizeof t[0];i++) if(!strcmp(n,t[i].n)) return t[i].k;
  fprintf(stderr,"unknown key %s\n",n); exit(2);
}
static uint64_t joykey(const char *v){
  if (!strcmp(v,"nul")) return NO_BTN;
  if (v[0]=='h') return HAT_MAP(0, HAT_UP_MASK);   /* a hat: never a button of this driver */
  return strtoul(v,NULL,10);
}
int main(int argc, char **argv){
  int fail=0; unsigned pad,id,q; char k[32],j[32]; unsigned p,i;
  int hot_btn = argc>1 ? atoi(argv[1]) : -1, exit_btn = argc>2 ? atoi(argv[2]) : -1;
  struct retro_keybind b[2][16], ab[16]; rarch_joypad_info_t ji;
  memset(input_config_binds,0,sizeof input_config_binds);
  for(pad=0;pad<2;pad++) for(id=0;id<16;id++){ input_config_binds[pad][id].key=RETROK_UNKNOWN; b[pad][id].joykey=NO_BTN; }
  for(id=0;id<16;id++) ab[id].joykey=id;   /* autoconfig/pdxkbd profile: button n = RetroPad id n */
  while (scanf("%u %u %31s %31s",&p,&i,k,j)==4){ if(p<2&&i<16){ input_config_binds[p][i].key=keycode(k); b[p][i].joykey=joykey(j);} }
  pandorydx_joypad.init(NULL);
  for(pad=0;pad<2;pad++) for(id=0;id<16;id++){
    unsigned key=input_config_binds[pad][id].key;
    if(key==RETROK_UNKNOWN) continue;
    memset(down,0,sizeof down); down[key]=1; pandorydx_joypad.poll();
    for(q=0;q<2;q++){
      memset(&ji,0,sizeof ji); ji.joy_idx=q; ji.auto_binds=ab;
      int16_t st=pandorydx_joypad.state(&ji,b[q],q), want=(q==pad)?(int16_t)(1<<id):0;
      if(st!=want){printf("FAIL player %u key for RetroPad %u: player %u got buttons %04x, want %04x\n",pad+1,id,q+1,(unsigned)(uint16_t)st,(unsigned)(uint16_t)want);fail=1;}
    }
    if(hot_btn>=0 && (pandorydx_joypad.button(0,hot_btn)!=0) != (pad==0 && id==RETRO_DEVICE_ID_JOYPAD_START)){printf("FAIL hotkey button %d with player %u RetroPad %u\n",hot_btn,pad+1,id);fail=1;}
    if(exit_btn>=0 && (pandorydx_joypad.button(0,exit_btn)!=0) != (pad==0 && id==RETRO_DEVICE_ID_JOYPAD_DOWN)){printf("FAIL quit button %d with player %u RetroPad %u\n",exit_btn,pad+1,id);fail=1;}
  }
  pandorydx_joypad.destroy();
  puts(fail?"SOME-FAILED":"ALL-PASS"); return fail;
}
