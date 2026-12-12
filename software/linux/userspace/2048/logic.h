/* SPDX-License-Identifier: Zlib */
#ifndef ZCORE_2048_LOGIC_H
#define ZCORE_2048_LOGIC_H
#include <stdint.h>
#define G2048_N 4
#define G2048_WIN 11 /* exponent of 2048 */
enum { G2048_RIGHT, G2048_DOWN, G2048_LEFT, G2048_UP };
typedef struct {
    /* Cell exponents: 0 empty, 1 = 2, 2 = 4, ... 17 = 131072. */
    uint8_t cell[G2048_N][G2048_N];
    uint32_t score, rng;
    int won;       /* a 2048 tile was made (sticky) */
    int over;      /* no legal move remains */
    int moves;
    int spawn_r, spawn_c; /* most recent spawned tile, -1 if none */
} G2048;
void g2048_init(G2048 *g, uint32_t seed);
/* Slides and merges; spawns one tile and returns 1 only if the board changed. */
int g2048_move(G2048 *g, int direction);
int g2048_can_move(const G2048 *g);
int g2048_max(const G2048 *g);
#endif
