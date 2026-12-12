/* SPDX-License-Identifier: Zlib */
#include "cave-runtime.h"
#include "game.h"
#include "input.h"
#include "object.h"
#include "player.h"
#include <SDL.h>
#include <signal.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
bool zcore_cave_demo;
static unsigned limit,frames;
static int saved_map,saved_x,saved_y,saved_hp;
static volatile sig_atomic_t stopped;
static void stop(int n){(void)n;stopped=1;}
static void stats(){if(frames)printf("CAVE: %u gameplay frames; map=%d player=%d,%d health=%d\n",frames,saved_map,saved_x,saved_y,saved_hp);}
void ZCore_CaveArgs(int *argc,char **argv){
 for(int i=1;i<*argc;i++) {
  if(!strcmp(argv[i],"--demo")){zcore_cave_demo=true;continue;}
  if(!strcmp(argv[i],"--frames")&&i+1<*argc){char *end;unsigned long n=strtoul(argv[++i],&end,10);if(*argv[i]&&!*end&&n&&n<=1000000){limit=n;continue;}}
  fputs("Usage: cavestory [--demo] [--frames N]\n",stderr);exit(2);
 }
 struct sigaction action;memset(&action,0,sizeof(action));action.sa_handler=stop;sigemptyset(&action.sa_mask);
 sigaction(SIGINT,&action,nullptr);sigaction(SIGTERM,&action,nullptr);atexit(stats);
 SDL_SetHint(SDL_HINT_VIDEODRIVER,"zcore");SDL_SetHint(SDL_HINT_RENDER_DRIVER,"software");
 puts("CAVE: WASD/arrows move; Z jump/accept; X fire/back; C strafe; 1/2 weapons; I inventory; M map; Esc menu; Ctrl-C quit");
}
void ZCore_CavePoll(){if(stopped)game.running=false;}
void ZCore_CaveFrame(){
 if(game.mode!=GM_NORMAL)return;
 saved_map=game.curmap;if(player){saved_x=player->x;saved_y=player->y;saved_hp=player->hp;}
 if(++frames==1){puts("CAVE: first gameplay frame");fflush(stdout);}
 ZCore_CavePoll();if(limit&&frames>=limit)game.running=false;
}
