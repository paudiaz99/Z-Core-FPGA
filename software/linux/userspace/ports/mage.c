/* SPDX-License-Identifier: Zlib */
#include <SDL.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include "zcore_lcd.h"
unsigned char zcore_mage_buffers[1048576+320*240] __attribute__((aligned(16)));
uint32_t zcore_mage_display,zcore_mage_keyboard[2],zcore_mage_ticks;
extern unsigned char GAME_STATE,CURSOR_POS[2],MAP_NUM,N_PLAYERS;
extern void zcore_mage_step(void);
static volatile sig_atomic_t stopped;
static void stop(int n) { (void)n; stopped=1; }
static unsigned number(const char *s) {
    char *end;unsigned long n=strtoul(s,&end,10);
    if(!*s||*end||!n||n>1000000) { fputs("--frames requires 1..1000000\n",stderr);exit(2); }
    return n;
}
int main(int argc,char **argv) {
    unsigned limit=0,frames=0;int demo=0,status=0;
    for(int i=1;i<argc;i++) {
        if(!strcmp(argv[i],"--frames")&&i+1<argc)limit=number(argv[++i]);
        else if(!strcmp(argv[i],"--demo"))demo=1;
        else { fputs("Usage: mage-embler [--frames N] [--demo]\n",stderr);return 2; }
    }
    struct sigaction action;memset(&action,0,sizeof(action));action.sa_handler=stop;sigemptyset(&action.sa_mask);
    sigaction(SIGINT,&action,NULL);sigaction(SIGTERM,&action,NULL);
    SDL_SetHint(SDL_HINT_VIDEODRIVER,"zcore");SDL_SetHint(SDL_HINT_RENDER_DRIVER,"software");
    if(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_TIMER)<0) { fprintf(stderr,"Mage SDL: %s\n",SDL_GetError());return 1; }
    SDL_Window *window=SDL_CreateWindow("Mage Embler",0,0,320,200,SDL_WINDOW_FULLSCREEN);
    SDL_Surface *surface=window?SDL_GetWindowSurface(window):NULL;
    if(!surface) { fprintf(stderr,"Mage video: %s\n",SDL_GetError());SDL_Quit();return 1; }
    puts("MAGE: WASD/arrows move; Enter action; P skip level; Q/Esc quit");fflush(stdout);
    uint32_t palette[256];
    int lcd=-1;
    struct zcore_lcd_palette lcd_palette;
    for(unsigned i=0;i<256;i++)palette[i]=SDL_MapRGB(surface->format,(i&7)*255/7,((i>>3)&7)*255/7,(i>>6)*255/3);
    if(surface->format->format==SDL_PIXELFORMAT_RGB565) {
        struct zcore_lcd_info info;
        lcd=open("/dev/zcore-lcd",O_WRONLY);
        for(unsigned i=0;i<256;i++)lcd_palette.rgb565[i]=palette[i];
        if(lcd>=0 && (ioctl(lcd,ZCORE_LCD_GETINFO,&info)<0 || info.id!=ZCORE_LCD_ID ||
                      ioctl(lcd,ZCORE_LCD_PALETTE,&lcd_palette)<0)) { close(lcd);lcd=-1; }
    }
    while(!stopped&&(!limit||frames<limit)) {
        uint32_t start=SDL_GetTicks();unsigned key=0;SDL_Event event;
        while(SDL_PollEvent(&event)) {
            if(event.type==SDL_QUIT)stopped=1;
            if(event.type!=SDL_KEYDOWN)continue;
            switch(event.key.keysym.sym) {
                case SDLK_q:case SDLK_ESCAPE:stopped=1;break;
                case SDLK_UP:key='w';break;case SDLK_DOWN:key='s';break;
                case SDLK_LEFT:key='a';break;case SDLK_RIGHT:key='d';break;
                case SDLK_RETURN:key=10;break;
                case SDLK_w:case SDLK_a:case SDLK_s:case SDLK_d:case SDLK_p:key=event.key.keysym.sym;break;
            }
        }
        if(stopped)break;
        if(demo) {
            if(GAME_STATE==26||GAME_STATE==23)key=10;
            else if(GAME_STATE==1)key=frames%2?'d':'s';
        }
        zcore_mage_keyboard[0]=key!=0;zcore_mage_keyboard[1]=key;
        zcore_mage_ticks=demo?frames*100:SDL_GetTicks();
        zcore_mage_step();
        const unsigned char *buffer=zcore_mage_buffers+(zcore_mage_display&1)*1048576;
        if(lcd>=0) {
            /* Native indexed 320x240 engine buffer; no converted SDL frame. */
            struct zcore_lcd_blit b={(uintptr_t)buffer,0,0,320,240,320,ZCORE_LCD_INDEX8};
            if(ioctl(lcd,ZCORE_LCD_PRESENT,&b)<0){perror("Mage LCD");status=1;break;}
        } else {
            if(SDL_MUSTLOCK(surface)&&SDL_LockSurface(surface)<0){status=1;break;}
            for(unsigned y=0;y<200;y++) {
                unsigned char *row=(unsigned char *)surface->pixels+y*surface->pitch;
                const unsigned char *src=buffer+(y*240/200)*320;
                if(surface->format->BytesPerPixel==2) {
                    uint16_t *dst=(uint16_t *)row;
                    for(unsigned x=0;x<320;x++)dst[x]=palette[src[x]];
                } else {
                    uint32_t *dst=(uint32_t *)row;
                    for(unsigned x=0;x<320;x++)dst[x]=palette[src[x]];
                }
            }
            if(SDL_MUSTLOCK(surface))SDL_UnlockSurface(surface);
            if(SDL_UpdateWindowSurface(window)<0){fprintf(stderr,"Mage display: %s\n",SDL_GetError());status=1;break;}
        }
        if(++frames==1){puts("MAGE: first gameplay frame");fflush(stdout);}
        uint32_t elapsed=SDL_GetTicks()-start;if(elapsed<50)SDL_Delay(50-elapsed);
    }
    printf("MAGE: %u frames; state=%u map=%u cursor=%u,%u players=%u\n",frames,GAME_STATE,MAP_NUM,CURSOR_POS[0],CURSOR_POS[1],N_PLAYERS);
    if(lcd>=0)close(lcd);
    SDL_DestroyWindow(window);SDL_Quit();return status;
}
