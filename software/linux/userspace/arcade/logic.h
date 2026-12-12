/* SPDX-License-Identifier: Zlib */
#ifndef ZCORE_ARCADE_LOGIC_H
#define ZCORE_ARCADE_LOGIC_H
#include <stdint.h>
#define SNAKE_W 30
#define SNAKE_H 20
typedef struct { int x, y; } Cell;
typedef struct {
    Cell body[SNAKE_W * SNAKE_H], food;
    int length, direction, pending, over, won, score;
    uint32_t rng;
} Snake;
void snake_init(Snake *s, uint32_t seed);
void snake_turn(Snake *s, int direction); /* right, down, left, up */
void snake_step(Snake *s);
#define TETRIS_W 10
#define TETRIS_H 20
typedef struct {
    unsigned char board[TETRIS_H][TETRIS_W];
    int piece, rotation, x, y, next, bag[7], remaining, over;
    int score, lines;
    uint32_t rng;
} Tetris;
void tetris_init(Tetris *t, uint32_t seed);
int tetris_cell(int piece, int rotation, int x, int y);
int tetris_fits(const Tetris *t, int x, int y, int rotation);
int tetris_move(Tetris *t, int dx);
int tetris_rotate(Tetris *t);
int tetris_step(Tetris *t, int soft); /* returns 1 when the piece locks */
void tetris_drop(Tetris *t);
#endif
