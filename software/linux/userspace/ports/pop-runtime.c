/* SPDX-License-Identifier: Zlib */
#include "common.h"
#include "pop-runtime.h"
#include <signal.h>
static unsigned limit,frames;
static volatile sig_atomic_t stopped;
static void stop(int n){(void)n;stopped=1;}
static void stats(void){if(frames)printf("POP: %u gameplay frames; level=%d room=%d kid=%d,%d health=%d\n",frames,current_level,Kid.room,Kid.x,Kid.y,hitp_curr);}
void ZCore_PopArgs(int *argc,char **argv){
 for(int i=1;i<*argc;i++)if(!strcmp(argv[i],"--frames")){
  char *end;unsigned long n;
  if(i+1>=*argc){fputs("--frames requires 1..1000000\n",stderr);exit(2);}
  n=strtoul(argv[i+1],&end,10);
  if(!*argv[i+1]||*end||!n||n>1000000){fputs("--frames requires 1..1000000\n",stderr);exit(2);}
  limit=n;for(int j=i;j+2<=*argc;j++)argv[j]=argv[j+2];*argc-=2;--i;
 }
 struct sigaction action;memset(&action,0,sizeof(action));action.sa_handler=stop;sigemptyset(&action.sa_mask);
 sigaction(SIGINT,&action,NULL);sigaction(SIGTERM,&action,NULL);atexit(stats);
 SDL_SetHint(SDL_HINT_VIDEODRIVER,"zcore");SDL_SetHint(SDL_HINT_RENDER_DRIVER,"software");
 puts("POP: WASD/arrows move; F grab/walk/sword; Space jump; Esc pause; Q/Ctrl-C quit");
}
void ZCore_PopPoll(void){if(stopped)quit(0);}
void ZCore_PopFrame(void){if(++frames==1){puts("POP: first gameplay frame");fflush(stdout);}ZCore_PopPoll();if(limit&&frames>=limit)quit(0);}
void ZCore_PopKey(SDL_Event *e){
 if(e->type!=SDL_KEYDOWN&&e->type!=SDL_KEYUP)return;
 switch(e->key.keysym.scancode){
  case SDL_SCANCODE_W:e->key.keysym.scancode=SDL_SCANCODE_UP;break;
  case SDL_SCANCODE_S:e->key.keysym.scancode=SDL_SCANCODE_DOWN;break;
  case SDL_SCANCODE_A:e->key.keysym.scancode=SDL_SCANCODE_LEFT;break;
  case SDL_SCANCODE_D:e->key.keysym.scancode=SDL_SCANCODE_RIGHT;break;
  case SDL_SCANCODE_F:e->key.keysym.scancode=SDL_SCANCODE_LSHIFT;break;
  case SDL_SCANCODE_Q:quit(0);break;
 }
}
