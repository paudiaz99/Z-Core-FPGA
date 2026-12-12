/* SPDX-License-Identifier: Zlib */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "logic.h"

static void snake_tests(void)
{
    Snake s, other;
    int i, x, y, n;
    snake_init(&s,42); snake_init(&other,42);
    assert(!memcmp(&s,&other,sizeof(s)));
    snake_turn(&s,1); snake_turn(&s,2); snake_step(&s);
    assert(s.direction==1 && s.body[0].x==15 && s.body[0].y==11);
    snake_init(&s,42); s.food=(Cell){16,10}; snake_step(&s);
    assert(s.length==5 && s.score==10 && !s.over);
    for(i=0;i<s.length;++i) assert(s.food.x!=s.body[i].x || s.food.y!=s.body[i].y);
    s.body[0]=(Cell){29,10}; snake_step(&s); assert(s.over);
    snake_init(&s,42); s.body[0]=(Cell){5,5}; s.body[1]=(Cell){5,6};
    s.body[2]=(Cell){6,6}; s.body[3]=(Cell){6,5}; s.food=(Cell){0,0};
    snake_step(&s); assert(!s.over); /* Legal entry into the departing tail. */
    snake_init(&s,42); s.body[0]=(Cell){5,5}; s.body[1]=(Cell){6,5};
    snake_step(&s); assert(s.over);
    /* Full board: the last food is eaten, with no unbounded placement loop. */
    snake_init(&s,1); s.length=SNAKE_W*SNAKE_H-1; n=0;
    s.body[n++]=(Cell){0,0};
    for(y=0;y<SNAKE_H;++y) for(x=0;x<SNAKE_W;++x)
        if((x!=0 || y!=0) && (x!=1 || y!=0)) s.body[n++]=(Cell){x,y};
    assert(n==s.length); s.food=(Cell){1,0}; snake_step(&s);
    assert(s.won && s.over && s.length==600);
}
static void tetris_tests(void)
{
    Tetris t, other;
    int p,r,x,y,i,seen=0,steps;
    for(p=0;p<7;++p) for(r=0;r<4;++r) {
        int count=0; for(y=0;y<4;++y) for(x=0;x<4;++x) count+=tetris_cell(p,r,x,y);
        assert(count==4);
    }
    tetris_init(&t,42); tetris_init(&other,42); assert(!memcmp(&t,&other,sizeof(t)));
    /* Every bag contains all seven distinct pieces. Clear the board between drops. */
    for(i=0;i<7;++i) {
        assert(!(seen & (1<<t.piece))); seen |= 1<<t.piece;
        tetris_drop(&t); memset(t.board,0,sizeof(t.board));
    }
    assert(seen==127);
    tetris_init(&t,1); t.piece=0; t.rotation=1; t.x=-2;
    assert(tetris_fits(&t,t.x,t.y,t.rotation));
    assert(!tetris_move(&t,-1)); assert(tetris_rotate(&t)); assert(t.x==0);
    /* Four-line clear by a vertical I piece in the only empty column. */
    tetris_init(&t,1); t.piece=0; t.rotation=1; t.x=1; t.y=0;
    for(y=16;y<20;++y) for(x=0;x<10;++x) t.board[y][x]=(x==3)?0:2;
    steps=0; while(tetris_fits(&t,t.x,t.y+steps+1,t.rotation)) ++steps;
    tetris_drop(&t); assert(t.lines==4 && t.score==800+steps*2 && !t.over);
    for(y=0;y<20;++y) for(x=0;x<10;++x) assert(!t.board[y][x]);
    /* Two cleared rows compact the occupied row above, preserving its contents. */
    tetris_init(&t,1); t.piece=1; t.rotation=0; t.x=3;
    for(y=18;y<20;++y) for(x=0;x<10;++x) t.board[y][x]=(x==4 || x==5)?0:3;
    t.board[17][0]=7; tetris_drop(&t);
    assert(t.lines==2 && t.board[19][0]==7 && t.board[17][0]==0);
    /* Spawn collision and a lock above the visible board both end the game. */
    tetris_init(&t,1); t.piece=1; t.x=0; t.y=18;
    for(y=0;y<2;++y) for(x=3;x<7;++x) t.board[y][x]=1;
    tetris_drop(&t); assert(t.over);
    tetris_init(&t,1); t.piece=1; t.y=-1; t.board[1][4]=1;
    assert(tetris_step(&t,0)); assert(t.over);
    /* A blocked rotation must leave all active-piece coordinates unchanged. */
    tetris_init(&t,1); t.piece=0; t.rotation=0; t.x=3; t.y=0;
    for(y=0;y<5;++y) for(x=0;x<10;++x) t.board[y][x]=1;
    for(x=3;x<7;++x) t.board[1][x]=0;
    assert(!tetris_rotate(&t)); assert(t.rotation==0 && t.x==3 && t.y==0);
    /* Long deterministic play exercises locks and bounds under sanitizers. */
    for(i=1;i<=100;++i) {
        tetris_init(&t,(unsigned)i);
        for(p=0;p<100 && !t.over;++p) {
            tetris_rotate(&t); tetris_move(&t,(p%7)-3); tetris_drop(&t);
        }
    }
}
int main(void)
{
    snake_tests(); tetris_tests(); puts("ARCADE_LOGIC_OK: snake collisions/growth/win; bags/kicks/clears/top-out"); return 0;
}
