/* SPDX-License-Identifier: Zlib */
#include "tyrian-runtime.h"
#include "player.h"
#include <SDL.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
bool zcore_tyrian_demo;
static unsigned limit, frames;
static volatile sig_atomic_t stopped;
static void stop(int n) { (void)n; stopped=1; }
static void stats(void)
{
    if(frames) printf("TYRIAN: %u gameplay frames; ship=%d,%d armor=%u shield=%u\n",
                      frames,player[0].x,player[0].y,player[0].armor,player[0].shield);
}
void ZCore_TyrianArgs(int *argc, char **argv)
{
    int i,j;
    for(i=1;i<*argc;++i) {
        int removed=0;
        if(!strcmp(argv[i],"--demo")) { zcore_tyrian_demo=true; removed=1; }
        else if(!strcmp(argv[i],"--frames")) {
            char *end; unsigned long n;
            if(i+1>=*argc) { fputs("--frames requires 1..1000000\n",stderr);exit(2); }
            n=strtoul(argv[i+1],&end,10);
            if(!*argv[i+1] || *end || !n || n>1000000) { fputs("--frames requires 1..1000000\n",stderr);exit(2); }
            limit=(unsigned)n; removed=2;
        }
        if(removed) {
            for(j=i;j+removed<=*argc;++j) argv[j]=argv[j+removed];
            *argc-=removed; --i;
        }
    }
    struct sigaction action;
    memset(&action,0,sizeof(action));action.sa_handler=stop;sigemptyset(&action.sa_mask);
    sigaction(SIGINT,&action,NULL);sigaction(SIGTERM,&action,NULL);
    SDL_SetHint(SDL_HINT_VIDEODRIVER,"zcore");SDL_SetHint(SDL_HINT_RENDER_DRIVER,"software");
    atexit(stats);
}
void ZCore_TyrianPoll(void) { if(stopped) exit(0); }
void ZCore_TyrianFrame(void)
{
    if(++frames==1) { puts("TYRIAN: first gameplay frame");fflush(stdout); }
    ZCore_TyrianPoll();
    if(limit && frames>=limit) exit(0);
}
