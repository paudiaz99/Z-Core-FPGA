/* SPDX-License-Identifier: Zlib */
#include <string.h>
#include "logic.h"

static uint32_t next(G2048 *g)
{
    uint32_t x = g->rng ? g->rng : 0x2048u;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    return g->rng = x;
}

static void spawn(G2048 *g)
{
    int r, c, empty = 0, pick;
    for (r = 0; r < G2048_N; ++r) for (c = 0; c < G2048_N; ++c) empty += !g->cell[r][c];
    g->spawn_r = g->spawn_c = -1;
    if (!empty) return;
    pick = (int)(next(g) % (uint32_t)empty);
    for (r = 0; r < G2048_N; ++r) for (c = 0; c < G2048_N; ++c)
        if (!g->cell[r][c] && pick-- == 0) {
            g->cell[r][c] = next(g) % 10 ? 1 : 2; /* 90% a 2, 10% a 4 */
            g->spawn_r = r; g->spawn_c = c;
            return;
        }
}

void g2048_init(G2048 *g, uint32_t seed)
{
    memset(g, 0, sizeof(*g));
    g->rng = seed ? seed : 0x2048u;
    spawn(g); spawn(g);
}

/* Compact one line toward index 0, merging each pair at most once. */
static int slide(uint8_t *line[G2048_N], G2048 *g)
{
    uint8_t out[G2048_N] = {0};
    int i, n = 0, changed = 0, merged = 0;
    for (i = 0; i < G2048_N; ++i) {
        uint8_t v = *line[i];
        if (!v) continue;
        if (n && !merged && out[n - 1] == v) {
            out[n - 1] = v + 1;
            g->score += 1u << (v + 1);
            if (v + 1 >= G2048_WIN) g->won = 1;
            merged = 1;
        } else {
            out[n++] = v;
            merged = 0;
        }
    }
    for (i = 0; i < G2048_N; ++i) {
        changed |= *line[i] != out[i];
        *line[i] = out[i];
    }
    return changed;
}

int g2048_move(G2048 *g, int direction)
{
    int k, i, changed = 0;
    if (g->over) return 0;
    for (k = 0; k < G2048_N; ++k) {
        uint8_t *line[G2048_N];
        for (i = 0; i < G2048_N; ++i) {
            /* line[0] is the cell nearest the wall being pushed toward. */
            switch (direction) {
            case G2048_LEFT:  line[i] = &g->cell[k][i]; break;
            case G2048_RIGHT: line[i] = &g->cell[k][G2048_N - 1 - i]; break;
            case G2048_UP:    line[i] = &g->cell[i][k]; break;
            default:          line[i] = &g->cell[G2048_N - 1 - i][k]; break;
            }
        }
        changed |= slide(line, g);
    }
    if (!changed) return 0;
    g->moves++;
    spawn(g);
    g->over = !g2048_can_move(g);
    return 1;
}

int g2048_can_move(const G2048 *g)
{
    int r, c;
    for (r = 0; r < G2048_N; ++r) for (c = 0; c < G2048_N; ++c) {
        if (!g->cell[r][c]) return 1;
        if (c + 1 < G2048_N && g->cell[r][c] == g->cell[r][c + 1]) return 1;
        if (r + 1 < G2048_N && g->cell[r][c] == g->cell[r + 1][c]) return 1;
    }
    return 0;
}

int g2048_max(const G2048 *g)
{
    int r, c, m = 0;
    for (r = 0; r < G2048_N; ++r) for (c = 0; c < G2048_N; ++c)
        if (g->cell[r][c] > m) m = g->cell[r][c];
    return m;
}
