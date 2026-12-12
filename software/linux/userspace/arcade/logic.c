/* SPDX-License-Identifier: Zlib */
#include "logic.h"
#include <string.h>

static uint32_t random_next(uint32_t *state)
{
    uint32_t n = *state;
    n ^= n << 13; n ^= n >> 17; n ^= n << 5;
    return *state = n;
}
static int same(Cell a, Cell b) { return a.x == b.x && a.y == b.y; }
static void food(Snake *s)
{
    int empty = SNAKE_W * SNAKE_H - s->length, choice, x, y, i;
    if (!empty) { s->over = s->won = 1; return; }
    choice = (int)(random_next(&s->rng) % (unsigned)empty);
    for (y = 0; y < SNAKE_H; ++y) for (x = 0; x < SNAKE_W; ++x) {
        Cell c = {x, y};
        for (i = 0; i < s->length && !same(c, s->body[i]); ++i) {}
        if (i == s->length && choice-- == 0) { s->food = c; return; }
    }
}
void snake_init(Snake *s, uint32_t seed)
{
    int i;
    memset(s, 0, sizeof(*s));
    s->rng = seed ? seed : 1;
    s->length = 4;
    for (i = 0; i < s->length; ++i) { s->body[i].x = 15 - i; s->body[i].y = 10; }
    food(s);
}
void snake_turn(Snake *s, int direction)
{
    /* Compare with the current tick's direction, so two queued keys cannot reverse. */
    if (direction >= 0 && direction < 4 && direction != (s->direction + 2) % 4)
        s->pending = direction;
}
void snake_step(Snake *s)
{
    static const int dx[] = {1, 0, -1, 0}, dy[] = {0, 1, 0, -1};
    Cell head;
    int i, grow;
    if (s->over) return;
    s->direction = s->pending;
    head = s->body[0]; head.x += dx[s->direction]; head.y += dy[s->direction];
    if (head.x < 0 || head.x >= SNAKE_W || head.y < 0 || head.y >= SNAKE_H) {
        s->over = 1; return;
    }
    grow = same(head, s->food);
    /* The tail vacates its cell on a non-growing move. */
    for (i = 0; i < s->length - !grow; ++i)
        if (same(head, s->body[i])) { s->over = 1; return; }
    if (grow) { ++s->length; s->score += 10; }
    for (i = s->length - 1; i > 0; --i) s->body[i] = s->body[i - 1];
    s->body[0] = head;
    if (grow) food(s);
}

/* Row-major 4x4 masks: I, O, T, S, Z, J, L. No floating point or allocation. */
static const uint16_t pieces[7][4] = {
    {0x00f0, 0x4444, 0x0f00, 0x2222},
    {0x0066, 0x0066, 0x0066, 0x0066},
    {0x0072, 0x0262, 0x0270, 0x0232},
    {0x0036, 0x0462, 0x0360, 0x0231},
    {0x0063, 0x0264, 0x0630, 0x0132},
    {0x0071, 0x0226, 0x0470, 0x0322},
    {0x0074, 0x0622, 0x0170, 0x0223}
};
int tetris_cell(int piece, int rotation, int x, int y)
{
    return (pieces[piece][rotation & 3] >> (y * 4 + x)) & 1;
}
int tetris_fits(const Tetris *t, int x, int y, int rotation)
{
    int a, b;
    for (b = 0; b < 4; ++b) for (a = 0; a < 4; ++a) if (tetris_cell(t->piece, rotation, a, b)) {
        int px = x + a, py = y + b;
        if (px < 0 || px >= TETRIS_W || py >= TETRIS_H) return 0;
        if (py >= 0 && t->board[py][px]) return 0;
    }
    return 1;
}
static int take_piece(Tetris *t)
{
    int i;
    if (!t->remaining) {
        for (i = 0; i < 7; ++i) t->bag[i] = i;
        for (i = 6; i > 0; --i) {
            int j = (int)(random_next(&t->rng) % (unsigned)(i + 1)), tmp = t->bag[i];
            t->bag[i] = t->bag[j]; t->bag[j] = tmp;
        }
        t->remaining = 7;
    }
    return t->bag[--t->remaining];
}
static void spawn(Tetris *t)
{
    t->piece = t->next; t->next = take_piece(t);
    t->rotation = 0; t->x = 3; t->y = 0;
    if (!tetris_fits(t, t->x, t->y, 0)) t->over = 1;
}
void tetris_init(Tetris *t, uint32_t seed)
{
    memset(t, 0, sizeof(*t)); t->rng = seed ? seed : 1;
    t->next = take_piece(t); spawn(t);
}
int tetris_move(Tetris *t, int dx)
{
    if (t->over || !tetris_fits(t, t->x + dx, t->y, t->rotation)) return 0;
    t->x += dx; return 1;
}
int tetris_rotate(Tetris *t)
{
    static const int kicks[][2] = {{0,0}, {-1,0}, {1,0}, {-2,0}, {2,0}, {0,-1}};
    unsigned i;
    int r = (t->rotation + 1) & 3;
    if (t->over) return 0;
    for (i = 0; i < sizeof(kicks) / sizeof(kicks[0]); ++i)
        if (tetris_fits(t, t->x + kicks[i][0], t->y + kicks[i][1], r)) {
            t->x += kicks[i][0]; t->y += kicks[i][1]; t->rotation = r; return 1;
        }
    return 0;
}
static void lock(Tetris *t)
{
    static const int points[] = {0, 100, 300, 500, 800};
    int x, y, destination = TETRIS_H - 1, cleared = 0;
    for (y = 0; y < 4; ++y) for (x = 0; x < 4; ++x)
        if (tetris_cell(t->piece, t->rotation, x, y) && t->y + y < 0) { t->over = 1; return; }
    for (y = 0; y < 4; ++y) for (x = 0; x < 4; ++x)
        if (tetris_cell(t->piece, t->rotation, x, y)) t->board[t->y + y][t->x + x] = t->piece + 1;
    for (y = TETRIS_H - 1; y >= 0; --y) {
        for (x = 0; x < TETRIS_W && t->board[y][x]; ++x) {}
        if (x == TETRIS_W) ++cleared;
        else {
            if (destination != y) memcpy(t->board[destination], t->board[y], TETRIS_W);
            --destination;
        }
    }
    while (destination >= 0) memset(t->board[destination--], 0, TETRIS_W);
    t->score += points[cleared] * (1 + t->lines / 10); t->lines += cleared;
    spawn(t);
}
int tetris_step(Tetris *t, int soft)
{
    if (t->over) return 0;
    if (tetris_fits(t, t->x, t->y + 1, t->rotation)) { ++t->y; if (soft) ++t->score; return 0; }
    lock(t); return 1;
}
void tetris_drop(Tetris *t)
{
    if (t->over) return;
    while (tetris_fits(t, t->x, t->y + 1, t->rotation)) { ++t->y; t->score += 2; }
    lock(t);
}
