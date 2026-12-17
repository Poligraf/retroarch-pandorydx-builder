#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdbool.h>
#include <libretro.h>
#include "input/input_driver.h"
retro_keybind_set input_config_binds[MAX_USERS];
static bool down[512];
static int connects[4], disconnects[4];
bool udev_input_pandorydx_key(unsigned k) { return k < 512 && down[k]; }
bool input_autoconfigure_connect(const char*a,const char*b,const char*c,const char*d,unsigned port,unsigned f,unsigned g){ if(port<4)connects[port]++; return true;}
void input_autoconfigure_disconnect(unsigned port,const char*b){ if(port<4)disconnects[port]++; }
void RARCH_LOG(const char*f,...){}
extern input_device_driver_t pandorydx_joypad;
struct L { unsigned id; unsigned key; const char*n; };
int main(void){
  int fail=0; unsigned i,j,pad,q;
  struct L P1[] = { /* the user's earlier RetroArch layout */
    {RETRO_DEVICE_ID_JOYPAD_B,RETROK_a,"a->B"},{RETRO_DEVICE_ID_JOYPAD_Y,RETROK_b,"b->Y"},{RETRO_DEVICE_ID_JOYPAD_X,RETROK_c,"c->X"},
    {RETRO_DEVICE_ID_JOYPAD_A,RETROK_d,"d->A"},{RETRO_DEVICE_ID_JOYPAD_L,RETROK_e,"e->L"},{RETRO_DEVICE_ID_JOYPAD_R,RETROK_f,"f->R"},
    {RETRO_DEVICE_ID_JOYPAD_START,RETROK_1,"1->Start"},{RETRO_DEVICE_ID_JOYPAD_UP,RETROK_UP,"Up"},{RETRO_DEVICE_ID_JOYPAD_DOWN,RETROK_DOWN,"Down"},
    {RETRO_DEVICE_ID_JOYPAD_LEFT,RETROK_LEFT,"Left"},{RETRO_DEVICE_ID_JOYPAD_RIGHT,RETROK_RIGHT,"Right"}};
  struct L P2[] = { /* cabinet player 2: PageUp/PageDown/Home/End, K L M N O P, 2 */
    {RETRO_DEVICE_ID_JOYPAD_B,RETROK_k,"k->B"},{RETRO_DEVICE_ID_JOYPAD_Y,RETROK_l,"l->Y"},{RETRO_DEVICE_ID_JOYPAD_X,RETROK_m,"m->X"},
    {RETRO_DEVICE_ID_JOYPAD_A,RETROK_n,"n->A"},{RETRO_DEVICE_ID_JOYPAD_L,RETROK_o,"o->L"},{RETRO_DEVICE_ID_JOYPAD_R,RETROK_p,"p->R"},
    {RETRO_DEVICE_ID_JOYPAD_START,RETROK_2,"2->Start"},{RETRO_DEVICE_ID_JOYPAD_UP,RETROK_PAGEUP,"PgUp"},{RETRO_DEVICE_ID_JOYPAD_DOWN,RETROK_PAGEDOWN,"PgDn"},
    {RETRO_DEVICE_ID_JOYPAD_LEFT,RETROK_HOME,"Home"},{RETRO_DEVICE_ID_JOYPAD_RIGHT,RETROK_END,"End"}};
  struct L *LAY[2]={P1,P2}; unsigned n=sizeof(P1)/sizeof(P1[0]);
  memset(input_config_binds,0,sizeof input_config_binds);
  for(pad=0;pad<2;pad++){ for(i=0;i<16;i++) input_config_binds[pad][i].key=RETROK_UNKNOWN;
    for(i=0;i<n;i++) input_config_binds[pad][LAY[pad][i].id].key=LAY[pad][i].key; }
  pandorydx_joypad.init(NULL);
  if(!pandorydx_joypad.query_pad(0)||!pandorydx_joypad.query_pad(1)||pandorydx_joypad.query_pad(2)){puts("FAIL query_pad");fail=1;}
  if(connects[0]!=1||connects[1]!=1||connects[2]){puts("FAIL autoconfig connect per pad");fail=1;}
  if(!pandorydx_joypad.name(0)||!pandorydx_joypad.name(1)||pandorydx_joypad.name(2)){puts("FAIL names");fail=1;}
  for(pad=0;pad<2;pad++) for(i=0;i<n;i++){
    memset(down,0,sizeof down); down[LAY[pad][i].key]=1; pandorydx_joypad.poll();
    for(q=0;q<3;q++) for(j=0;j<16;j++){
      int want=(q==pad && j==LAY[pad][i].id); int got=pandorydx_joypad.button(q,j)!=0;
      if(want!=got){printf("FAIL pad%u %s: pad %u button %u want %d got %d\n",pad,LAY[pad][i].n,q,j,want,got);fail=1;} }
    struct retro_keybind b[16], ab[16]; rarch_joypad_info_t ji;
    for(q=0;q<3;q++){
      memset(b,0,sizeof b); memset(ab,0,sizeof ab); memset(&ji,0,sizeof ji);
      for(j=0;j<16;j++){b[j].joykey=NO_BTN; ab[j].joykey=j;}
      ji.joy_idx=q; ji.auto_binds=ab;
      int16_t st=pandorydx_joypad.state(&ji,b,q);
      int16_t want=(q==pad)?(1<<LAY[pad][i].id):0;
      if(st!=want){printf("FAIL pad%u %s: state(joy_idx %u) %x want %x\n",pad,LAY[pad][i].n,q,st,want);fail=1;} }
  }
  /* both players press at once */
  memset(down,0,sizeof down); down[RETROK_1]=1; down[RETROK_2]=1; down[RETROK_a]=1; down[RETROK_n]=1; pandorydx_joypad.poll();
  if(!pandorydx_joypad.button(0,RETRO_DEVICE_ID_JOYPAD_START)||!pandorydx_joypad.button(1,RETRO_DEVICE_ID_JOYPAD_START)||
     !pandorydx_joypad.button(0,RETRO_DEVICE_ID_JOYPAD_B)||!pandorydx_joypad.button(1,RETRO_DEVICE_ID_JOYPAD_A)){puts("FAIL both players");fail=1;}
  memset(down,0,sizeof down); pandorydx_joypad.poll();
  for(q=0;q<2;q++)for(j=0;j<16;j++) if(pandorydx_joypad.button(q,j)){puts("FAIL idle");fail=1;}
  pandorydx_joypad.destroy();
  if(disconnects[0]!=1||disconnects[1]!=1||pandorydx_joypad.query_pad(0)){puts("FAIL destroy");fail=1;}
  puts(fail?"SOME-FAILED":"ALL-PASS"); return fail;
}
