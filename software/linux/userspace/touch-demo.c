/* SPDX-License-Identifier: MIT
 * SDL finger-event exercise: tap targets, or --paint to draw while held.
 */
#include <SDL.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    SDL_Window *window;
    SDL_Surface *surface;
    SDL_Event event;
    int paint=0, limit=0, frame=0, running=1, score=0, tx=40, ty=40, i;
    int x=160,y=100,down=0,dirty=1;
    for(i=1;i<argc;i++) {
        if(!strcmp(argv[i],"--paint")) paint=1;
        else if(!strcmp(argv[i],"--frames") && i+1<argc) limit=atoi(argv[++i]);
        else { fprintf(stderr,"usage: touch-demo [--paint] [--frames N]\n"); return 1; }
    }
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS,"0");
    if(SDL_Init(SDL_INIT_VIDEO)<0) { fprintf(stderr,"%s\n",SDL_GetError());return 1; }
    window=SDL_CreateWindow(paint?"Touch paint":"Tap the target",0,0,320,200,0);
    if(!window || !(surface=SDL_GetWindowSurface(window))) goto error;
    SDL_FillRect(surface,NULL,SDL_MapRGB(surface->format,10,15,25));
    puts("Touch: press/drag/release; tap the square to score. R clears paint; Q/Escape exits.");
    while(running && (!limit || frame<limit)) {
        while(SDL_PollEvent(&event)) {
            if(event.type==SDL_QUIT) running=0;
            if(event.type==SDL_KEYDOWN) {
                if(event.key.keysym.sym==SDLK_q || event.key.keysym.sym==SDLK_ESCAPE) running=0;
                if(event.key.keysym.sym==SDLK_r) {
                    SDL_FillRect(surface,NULL,SDL_MapRGB(surface->format,10,15,25));dirty=1;
                }
            }
            if(event.type==SDL_FINGERDOWN || event.type==SDL_FINGERMOTION || event.type==SDL_FINGERUP) {
                x=(int)(event.tfinger.x*319);y=(int)(event.tfinger.y*199);
                down=event.type!=SDL_FINGERUP;
                if(paint && down) {
                    SDL_Rect dot={x-2,y-2,5,5};
                    SDL_FillRect(surface,&dot,SDL_MapRGB(surface->format,80,220,180));
                }
                if(!paint && event.type==SDL_FINGERDOWN && abs(x-tx)<=18 && abs(y-ty)<=18) {
                    score++;tx=24+(score*73)%272;ty=24+(score*47)%152;
                    printf("score=%d at %d,%d\n",score,x,y);
                }
                dirty=1;
            }
        }
        if(!paint && dirty) {
            SDL_Rect target={tx-18,ty-18,36,36},point={x-2,y-2,5,5};
            SDL_FillRect(surface,NULL,SDL_MapRGB(surface->format,10,15,25));
            SDL_FillRect(surface,&target,SDL_MapRGB(surface->format,220,150,40));
            if(down) SDL_FillRect(surface,&point,SDL_MapRGB(surface->format,80,220,180));
        }
        if(dirty && SDL_UpdateWindowSurface(window)<0) goto error;
        dirty=0;frame++;SDL_Delay(10);
    }
    SDL_DestroyWindow(window);SDL_Quit();return 0;
error:
    fprintf(stderr,"touch-demo: %s\n",SDL_GetError());
    SDL_Quit();return 1;
}
