/* SPDX-License-Identifier: Zlib */
/*
 * 2048 for the Z-Core touch LCD.
 *
 * Input: swipe on the panel, or WASD/arrows. Tap NEW (or press R) to restart.
 * Cost model: the loop sleeps ~16 ms between event polls and only redraws and
 * presents when the board changes, so an idle game uses almost no CPU and a
 * move costs one software redraw plus one DMA LCD present.
 */
#include <SDL.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "logic.h"

#define W 320
#define SWIPE_PX 18 /* minimum travel for a swipe */
#define TAP_PX 10   /* maximum travel for a tap */
/* Input polling: 60 Hz while a finger is down or just after input, 20 Hz when
 * idle. Events wait in the kernel queue, so slower idle polling loses nothing;
 * on the 50 MHz core it cuts idle CPU from ~14% to a few percent. */
#define ACTIVE_POLL_MS 16
#define IDLE_POLL_MS 50
#define ACTIVE_HOLD_MS 750

/* Five-bit rows, A-Z then 0-9 (same glyphs as the arcade). */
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
/* Tile colours by exponent: cool at the start, warming toward 2048. */
static const unsigned char tile_rgb[][3] = {
 {62,66,86},{222,228,240},{190,208,238},{120,186,230},{78,166,204},{84,196,150},
 {148,206,86},{232,198,70},{240,158,58},{234,118,60},{222,78,78},{206,66,150},
 {150,80,210},{110,90,220},{80,100,220},{60,110,210},{50,120,200},{40,130,190}
};

static SDL_Window *window;
static SDL_Surface *screen;
static int H, tile, gap = 4, board, panel_x;
static SDL_Rect new_button;
static Uint32 c_bg, c_board, c_white, c_muted, c_dark, c_accent, c_tiles[18];
static volatile sig_atomic_t stopped;
static void stop(int n) { (void)n; stopped = 1; }

static void rect(int x, int y, int w, int h, Uint32 color)
{
    SDL_Rect r = {x, y, w, h};
    SDL_FillRect(screen, &r, color);
}
static int text_width(const char *s, int scale) { int n = (int)strlen(s); return n ? n * 6 * scale - scale : 0; }
static void text(int x, int y, const char *s, Uint32 color, int scale)
{
    for (; *s; ++s, x += 6 * scale) {
        int index = *s >= 'A' && *s <= 'Z' ? *s - 'A' : *s >= '0' && *s <= '9' ? *s - '0' + 26 : -1;
        int row, col;
        if (index >= 0) for (row = 0; row < 7; ++row) for (col = 0; col < 5; ++col)
            if (font[index][row] & (16 >> col)) rect(x + col * scale, y + row * scale, scale, scale, color);
    }
}
static void text_center(int cx, int y, const char *s, Uint32 color, int scale)
{
    text(cx - text_width(s, scale) / 2, y, s, color, scale);
}

static void layout(void)
{
    tile = (H - 8 - 5 * gap) / 4;      /* 53 on the 240-row LCD, 43 on 200-row VGA */
    board = 4 * tile + 5 * gap;
    panel_x = 4 + board + 6;
    new_button = (SDL_Rect){panel_x, H - 4 - 34, W - 4 - panel_x, 34};
}

static void draw_tile(int r, int c, int e)
{
    char label[12];
    int x = 4 + gap + c * (tile + gap), y = 4 + gap + r * (tile + gap), scale;
    rect(x, y, tile, tile, c_tiles[e > 17 ? 17 : e]);
    if (!e) return;
    snprintf(label, sizeof(label), "%u", 1u << e);
    for (scale = 3; scale > 1; --scale)
        if (text_width(label, scale) <= tile - 6 && 7 * scale <= tile - 6) break;
    text_center(x + tile / 2, y + (tile - 7 * scale) / 2, label, e <= 2 ? c_dark : c_white, scale);
}

static void draw_number(int y, const char *caption, unsigned value)
{
    char s[16];
    int w = W - 4 - panel_x, scale;
    snprintf(s, sizeof(s), "%u", value);
    scale = text_width(s, 2) <= w ? 2 : 1;
    text(panel_x, y, caption, c_muted, 1);
    text(panel_x, y + 10, s, c_white, scale);
}

static void draw(const G2048 *g, unsigned best, int banner)
{
    int r, c;
    rect(0, 0, W, H, c_bg);
    rect(4, 4, board, board, c_board);
    for (r = 0; r < 4; ++r) for (c = 0; c < 4; ++c) draw_tile(r, c, g->cell[r][c]);
    text(panel_x, 8, "2048", c_accent, 2);
    draw_number(34, "SCORE", g->score);
    draw_number(66, "BEST", best);
    text(panel_x, 100, "SWIPE", c_muted, 1);
    text(panel_x, 110, "OR WASD", c_muted, 1);
    rect(new_button.x, new_button.y, new_button.w, new_button.h, c_accent);
    text_center(new_button.x + new_button.w / 2, new_button.y + 10, "NEW", c_white, 2);
    if (banner) {
        int y = 4 + board / 2 - 26;
        rect(4 + gap, y, board - 2 * gap, 52, c_bg);
        text_center(4 + board / 2, y + 8, banner == 1 ? "YOU WIN" : "GAME OVER", c_white, 3);
        text_center(4 + board / 2, y + 36, banner == 1 ? "TAP TO KEEP GOING" : "TAP NEW TO RETRY", c_muted, 1);
    }
}

static int inside(const SDL_Rect *r, int x, int y)
{
    return x >= r->x && x < r->x + r->w && y >= r->y && y < r->y + r->h;
}

static int open_window(void)
{
    static const int heights[] = {240, 200};
    size_t i;
    for (i = 0; i < sizeof(heights) / sizeof(heights[0]); ++i) {
        window = SDL_CreateWindow("2048", 0, 0, W, heights[i], 0);
        if (window) { H = heights[i]; return 0; }
    }
    return -1;
}

int main(int argc, char **argv)
{
    G2048 g;
    unsigned best = 0;
    long frames = -1, presented = 0;
    int demo = 0, i, dirty = 1, banner = 0, won_seen = 0, status = 0;
    uint32_t seed = 0;
    int down = 0, sx = 0, sy = 0;
    Uint32 last_input = 0;
    for (i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--frames") && i + 1 < argc && (frames = atol(argv[++i])) > 0) continue;
        else if (!strcmp(argv[i], "--seed") && i + 1 < argc) seed = (uint32_t)strtoul(argv[++i], NULL, 0);
        else if (!strcmp(argv[i], "--demo")) demo = 1;
        else { fprintf(stderr, "usage: 2048 [--seed N] [--demo] [--frames N]\n"); return 2; }
    }
    signal(SIGINT, stop);
    signal(SIGTERM, stop);
    /* Fingers are handled directly; synthetic mouse events would double every tap. */
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS, "0");
    if (SDL_Init(SDL_INIT_VIDEO) != 0 || open_window() != 0 || !(screen = SDL_GetWindowSurface(window))) {
        fprintf(stderr, "2048: %s\n", SDL_GetError());
        SDL_Quit();
        return 1;
    }
    c_bg = SDL_MapRGB(screen->format, 22, 24, 36);
    c_board = SDL_MapRGB(screen->format, 44, 48, 66);
    c_white = SDL_MapRGB(screen->format, 250, 250, 252);
    c_muted = SDL_MapRGB(screen->format, 150, 156, 180);
    c_dark = SDL_MapRGB(screen->format, 34, 36, 50);
    c_accent = SDL_MapRGB(screen->format, 214, 92, 120);
    for (i = 0; i < 18; ++i) c_tiles[i] = SDL_MapRGB(screen->format, tile_rgb[i][0], tile_rgb[i][1], tile_rgb[i][2]);
    layout();
    if (!seed) seed = SDL_GetTicks() * 2654435761u + 1;
    g2048_init(&g, seed);
    printf("2048: %dx%d, swipe or WASD/arrows, R or NEW restarts, Q quits\n", W, H);

    while (!stopped) {
        SDL_Event e;
        int move = -1, tap = 0, tx = 0, ty = 0, restart = 0, quit = 0;
        while (SDL_PollEvent(&e)) {
            last_input = SDL_GetTicks();
            switch (e.type) {
            case SDL_QUIT: quit = 1; break;
            case SDL_KEYDOWN:
                switch (e.key.keysym.scancode) {
                case SDL_SCANCODE_RIGHT: case SDL_SCANCODE_D: move = G2048_RIGHT; break;
                case SDL_SCANCODE_DOWN:  case SDL_SCANCODE_S: move = G2048_DOWN; break;
                case SDL_SCANCODE_LEFT:  case SDL_SCANCODE_A: move = G2048_LEFT; break;
                case SDL_SCANCODE_UP:    case SDL_SCANCODE_W: move = G2048_UP; break;
                case SDL_SCANCODE_R: case SDL_SCANCODE_N: restart = 1; break;
                case SDL_SCANCODE_RETURN: case SDL_SCANCODE_SPACE: tap = 1; tx = ty = -1; break;
                case SDL_SCANCODE_Q: case SDL_SCANCODE_ESCAPE: quit = 1; break;
                default: break;
                }
                break;
            case SDL_FINGERDOWN:
                down = 1; sx = (int)(e.tfinger.x * (W - 1)); sy = (int)(e.tfinger.y * (H - 1));
                break;
            case SDL_FINGERUP:
                if (down) {
                    int x = (int)(e.tfinger.x * (W - 1)), y = (int)(e.tfinger.y * (H - 1));
                    int dx = x - sx, dy = y - sy, ax = abs(dx), ay = abs(dy);
                    if (ax >= SWIPE_PX || ay >= SWIPE_PX)
                        move = ax > ay ? (dx > 0 ? G2048_RIGHT : G2048_LEFT) : (dy > 0 ? G2048_DOWN : G2048_UP);
                    else if (ax <= TAP_PX && ay <= TAP_PX) { tap = 1; tx = sx; ty = sy; }
                }
                down = 0;
                break;
            default: break;
            }
        }
        if (quit) break;
        if (tap && tx >= 0 && inside(&new_button, tx, ty)) restart = 1;
        else if (tap && banner == 1) { banner = 0; dirty = 1; }
        if (restart) {
            g2048_init(&g, g.rng ^ SDL_GetTicks());
            banner = 0; won_seen = 0; dirty = 1;
        }
        if (demo && move < 0 && !banner) move = (int)(presented % 4);
        if (move >= 0 && !banner && g2048_move(&g, move)) {
            if (g.score > best) best = g.score;
            if (g.won && !won_seen) { won_seen = 1; banner = 1; }
            if (g.over) banner = 2;
            printf("2048: score=%u max=%u moves=%d over=%d\n", g.score, 1u << g2048_max(&g), g.moves, g.over);
            fflush(stdout);
            dirty = 1;
        }
        if (dirty || frames >= 0) {
            draw(&g, best, banner);
            if (SDL_UpdateWindowSurface(window) != 0) {
                fprintf(stderr, "2048: present: %s\n", SDL_GetError());
                status = 1;
                break;
            }
            if (!presented++) { puts("2048: first frame written"); fflush(stdout); }
            dirty = 0;
            if (frames >= 0 && presented >= frames) break;
        } else {
            SDL_Delay(down || !SDL_TICKS_PASSED(SDL_GetTicks(), last_input + ACTIVE_HOLD_MS)
                      ? ACTIVE_POLL_MS : IDLE_POLL_MS);
        }
    }
    SDL_DestroyWindow(window);
    SDL_Quit();
    return status;
}
