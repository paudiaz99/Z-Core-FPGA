/* SPDX-License-Identifier: MIT
 *
 * Z-Core / RV32 Linux runtime adapter for pokeemerald-sdl2pc.
 *
 * See poke-runtime.h.  Compiled into the game (the Makefile wildcard picks up
 * platform C sources) and referenced from src/platform/sdl2.c.  It provides:
 *
 *   - --headless   : no SDL video device; frames are checksummed in RAM so the
 *                    full game loop can run on a machine with no display.
 *   - --frames N   : stop after N presented frames, then exit(0).
 *   - --no-audio   : never open the SDL audio device.
 *   - --press N:KEY: inject a scripted key hold for deterministic testing.
 *
 * Frame bounds refer to completed emulated frames, independent of CPU speed.
 */
#include "poke-runtime.h"

#include <SDL2/SDL.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include "zcore_lcd.h"

/* GBA key bits, mirroring include/gba/io_reg.h. */
#define ZC_A      0x0001
#define ZC_B      0x0002
#define ZC_SELECT 0x0004
#define ZC_START  0x0008
#define ZC_RIGHT  0x0010
#define ZC_LEFT   0x0020
#define ZC_UP     0x0040
#define ZC_DOWN   0x0080
#define ZC_R      0x0100
#define ZC_L      0x0200

#define ZC_PRESS_MAX 64
#define ZC_HOLD_FRAMES 6

struct zc_press {
    unsigned frame;
    unsigned short key;
};

static int zc_headless;
static int zc_no_audio;
static int zc_scale = 1;
static unsigned zc_limit;      /* 0 == unbounded */
static unsigned zc_frames;     /* completed frames */
static unsigned zc_checksum;   /* FNV-1a over the last frame */
static volatile sig_atomic_t zc_stopped;
static struct zc_press zc_presses[ZC_PRESS_MAX];
static unsigned zc_press_count;

static void zc_on_signal(int sig)
{
    (void)sig;
    zc_stopped = 1;
}

static unsigned short zc_key_by_name(const char *name)
{
    static const struct { const char *name; unsigned short bit; } table[] = {
        { "a", ZC_A }, { "b", ZC_B }, { "select", ZC_SELECT },
        { "start", ZC_START }, { "right", ZC_RIGHT }, { "left", ZC_LEFT },
        { "up", ZC_UP }, { "down", ZC_DOWN }, { "r", ZC_R }, { "l", ZC_L },
    };
    unsigned i;
    for (i = 0; i < sizeof(table) / sizeof(table[0]); i++)
        if (!strcmp(name, table[i].name))
            return table[i].bit;
    return 0;
}

static void zc_usage(void)
{
    fputs("Usage: pokeemerald [--headless] [--frames N] [--no-audio]\n"
          "                    [--scale N] [--press FRAME:KEY]\n"
          "  KEY is one of a b select start right left up down l r\n", stderr);
}

static void zc_report(void)
{
    if (zc_frames)
        printf("POKE: %u frames; last-frame checksum=%08X\n", zc_frames, zc_checksum);
}

void ZCore_PokeArgs(int *argc, char **argv)
{
    int i;
    struct sigaction action;

    for (i = 1; i < *argc; i++) {
        if (!strcmp(argv[i], "--headless")) {
            zc_headless = 1;
            continue;
        }
        if (!strcmp(argv[i], "--no-audio")) {
            zc_no_audio = 1;
            continue;
        }
        if (!strcmp(argv[i], "--frames") && i + 1 < *argc) {
            char *end;
            unsigned long n = strtoul(argv[++i], &end, 10);
            if (!*argv[i] || *end || n < 1 || n > 10000000) {
                zc_usage();
                exit(2);
            }
            zc_limit = (unsigned)n;
            continue;
        }
        if (!strcmp(argv[i], "--scale") && i + 1 < *argc) {
            char *end;
            unsigned long n = strtoul(argv[++i], &end, 10);
            if (!*argv[i] || *end || n < 1 || n > 8) {
                zc_usage();
                exit(2);
            }
            zc_scale = (int)n;
            continue;
        }
        if (!strcmp(argv[i], "--press") && i + 1 < *argc) {
            char *spec = argv[++i];
            char *colon = strchr(spec, ':');
            if (!colon || zc_press_count >= ZC_PRESS_MAX) {
                zc_usage();
                exit(2);
            }
            *colon = '\0';
            {
                unsigned frame = (unsigned)strtoul(spec, NULL, 10);
                unsigned short key = zc_key_by_name(colon + 1);
                if (!key) {
                    zc_usage();
                    exit(2);
                }
                zc_presses[zc_press_count].frame = frame;
                zc_presses[zc_press_count].key = key;
                zc_press_count++;
            }
            continue;
        }
        fputs("pokeemerald: unknown option: ", stderr);
        fputs(argv[i], stderr);
        fputc('\n', stderr);
        zc_usage();
        exit(2);
    }

    if (zc_headless && !zc_limit)
        zc_limit = 300; /* headless runs are always bounded */

    memset(&action, 0, sizeof(action));
    action.sa_handler = zc_on_signal;
    sigemptyset(&action.sa_mask);
    sigaction(SIGINT, &action, NULL);
    sigaction(SIGTERM, &action, NULL);
    atexit(zc_report);

    printf("POKE: Z/C or X; arrows move; Enter Start; Backslash Select; A/R shoulders; Ctrl-C quit\n");
    if (zc_headless)
        printf("POKE: headless mode, %u frame budget\n", zc_limit);
    fflush(stdout);
}

int ZCore_PokeHeadless(void)
{
    return zc_headless;
}

int ZCore_PokeAudio(void)
{
#if ENABLE_AUDIO
    return !zc_headless && !zc_no_audio;
#else
    (void)zc_no_audio;
    return 0;
#endif
}

int ZCore_PokeInit(void)
{
#ifdef POKE_ZCORE
    if (!zc_headless) {
        SDL_SetHint(SDL_HINT_VIDEODRIVER, "zcore");
        SDL_SetHint(SDL_HINT_RENDER_DRIVER, "software");
    }
#endif
    if (zc_headless)
        return SDL_Init(SDL_INIT_TIMER);
#if ENABLE_AUDIO
    if (ZCore_PokeAudio())
        return SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO);
#endif
    return SDL_Init(SDL_INIT_VIDEO);
}

int ZCore_PokeScale(void)
{
    return zc_scale;
}

void ZCore_PokeTick(void)
{
    zc_frames++;
    if (zc_frames == 1 || zc_frames % 30 == 0) {
        printf("POKE: frame %u completed; checksum=%08X\n", zc_frames, zc_checksum);
        fflush(stdout);
    }
    if (zc_limit && zc_frames >= zc_limit)
        zc_stopped = 1;
}

int ZCore_PokeQuit(void)
{
    return zc_stopped;
}

unsigned short ZCore_PokeKeys(void)
{
    unsigned i;
    unsigned short keys = 0;
    for (i = 0; i < zc_press_count; i++)
        if (zc_frames >= zc_presses[i].frame &&
            zc_frames < zc_presses[i].frame + ZC_HOLD_FRAMES)
            keys |= zc_presses[i].key;
    return keys;
}

void ZCore_PokePresent(const unsigned short *pixels, int width, int height)
{
    int i;
    unsigned hash = 2166136261u;
    size_t count = (size_t)width * (size_t)height;
    for (i = 0; i < (int)count; i++) {
        hash ^= pixels[i];
        hash *= 16777619u;
    }
    zc_checksum = hash;
}

#define ZC_W 320
#define ZC_H 200
#define ZC_FRAME_BYTES (ZC_W * ZC_H)

#ifndef ZC_VGA_DEVICE
#define ZC_VGA_DEVICE "/dev/zcore-vga"
#endif

static int      zc_vga_fd = -1;
static int      zc_lcd_fd = -1, zc_lcd_checked;
static int      zc_ready;
static uint8_t  zc_frame[ZC_FRAME_BYTES];
static uint8_t  zc_lut[65536];

/* Runtime A/B fallback: unset or 1 enables packed fill, 0 uses generic fill. */
static uint8_t zc_blit_packed;

/* Packed RGB332 for one 16bpp pixel.  Closed form of
 *   legacy_pack( legacy_convert( p ) )
 * for an RGB888 surface: the two lowest red bits, three green bits and three
 * blue bits are simply dropped.
 */
static uint8_t zc_pack555(uint16_t p)
{
    unsigned xr = p & 31u, xg = (p >> 5) & 31u, xb = (p >> 10) & 31u;
    return (uint8_t)(((xr >> 2) << 5) | (((xg >> 2) & 7u) << 2) | (xb >> 3));
}

static void zc_present_init(void)
{
    unsigned p;
    const char *envv = getenv("ZC_BLIT_PACKED");
    if (!envv || !envv[0])
        zc_blit_packed = 1;             /* default: packed body */
    else if (envv[0] == '1' && !envv[1])
        zc_blit_packed = 1;
    else if (envv[0] == '0' && !envv[1])
        zc_blit_packed = 0;
    else {
        /* Nothing has been touched yet: refuse an unlabeled state. */
        fprintf(stderr, "pokeemerald: ZC_BLIT_PACKED='%s' invalid; "
                "expected unset or a single 0 or 1\n", envv);
        exit(2);
    }
    for (p = 0; p < 65536u; p++)
        zc_lut[p] = zc_pack555((uint16_t)p);
    memset(zc_frame, 0, sizeof zc_frame); /* the border stays packed-black */
    zc_ready = 1;
}

/* Draw `width`x`height` 16bpp pixels centred in the persistent device frame.
 * No surface, no conversion, no repack: one table lookup and one byte store. */
static void zc_fill_frame_generic(const unsigned short *pixels, int width, int height)
{
    int x, y, dx = (ZC_W - width) / 2, dy = (ZC_H - height) / 2;
    for (y = 0; y < height; y++) {
        uint8_t *row;
        const unsigned short *src;
        if (y + dy < 0 || y + dy >= ZC_H) continue;
        row = zc_frame + (size_t)(y + dy) * ZC_W;
        src = pixels + (size_t)y * width;
        for (x = 0; x < width; x++)
            if (x + dx >= 0 && x + dx < ZC_W)
                row[x + dx] = zc_lut[src[x]];
    }
}

static void zc_fill_frame_packed(const unsigned short *pixels)
{
    int y, x0;
    for (y = 0; y < 160; y++) {
        uint8_t *row = zc_frame + (size_t)(y + 20) * ZC_W;
        const unsigned short *src = pixels + (size_t)y * 240;
        for (x0 = 0; x0 + 4 <= 240; x0 += 4) {
            uint32_t w32 = (uint32_t)zc_lut[src[x0 + 0]]
                         | ((uint32_t)zc_lut[src[x0 + 1]] << 8)
                         | ((uint32_t)zc_lut[src[x0 + 2]] << 16)
                         | ((uint32_t)zc_lut[src[x0 + 3]] << 24);
            /* row+40+x0 provably 4-byte aligned here; may_alias store
             * avoids a memcpy call under the target's -fno-builtin. */
            *(uint32_t __attribute__((may_alias)) *)(row + 40 + x0) = w32;
        }
    }
}

static void zc_fill_frame(const unsigned short *pixels, int width, int height)
{
    /* Word stores assume the little-endian device-byte layout; on any
     * other endianness keep the exact generic loop unconditionally. */
#if defined(__BYTE_ORDER__) && defined(__ORDER_LITTLE_ENDIAN__) && \
    (__BYTE_ORDER__ != __ORDER_LITTLE_ENDIAN__)
    zc_fill_frame_generic(pixels, width, height);
    return;
#endif
    if (zc_blit_packed && width == 240 && height == 160 &&
        ((uintptr_t)zc_frame & 3u) == 0) {
        zc_fill_frame_packed(pixels);
        return;
    }
    zc_fill_frame_generic(pixels, width, height);
}

/* Direct packed-RGB332 presentation: writes directly to /dev/zcore-vga */
int ZCore_PokeBlit(SDL_Window *window, const unsigned short *pixels, int width, int height)
{
    ssize_t written;
    (void)window;
    if (!pixels || width <= 0 || height <= 0) return -1;
    if (!zc_lcd_checked) {
        const char *display = getenv("ZCORE_DISPLAY");
        zc_lcd_checked = 1;
#ifndef ZCORE_VGA_TEST
        struct zcore_lcd_info info;
        const char *vga_path = getenv("SDL_ZCORE_VGA");
        if ((!vga_path || !*vga_path) && (!display || strcmp(display, "vga"))) {
            zc_lcd_fd = open("/dev/zcore-lcd", O_WRONLY);
            if (zc_lcd_fd >= 0 && (ioctl(zc_lcd_fd, ZCORE_LCD_GETINFO, &info) < 0 || info.id != ZCORE_LCD_ID)) {
                close(zc_lcd_fd); zc_lcd_fd = -1;
            }
        }
#endif
        if (zc_lcd_fd < 0 && display && !strcmp(display, "lcd")) return -1;
    }
    if (zc_lcd_fd >= 0) {
        struct zcore_lcd_blit b;
        int result;
        if (width > ZCORE_LCD_WIDTH || height > ZCORE_LCD_HEIGHT) return -1;
        memset(&b, 0, sizeof b);
        b.pixels = (uintptr_t)pixels;
        b.x = (ZCORE_LCD_WIDTH - width) / 2;
        b.y = (ZCORE_LCD_HEIGHT - height) / 2;
        b.width = width; b.height = height; b.pitch = width * 2;
        b.format = ZCORE_LCD_BGR555;
        do { result = ioctl(zc_lcd_fd, ZCORE_LCD_PRESENT, &b); } while (result < 0 && errno == EINTR);
        if (result == 0 && !zc_ready) {
            puts("POKE: first LCD frame written (native BGR555, direct buffer)");
            fflush(stdout);
            zc_ready = 1;
        }
        return result;
    }
    if (!zc_ready) {
        const char *path = getenv("SDL_ZCORE_VGA");
        zc_vga_fd = open(path && *path ? path : ZC_VGA_DEVICE, O_WRONLY);
        if (zc_vga_fd < 0) return -1;
        zc_present_init();
    }
    zc_fill_frame(pixels, width, height);
    do {
        written = write(zc_vga_fd, zc_frame, ZC_FRAME_BYTES);
    } while (written < 0 && errno == EINTR);
    if (written != ZC_FRAME_BYTES) return -1;
    return 0;
}
