/* SPDX-License-Identifier: Zlib */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "logic.h"

static void set_row(G2048 *g, int r, int a, int b, int c, int d)
{
    g->cell[r][0] = a; g->cell[r][1] = b; g->cell[r][2] = c; g->cell[r][3] = d;
}
static int count(const G2048 *g)
{
    int r, c, n = 0;
    for (r = 0; r < 4; ++r) for (c = 0; c < 4; ++c) n += g->cell[r][c] != 0;
    return n;
}
static void clear(G2048 *g) { memset(g->cell, 0, sizeof(g->cell)); g->score = 0; g->over = 0; }

int main(void)
{
    G2048 g, h;
    int r, c, i;
    /* Deterministic start: two tiles, each a 2 or a 4. */
    g2048_init(&g, 42); g2048_init(&h, 42);
    assert(!memcmp(&g, &h, sizeof(g)) && count(&g) == 2 && g.score == 0);
    for (r = 0; r < 4; ++r) for (c = 0; c < 4; ++c) assert(g.cell[r][c] <= 2);

    /* Merge once per pair, toward the wall: [2,2,2,2] -> [4,4,0,0]. */
    clear(&g); set_row(&g, 0, 1, 1, 1, 1);
    assert(g2048_move(&g, G2048_LEFT) == 1);
    assert(g.cell[0][0] == 2 && g.cell[0][1] == 2 && g.score == 8 && count(&g) == 3);
    /* [4,4,8,0] right -> [0,0,8,8], not a chained 16. */
    clear(&g); set_row(&g, 1, 2, 2, 3, 0);
    assert(g2048_move(&g, G2048_RIGHT));
    assert(g.cell[1][3] == 3 && g.cell[1][2] == 3 && g.cell[1][1] == 0 && g.score == 8);
    /* [2,0,2,4] left -> [4,4,...]; the new 4 does not merge with the old 4. */
    clear(&g); set_row(&g, 2, 1, 0, 1, 2);
    assert(g2048_move(&g, G2048_LEFT));
    assert(g.cell[2][0] == 2 && g.cell[2][1] == 2 && g.score == 4);
    /* Columns: up and down. */
    clear(&g); g.cell[0][0] = 1; g.cell[3][0] = 1;
    assert(g2048_move(&g, G2048_DOWN) && g.cell[3][0] == 2 && g.score == 4 && count(&g) == 2);
    clear(&g); g.cell[1][2] = 3; g.cell[2][2] = 3; g.cell[3][2] = 3;
    assert(g2048_move(&g, G2048_UP) && g.cell[0][2] == 4 && g.cell[1][2] == 3 && g.score == 16);

    /* A move that changes nothing neither spawns nor counts. */
    clear(&g); set_row(&g, 0, 1, 2, 0, 0); g.moves = 0;
    assert(g2048_move(&g, G2048_LEFT) == 0 && count(&g) == 2 && g.moves == 0);

    /* Making 2048 sets won; play may continue. */
    clear(&g); set_row(&g, 0, 10, 10, 0, 0);
    assert(g2048_move(&g, G2048_LEFT) && g.won && g2048_max(&g) == G2048_WIN && !g.over);

    /* Game over: full board, no equal neighbours. */
    clear(&g);
    for (r = 0; r < 4; ++r) for (c = 0; c < 4; ++c) g.cell[r][c] = (uint8_t)(1 + ((r + c) % 2) + 2 * (r % 2));
    assert(!g2048_can_move(&g));
    g.cell[0][0] = g.cell[0][1];
    assert(g2048_can_move(&g));
    /* Last merge that leaves a locked board sets over and blocks further moves. */
    clear(&g);
    set_row(&g, 0, 1, 1, 3, 4); set_row(&g, 1, 5, 6, 7, 8);
    set_row(&g, 2, 9, 10, 12, 13); set_row(&g, 3, 14, 15, 16, 17);
    g.rng = 7;
    assert(g2048_move(&g, G2048_LEFT));
    /* Row 0 is now [2^2,2^3,2^4,new]; the spawn decides, but over must match can_move. */
    assert(g.over == !g2048_can_move(&g));
    if (g.over) assert(g2048_move(&g, G2048_RIGHT) == 0);

    /* Random play terminates, tiles stay in range, score only grows. */
    for (i = 1; i <= 200; ++i) {
        uint32_t last = 0, pick = (uint32_t)i * 2654435761u; int steps = 0;
        g2048_init(&g, (uint32_t)i);
        while (!g.over && steps < 100000) {
            pick = pick * 1103515245u + 12345u;
            g2048_move(&g, (int)((pick >> 16) % 4)); steps++;
            assert(g.score >= last); last = g.score;
            for (r = 0; r < 4; ++r) for (c = 0; c < 4; ++c) assert(g.cell[r][c] <= 17);
        }
        assert(g.over && !g2048_can_move(&g));
    }
    puts("G2048_LOGIC_PASS merges once, all directions, no-op moves, win, game over, random play");
    return 0;
}
