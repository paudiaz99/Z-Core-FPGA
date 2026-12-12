/* SPDX-License-Identifier: Zlib */
#include <SDL.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "logic.h"

/* Five-bit rows, A-Z then 0-9. Text is drawn into the software surface. */
static const unsigned char font[][7] = {
 {14,17,17,31,17,17,17},{30,17,17,30,17,17,30},{14,17,16,16,16,17,14},
 {30,17,17,17,17,17,30},{31,16,16,30,16,16,31},{31,16,16,30,16,16,16},
 {14,17,16,23,17,17,15},{17,17,17,31,17,17,17},{14,4,4,4,4,4,14},
 {7,2,2,2,18,18,12},{17,18,20,24,20,18,17},{16,16,16,16,16,16,31},
 {17,27,21,21,17,17,17},{17,25,21,19,17,17,17},{14,17,17,17,17,17,14},
 {30,17,17,30,16,16,16},{14,17,17,17,21,18,13},{30,17,17,30,20,18,17},
 {15,16,16,14,1,1,30},{31,4,4,4,4,4,4},{17,17,17,17,17,17,14},
 {17,17,17,17,17,10,4},{17,17,17,21,21,21,10},{17,17,10,4,10,17,17},
 {17,17,10,4,4,4,4},{31,1,2,4,8,16,31},
 {14,17,19,21,25,17,14},{4,12,4,4,4,4,14},{14,17,1,2,4,8,31},
 {30,1,1,14,1,1,30},{2,6,10,18,31,2,2},{31,16,16,30,1,1,30},
 {14,16,16,30,17,17,14},{31,1,2,4,8,8,8},{14,17,17,14,17,17,14},
 {14,17,17,15,1,1,14}
};
static SDL_Surface *screen;
static Uint32 white, muted, background, colors[8];
static volatile sig_atomic_t stopped;
static void stop(int n) { (void)n; stopped = 1; }
static void rect(int x, int y, int w, int h, Uint32 color)
{
    SDL_Rect r = {x, y, w, h}; SDL_FillRect(screen, &r, color);
}
static void text(int x, int y, const char *s, Uint32 color, int scale)
{
    for (; *s; ++s, x += 6 * scale) {
        int index = *s >= 'A' && *s <= 'Z' ? *s - 'A' : *s >= '0' && *s <= '9' ? *s - '0' + 26 : -1;
        int row, col;
        if (index >= 0) for (row = 0; row < 7; ++row) for (col = 0; col < 5; ++col)
            if (font[index][row] & (16 >> col)) rect(x + col * scale, y + row * scale, scale, scale, color);
    }
}
static void number(int x, int y, int value) { char s[24]; snprintf(s, sizeof(s), "%d", value); text(x,y,s,white,1); }
static void banner(const char *message)
{
    rect(36, 76, 248, 48, background); text(48, 84, message, white, 2);
    text(48, 110, "R RESTART   Q BACK", muted, 1);
}
static void draw_menu(int selected)
{
    text(40, 20, "Z CORE ARCADE", white, 3);
    rect(44, 63 + 35 * selected, 232, 28, colors[6]);
    text(62, 70, "1 SNAKE", white, 2); text(62, 105, "2 TETRIS", white, 2);
    text(38, 152, "W S OR ARROWS SELECT", muted, 1);
    text(38, 166, "ENTER PLAY   Q QUIT", muted, 1);
    text(38, 184, "320 X 200   SDL2   RV32IMAC", muted, 1);
}
static void draw_snake(const Snake *s)
{
    int i;
    text(8, 5, "SNAKE", white, 1); text(200, 5, "SCORE", muted, 1); number(244,5,s->score);
    rect(7,19,242,162,muted); rect(8,20,240,160,background);
    rect(8 + s->food.x * 8, 20 + s->food.y * 8, 7,7,colors[5]);
    for (i = s->length - 1; i >= 0; --i)
        rect(8 + s->body[i].x * 8,20 + s->body[i].y * 8,7,7,i ? colors[4] : white);
    text(258,25,"WASD",white,1); text(258,39,"ARROWS",muted,1);
    text(258,65,"P",white,1); text(258,77,"PAUSE",muted,1);
    text(258,103,"R",white,1); text(258,115,"RESET",muted,1);
    text(258,141,"Q ESC",white,1); text(258,153,"BACK",muted,1);
    text(8,188,"EAT RED FOOD   AVOID WALLS AND TAIL",muted,1);
    if (s->over) banner(s->won ? "YOU WIN" : "GAME OVER");
}
static void block(int x, int y, int piece)
{
    rect(x,y,7,7,colors[piece]); rect(x,y,7,1,white);
}
static void draw_tetris(const Tetris *t)
{
    int x,y,ghost = t->y;
    text(8,5,"TETRIS",white,1); rect(23,19,82,162,muted); rect(24,20,80,160,background);
    for (y=0;y<TETRIS_H;++y) for (x=0;x<TETRIS_W;++x)
        if (t->board[y][x]) block(24+x*8,20+y*8,t->board[y][x]);
    if (!t->over) {
        while (tetris_fits(t,t->x,ghost+1,t->rotation)) ++ghost;
        for (y=0;y<4;++y) for (x=0;x<4;++x) if (tetris_cell(t->piece,t->rotation,x,y)) {
            if (ghost+y>=0) rect(24+(t->x+x)*8,20+(ghost+y)*8,7,7,muted);
            if (t->y+y>=0) block(24+(t->x+x)*8,20+(t->y+y)*8,t->piece+1);
        }
    }
    text(120,24,"SCORE",muted,1); number(120,38,t->score);
    text(120,58,"LINES",muted,1); number(120,72,t->lines);
    text(120,92,"LEVEL",muted,1); number(120,106,1+t->lines/10);
    text(120,126,"NEXT",muted,1);
    for(y=0;y<4;++y) for(x=0;x<4;++x) if(tetris_cell(t->next,0,x,y)) block(120+x*8,140+y*8,t->next+1);
    text(184,24,"A D MOVE",white,1); text(184,40,"W ROTATE",white,1);
    text(184,56,"S SOFT DROP",white,1); text(184,72,"SPACE DROP",white,1);
    text(184,96,"ARROWS ALSO",muted,1); text(184,120,"P PAUSE",muted,1);
    text(184,144,"R RESTART",muted,1); text(184,168,"Q ESC BACK",muted,1);
    text(24,188,"CLEAR ROWS   KEEP THE STACK LOW",muted,1);
    if (t->over) banner("GAME OVER");
}
static int direction(SDL_Scancode key)
{
    switch (key) {
    case SDL_SCANCODE_D: case SDL_SCANCODE_RIGHT: return 0;
    case SDL_SCANCODE_S: case SDL_SCANCODE_DOWN: return 1;
    case SDL_SCANCODE_A: case SDL_SCANCODE_LEFT: return 2;
    case SDL_SCANCODE_W: case SDL_SCANCODE_UP: return 3;
    default: return -1;
    }
}
int main(int argc, char **argv)
{
    SDL_Window *window = NULL;
    Snake snake;
    Tetris tetris;
    int mode = 0, direct = 0, selected = 0, paused = 0, running = 1, status = 1, i, demo = 0;
    unsigned frames = 0, limit = 0;
    uint32_t seed = 0;
    Uint32 started, tick = 0, repeat = 0;
    SDL_Scancode repeat_key = SDL_SCANCODE_UNKNOWN;
    struct sigaction action;
    const char *name = strrchr(argv[0], '/'); name = name ? name + 1 : argv[0];
    if (!strcmp(name,"snake")) mode = direct = 1;
    if (!strcmp(name,"tetris")) mode = direct = 2;
    for (i=1;i<argc;++i) {
        if (!strcmp(argv[i],"snake")) mode = direct = 1;
        else if (!strcmp(argv[i],"tetris")) mode = direct = 2;
        else if (!strcmp(argv[i],"--demo")) demo = 1;
        else if ((!strcmp(argv[i],"--frames") || !strcmp(argv[i],"--seed")) && i+1<argc) {
            int is_frames = !strcmp(argv[i],"--frames");
            char *end; unsigned long n = strtoul(argv[++i],&end,10);
            if (*end || !*argv[i] || argv[i][0]=='-' || n>1000000 || (is_frames && !n)) {
                fputs("--frames requires 1..1000000; --seed requires 0..1000000\n",stderr); return 2;
            }
            if (is_frames) limit = (unsigned)n; else seed = (uint32_t)n;
        } else if (!strcmp(argv[i],"--help")) {
            puts("arcade [snake|tetris] [--frames N] [--seed N] [--demo]\n"
                 "Snake: WASD/arrows. Tetris: A/D left/right, W rotate, S down, Space drop.\n"
                 "P pause; R restart; Q/Escape back (direct command: quit); Ctrl-C quit.\n"
                 "--demo: automatic moves for smoke tests; --frames: bounded run."); return 0;
        } else { fputs("Use arcade --help\n",stderr); return 2; }
    }
    memset(&action,0,sizeof(action)); action.sa_handler = stop; sigemptyset(&action.sa_mask);
    sigaction(SIGINT,&action,NULL); sigaction(SIGTERM,&action,NULL);
    SDL_SetHint(SDL_HINT_VIDEODRIVER,"zcore");
    if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_TIMER)<0) goto done;
    window = SDL_CreateWindow("Z-Core Arcade",0,0,320,200,SDL_WINDOW_FULLSCREEN);
    if (!window || !(screen = SDL_GetWindowSurface(window))) goto done;
    background=SDL_MapRGB(screen->format,0,0,32); white=SDL_MapRGB(screen->format,255,255,255);
    muted=SDL_MapRGB(screen->format,64,96,128);
    {
        const unsigned char rgb[8][3]={{0,0,0},{0,255,255},{255,255,0},{192,64,255},
                                     {0,224,64},{255,64,64},{32,96,255},{255,160,0}};
        for(i=0;i<8;++i) colors[i]=SDL_MapRGB(screen->format,rgb[i][0],rgb[i][1],rgb[i][2]);
    }
    started = tick = SDL_GetTicks(); if(!seed) seed = started + 1;
    snake_init(&snake,seed); tetris_init(&tetris,seed);
    printf("ARCADE: %s, SDL2 320x200; P pause, R restart, Q back\n",mode==1?"snake":mode==2?"tetris":"menu");
    fflush(stdout);
    while(running && !stopped && (!limit || frames<limit)) {
        Uint32 now=SDL_GetTicks(), elapsed;
        SDL_Event event;
        while(SDL_PollEvent(&event)) {
            if(event.type==SDL_QUIT) running=0;
            if(event.type==SDL_KEYDOWN) {
                SDL_Scancode key=event.key.keysym.scancode;
                int d=direction(key);
                if(key==SDL_SCANCODE_Q || key==SDL_SCANCODE_ESCAPE) {
                    if(mode && !direct) { mode=0; paused=0; repeat_key=SDL_SCANCODE_UNKNOWN; }
                    else running=0;
                } else if(!mode) {
                    if(d==1 || d==3) selected ^= 1;
                    if(key==SDL_SCANCODE_1 || key==SDL_SCANCODE_2 || key==SDL_SCANCODE_RETURN || key==SDL_SCANCODE_SPACE) {
                        mode=key==SDL_SCANCODE_1?1:key==SDL_SCANCODE_2?2:selected+1;
                        snake_init(&snake,seed); tetris_init(&tetris,seed); tick=now;
                        printf("ARCADE: selected %s\n",mode==1?"snake":"tetris"); fflush(stdout);
                    }
                } else if(key==SDL_SCANCODE_P) { paused ^= 1; tick=now; repeat_key=SDL_SCANCODE_UNKNOWN; }
                else if(key==SDL_SCANCODE_R) {
                    snake_init(&snake,seed); tetris_init(&tetris,seed); paused=0; tick=now;
                    repeat_key=SDL_SCANCODE_UNKNOWN;
                } else if(!paused) {
                    if(mode==1 && d>=0) snake_turn(&snake,d);
                    if(mode==2) {
                        if(d==0 || d==2) tetris_move(&tetris,d==0?1:-1);
                        if(d==3) tetris_rotate(&tetris);
                        if(d==1) { tetris_step(&tetris,1); tick=now; }
                        if(d>=0 && d!=3) { repeat_key=key; repeat=now+220; }
                        if(key==SDL_SCANCODE_SPACE) { tetris_drop(&tetris); tick=now; }
                    }
                }
            }
        }
        if(!running || stopped) break;
        if(mode==2 && !paused && repeat_key!=SDL_SCANCODE_UNKNOWN) {
            if(!SDL_GetKeyboardState(NULL)[repeat_key]) repeat_key=SDL_SCANCODE_UNKNOWN;
            else if((Sint32)(now-repeat)>=0) {
                int d=direction(repeat_key);
                if(d==1) { tetris_step(&tetris,1); tick=now; }
                else tetris_move(&tetris,d==0?1:-1);
                repeat=now+100;
            }
        }
        if(mode && !paused) {
            unsigned interval = mode==1 ? (unsigned)(180 - (snake.score/50<10 ? snake.score/50 : 10)*10) :
                (unsigned)(600 - (tetris.lines/10<10 ? tetris.lines/10 : 10)*50);
            if(now-tick>=interval) {
                if(mode==1) {
                    /* Demo follows a rectangular route inside the walls. */
                    if(demo) {
                        Cell h=snake.body[0];
                        if(snake.direction==0 && h.x>=27) snake_turn(&snake,1);
                        if(snake.direction==1 && h.y>=17) snake_turn(&snake,2);
                        if(snake.direction==2 && h.x<=2) snake_turn(&snake,3);
                        if(snake.direction==3 && h.y<=2) snake_turn(&snake,0);
                    }
                    snake_step(&snake);
                } else if(demo) { tetris_rotate(&tetris); tetris_move(&tetris,(frames&1)?-2:2); tetris_drop(&tetris); }
                else tetris_step(&tetris,0);
                tick=now; /* No catch-up burst after a slow VGA frame. */
            }
        }
        SDL_FillRect(screen,NULL,background);
        if(!mode) draw_menu(selected); else if(mode==1) draw_snake(&snake); else draw_tetris(&tetris);
        if(paused && mode) banner("PAUSED");
        if(SDL_UpdateWindowSurface(window)<0) goto done;
        if(++frames==1) { puts("ARCADE: first VGA frame written"); fflush(stdout); }
        elapsed=SDL_GetTicks()-now; if(elapsed<50) SDL_Delay(50-elapsed);
    }
    printf("ARCADE: %u frames in %u ms; mode=%d snake=%d,%d score=%d tetris=%d,%d lines=%d score=%d paused=%d\n",
           frames,SDL_GetTicks()-started,mode,snake.body[0].x,snake.body[0].y,snake.score,
           tetris.x,tetris.y,tetris.lines,tetris.score,paused);
    status=0;
done:
    if(status) fprintf(stderr,"Arcade: %s\n",SDL_GetError());
    SDL_DestroyWindow(window); SDL_Quit(); return status;
}
