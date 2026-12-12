/* SPDX-License-Identifier: MIT */
/*
 * Z-Core platform layer for statically recompiled Game Boy games
 * (sp00nznet/gb-recompiled).  Replaces the SDL/ImGui front end.
 *
 *   Display: /dev/zcore-lcd, 160x144 BGR555 centred on the 320x240 panel.
 *            The LCD engine converts BGR555 to RGB565 in hardware.
 *   Input:   serial-terminal keys (raw stdin) and on-screen touch buttons
 *            drawn in the 80-pixel side margins.
 *   Saves:   <cart title>.sav (and .rtc) in GB_SAVE_DIR, default ".".
 *
 * Test options: --headless, --frames N, --press F:BTN[,F:BTN...],
 * --checksum N (print a frame hash every N frames), --dump F[,F...]
 * (PPM screenshots), --profile (timing every 60 frames).
 */
#include "rom.h"
#include "gbrt.h"
#ifdef GBRT_FB16
#include "ppu.h"
#endif
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <sys/ioctl.h>
#ifdef __linux__
#include <dirent.h>
#ifdef GB_ROM_FILE
#include <zlib.h>
#endif
#include <linux/input.h>
#endif
#include "zcore_lcd.h"

#define GB_W 160
#define GB_H 144
#define LCD_X ((ZCORE_LCD_WIDTH - GB_W) / 2)
#define LCD_Y ((ZCORE_LCD_HEIGHT - GB_H) / 2)
#define RELEASE_MS 140
#define ESCAPE_MS 40
#define SAVE_CHECK_FRAMES 300

/* Joypad lines read by gbrt.c (active low). */
uint8_t g_joypad_buttons = 0xFF; /* bit0 A, bit1 B, bit2 Select, bit3 Start */
uint8_t g_joypad_dpad = 0xFF;    /* bit0 Right, bit1 Left, bit2 Up, bit3 Down */

enum { JP_A, JP_B, JP_SELECT, JP_START, JP_RIGHT, JP_LEFT, JP_UP, JP_DOWN, JP_COUNT };
static const char *const btn_names[JP_COUNT] = {
    "a", "b", "select", "start", "right", "left", "up", "down"
};

static volatile sig_atomic_t quit_requested;
static const char *save_dir = ".";
static int lcd_fd = -1;
#ifndef GBRT_FB16
static uint16_t frame555[GB_W * GB_H];
#endif

/* ------------------------------------------------------------------ time */
static uint64_t now_us(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000u + ts.tv_nsec / 1000u;
}

static int passed(uint32_t now, uint32_t deadline) { return (int32_t)(now - deadline) >= 0; }

/* ----------------------------------------------------------------- input */
static uint8_t key_held[JP_COUNT];
static uint32_t key_release_at[JP_COUNT];
static uint8_t touch_btn_mask; /* bit per BTN_*, from the touchscreen */
static uint8_t script_mask;    /* from --press */
static int term_fd = -1, term_flags = -1, term_saved;
static struct termios term_orig;
static int escape_state;
static uint32_t escape_at;

static void key_press(int btn, uint32_t now)
{
    if (btn < 0) return;
    key_held[btn] = 1;
    key_release_at[btn] = now + RELEASE_MS;
}

static void term_byte(uint8_t ch, uint32_t now)
{
    if (escape_state == 1) {
        if (ch == '[' || ch == 'O') { escape_state = 2; escape_at = now + ESCAPE_MS; return; }
        escape_state = 0; /* bare ESC: ignored */
    } else if (escape_state == 2) {
        escape_state = 0;
        switch (ch) {
        case 'A': key_press(JP_UP, now); return;
        case 'B': key_press(JP_DOWN, now); return;
        case 'C': key_press(JP_RIGHT, now); return;
        case 'D': key_press(JP_LEFT, now); return;
        default: return;
        }
    }
    switch (ch) {
    case 27: escape_state = 1; escape_at = now + ESCAPE_MS; return;
    case 3: quit_requested = 1; return;
    case 'z': case 'Z': case 'c': case 'C': key_press(JP_A, now); return;
    case 'x': case 'X': key_press(JP_B, now); return;
    case '\r': case '\n': key_press(JP_START, now); return;
    case '\t': case '\\': case 8: case 127: key_press(JP_SELECT, now); return;
    case 'w': case 'W': key_press(JP_UP, now); return;
    case 's': case 'S': key_press(JP_DOWN, now); return;
    case 'a': case 'A': key_press(JP_LEFT, now); return;
    case 'd': case 'D': key_press(JP_RIGHT, now); return;
    default: return;
    }
}

static void term_open(void)
{
    struct termios raw;
    term_fd = dup(STDIN_FILENO);
    if (term_fd < 0) return;
    term_flags = fcntl(term_fd, F_GETFL);
    if (term_flags >= 0) fcntl(term_fd, F_SETFL, term_flags | O_NONBLOCK);
    if (tcgetattr(term_fd, &term_orig) == 0) {
        raw = term_orig;
        raw.c_iflag &= ~(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL | IXON);
        raw.c_lflag &= ~(ECHO | ECHONL | ICANON | ISIG | IEXTEN);
        raw.c_cflag = (raw.c_cflag & ~(CSIZE | PARENB)) | CS8;
        raw.c_cc[VMIN] = 0;
        raw.c_cc[VTIME] = 0;
        if (tcsetattr(term_fd, TCSANOW, &raw) == 0) term_saved = 1;
    }
}

static void term_close(void)
{
    if (term_fd < 0) return;
    if (term_saved) tcsetattr(term_fd, TCSANOW, &term_orig);
    if (term_flags >= 0) fcntl(term_fd, F_SETFL, term_flags);
    close(term_fd);
    term_fd = -1;
}

static void term_poll(uint32_t now)
{
    uint8_t buf[64];
    ssize_t n;
    int batch;
    if (term_fd < 0) return;
    for (batch = 0; batch < 4; batch++) {
        n = read(term_fd, buf, sizeof(buf));
        if (n <= 0) break;
        for (ssize_t i = 0; i < n; i++) term_byte(buf[i], now);
    }
    if (escape_state && passed(now, escape_at)) escape_state = 0;
}

/* ----------------------------------------------------------- touch input */
/* On-screen buttons in panel coordinates.  The game occupies x 80..239,
 * y 48..191; the D-pad sits in the left margin, A/B on the right, and
 * Select/Start below the game. */
struct touch_button { int btn; int x, y, w, h; uint16_t color; };
static const struct touch_button touch_buttons[] = {
    { JP_UP,     24,  64, 32, 36, 0x7bef },
    { JP_LEFT,    0, 100, 28, 36, 0x7bef },
    { JP_RIGHT,  52, 100, 28, 36, 0x7bef },
    { JP_DOWN,   24, 136, 32, 36, 0x7bef },
    { JP_A,     264,  76, 48, 44, 0xc000 },
    { JP_B,     248, 128, 48, 44, 0x8000 },
    { JP_SELECT, 96, 200, 56, 32, 0x528a },
    { JP_START, 168, 200, 56, 32, 0x528a },
};
#define TOUCH_BUTTONS (int)(sizeof(touch_buttons) / sizeof(touch_buttons[0]))

static int touch_fd = -1;
static int touch_x, touch_y, touch_down, touch_dropped;
static int touch_xmin, touch_xmax, touch_ymin, touch_ymax;

#ifdef __linux__
static int touch_try(const char *path)
{
    struct input_absinfo ax, ay;
    unsigned long keys[(KEY_MAX + 8 * sizeof(unsigned long)) / (8 * sizeof(unsigned long))];
    int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return 0;
    memset(keys, 0, sizeof(keys));
    if (ioctl(fd, EVIOCGABS(ABS_X), &ax) < 0 || ioctl(fd, EVIOCGABS(ABS_Y), &ay) < 0 ||
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keys)), keys) < 0 ||
        !(keys[BTN_TOUCH / (8 * sizeof(unsigned long))] &
          (1UL << (BTN_TOUCH % (8 * sizeof(unsigned long))))) ||
        ax.maximum <= ax.minimum || ay.maximum <= ay.minimum) {
        close(fd);
        return 0;
    }
    touch_xmin = ax.minimum; touch_xmax = ax.maximum;
    touch_ymin = ay.minimum; touch_ymax = ay.maximum;
    touch_x = ax.value; touch_y = ay.value;
    touch_fd = fd;
    return 1;
}

static void touch_open(void)
{
    const char *path = getenv("ZCORE_TOUCH");
    DIR *dir;
    struct dirent *e;
    if (path && *path) {
        if (strcmp(path, "none") != 0) touch_try(path);
        return;
    }
    if (!(dir = opendir("/dev/input"))) return;
    while ((e = readdir(dir))) {
        char p[280];
        if (strncmp(e->d_name, "event", 5) != 0) continue;
        snprintf(p, sizeof(p), "/dev/input/%s", e->d_name);
        if (touch_try(p)) break;
    }
    closedir(dir);
}

static uint8_t touch_hit(void)
{
    int px, py;
    if (!touch_down) return 0;
    px = (touch_x - touch_xmin) * (ZCORE_LCD_WIDTH - 1) / (touch_xmax - touch_xmin);
    py = (touch_y - touch_ymin) * (ZCORE_LCD_HEIGHT - 1) / (touch_ymax - touch_ymin);
    for (int i = 0; i < TOUCH_BUTTONS; i++) {
        const struct touch_button *b = &touch_buttons[i];
        if (px >= b->x && px < b->x + b->w && py >= b->y && py < b->y + b->h)
            return (uint8_t)(1u << b->btn);
    }
    return 0;
}

static void touch_poll(void)
{
    struct input_event ev[32];
    ssize_t n;
    if (touch_fd < 0) return;
    while ((n = read(touch_fd, ev, sizeof(ev))) > 0) {
        for (int i = 0; i < (int)(n / sizeof(ev[0])); i++) {
            const struct input_event *e = &ev[i];
            if (e->type == EV_SYN && e->code == SYN_DROPPED) { touch_dropped = 1; continue; }
            if (e->type == EV_SYN && e->code == SYN_REPORT) {
                if (touch_dropped) {
                    struct input_absinfo a;
                    unsigned long k[(KEY_MAX + 8 * sizeof(unsigned long)) / (8 * sizeof(unsigned long))];
                    touch_dropped = 0;
                    if (ioctl(touch_fd, EVIOCGABS(ABS_X), &a) == 0) touch_x = a.value;
                    if (ioctl(touch_fd, EVIOCGABS(ABS_Y), &a) == 0) touch_y = a.value;
                    memset(k, 0, sizeof(k));
                    if (ioctl(touch_fd, EVIOCGKEY(sizeof(k)), k) == 0)
                        touch_down = !!(k[BTN_TOUCH / (8 * sizeof(unsigned long))] &
                                        (1UL << (BTN_TOUCH % (8 * sizeof(unsigned long)))));
                }
                touch_btn_mask = touch_hit();
                continue;
            }
            if (touch_dropped) continue;
            if (e->type == EV_ABS && e->code == ABS_X) touch_x = e->value;
            else if (e->type == EV_ABS && e->code == ABS_Y) touch_y = e->value;
            else if (e->type == EV_KEY && e->code == BTN_TOUCH) touch_down = !!e->value;
        }
    }
}
#else
static void touch_open(void) {}
static void touch_poll(void) {}
#endif

static void touch_close(void)
{
    if (touch_fd >= 0) close(touch_fd);
    touch_fd = -1;
}

static void input_update(uint32_t now)
{
    uint8_t mask;
    term_poll(now);
    touch_poll();
    mask = touch_btn_mask | script_mask;
    for (int i = 0; i < JP_COUNT; i++) {
        if (key_held[i] && passed(now, key_release_at[i])) key_held[i] = 0;
        if (key_held[i]) mask |= (uint8_t)(1u << i);
    }
    g_joypad_buttons = (uint8_t)(0xF0 | (~mask & 0x0F));
    g_joypad_dpad = (uint8_t)(0xF0 | (~(mask >> 4) & 0x0F));
}

/* --------------------------------------------------------------- display */
static int lcd_ioctl(unsigned long req, void *arg)
{
    int r;
    do { r = ioctl(lcd_fd, req, arg); } while (r < 0 && errno == EINTR);
    return r;
}

static void lcd_fill(int x, int y, int w, int h, uint16_t rgb565)
{
    struct zcore_lcd_fill f = { (uint32_t)x, (uint32_t)y, (uint32_t)w, (uint32_t)h, rgb565 };
    lcd_ioctl(ZCORE_LCD_FILL, &f);
}

static int lcd_open(void)
{
    struct zcore_lcd_info info;
    lcd_fd = open("/dev/zcore-lcd", O_WRONLY | O_CLOEXEC);
    if (lcd_fd < 0) {
        fprintf(stderr, "gb: /dev/zcore-lcd: %s\n", strerror(errno));
        return 0;
    }
    if (lcd_ioctl(ZCORE_LCD_GETINFO, &info) < 0 || info.id != ZCORE_LCD_ID ||
        !(info.formats & (1u << ZCORE_LCD_BGR555))) {
        fprintf(stderr, "gb: LCD lacks BGR555 support\n");
        close(lcd_fd);
        lcd_fd = -1;
        return 0;
    }
    lcd_fill(0, 0, ZCORE_LCD_WIDTH, ZCORE_LCD_HEIGHT, 0x0000);
    if (touch_fd >= 0)
        for (int i = 0; i < TOUCH_BUTTONS; i++) {
            const struct touch_button *b = &touch_buttons[i];
            lcd_fill(b->x + 2, b->y + 2, b->w - 4, b->h - 4, b->color);
        }
    return 1;
}

/* PRESENT is synchronous and the LCD bus moves about 1.8 Mpixel/s, so a
 * full 160x144 frame costs ~13 ms.  The Z-Core PPU reports the band of rows
 * whose pixels changed since the last present; only that band is sent.
 * (Comparing against a shadow copy costs more than sending: the caches have
 * one-word lines.) */
static int lcd_present(GBContext *ctx, const uint16_t *px)
{
    struct zcore_lcd_blit b;
    int y0 = 0, y1 = GB_H - 1;
#ifdef GBRT_FB16
    GBPPU *ppu = (GBPPU *)ctx->ppu;
    if (ppu->dirty_lo > ppu->dirty_hi) return 1;
    y0 = ppu->dirty_lo;
    y1 = ppu->dirty_hi;
#else
    (void)ctx;
#endif
    memset(&b, 0, sizeof(b));
    b.pixels = (uintptr_t)(px + y0 * GB_W);
    b.x = LCD_X; b.y = LCD_Y + y0; b.width = GB_W; b.height = y1 - y0 + 1;
    b.pitch = GB_W * 2; b.format = ZCORE_LCD_BGR555;
    if (lcd_ioctl(ZCORE_LCD_PRESENT, &b) < 0) {
        fprintf(stderr, "gb: LCD present: %s\n", strerror(errno));
        return 0;
    }
#ifdef GBRT_FB16
    ppu->dirty_lo = 255;
    ppu->dirty_hi = 0;
#endif
    return 1;
}

#ifdef GBRT_FB16
/* --check-present (headless test): apply the same dirty bands lcd_present
 * would send to a simulated LCD and report any frame where it differs from
 * the framebuffer. */
static uint16_t *shadow_lcd;
static unsigned present_mismatches;
static void check_present(GBContext *ctx, const uint16_t *px, unsigned frame)
{
    GBPPU *ppu = (GBPPU *)ctx->ppu;
    int lo = -1, hi = -1;
    if (!shadow_lcd && !(shadow_lcd = calloc(GB_W * GB_H, sizeof(uint16_t)))) return;
    if (ppu->dirty_lo <= ppu->dirty_hi) {
        memcpy(shadow_lcd + ppu->dirty_lo * GB_W, px + ppu->dirty_lo * GB_W,
               (size_t)(ppu->dirty_hi - ppu->dirty_lo + 1) * GB_W * sizeof(uint16_t));
        ppu->dirty_lo = 255;
        ppu->dirty_hi = 0;
    }
    for (int y = 0; y < GB_H; y++)
        if (memcmp(shadow_lcd + y * GB_W, px + y * GB_W, GB_W * sizeof(uint16_t))) {
            if (lo < 0) lo = y;
            hi = y;
        }
    if (lo >= 0 && present_mismatches++ < 20)
        printf("present mismatch frame %u rows %d-%d\n", frame, lo, hi);
}
#endif

/* The Z-Core runtime PPU renders BGR555 directly (GBRT_FB16); the upstream
 * runtime renders ARGB8888, converted here so both hash identically. */
#ifdef GBRT_FB16
static const uint16_t *frame_pixels(GBContext *ctx) { return gb_get_framebuffer16(ctx); }
#else
static const uint16_t *frame_pixels(GBContext *ctx)
{
    const uint32_t *fb = gb_get_framebuffer(ctx);
    if (!fb) return NULL;
    for (int i = 0; i < GB_W * GB_H; i++) {
        uint32_t p = fb[i];
        frame555[i] = (uint16_t)(((p >> 19) & 0x1f) | ((p >> 6) & 0x3e0) | ((p << 7) & 0x7c00));
    }
    return frame555;
}
#endif

static uint32_t frame_hash(const uint16_t *px)
{
    uint32_t h = 2166136261u;
    for (int i = 0; i < GB_W * GB_H; i++) { h ^= px[i] & 0x7fff; h *= 16777619u; }
    return h;
}

static void dump_ppm(const uint16_t *px, unsigned frame)
{
    char name[64];
    FILE *f;
    snprintf(name, sizeof(name), "frame_%05u.ppm", frame);
    if (!(f = fopen(name, "wb"))) return;
    fprintf(f, "P6\n%d %d\n255\n", GB_W, GB_H);
    for (int i = 0; i < GB_W * GB_H; i++) {
        unsigned r = px[i] & 31, g = (px[i] >> 5) & 31, b = (px[i] >> 10) & 31;
        uint8_t rgb[3] = { (uint8_t)(r << 3 | r >> 2), (uint8_t)(g << 3 | g >> 2), (uint8_t)(b << 3 | b >> 2) };
        fwrite(rgb, 1, 3, f);
    }
    fclose(f);
}

/* ----------------------------------------------------------------- saves */
static void save_path(char *out, size_t n, const char *title, const char *ext)
{
    snprintf(out, n, "%s/%s.%s", save_dir, title, ext);
}

static bool load_file(const char *title, const char *ext, void *data, size_t size)
{
    char path[512];
    FILE *f;
    size_t got;
    save_path(path, sizeof(path), title, ext);
    if (!(f = fopen(path, "rb"))) return false;
    got = fread(data, 1, size, f);
    fclose(f);
    return got == size;
}

static bool store_file(const char *title, const char *ext, const void *data, size_t size)
{
    char path[512], tmp[520];
    FILE *f;
    bool ok;
    save_path(path, sizeof(path), title, ext);
    snprintf(tmp, sizeof(tmp), "%s.tmp", path);
    if (!(f = fopen(tmp, "wb"))) return false;
    ok = fwrite(data, 1, size, f) == size;
    ok = (fclose(f) == 0) && ok;
    if (ok) ok = rename(tmp, path) == 0;
    if (!ok) { unlink(tmp); fprintf(stderr, "gb: cannot write %s\n", path); }
    return ok;
}

static bool cb_load_ram(GBContext *c, const char *t, void *d, size_t s) { (void)c; return load_file(t, "sav", d, s); }
static bool cb_save_ram(GBContext *c, const char *t, const void *d, size_t s) { (void)c; return store_file(t, "sav", d, s); }
static bool cb_load_rtc(GBContext *c, const char *t, void *d, size_t s) { (void)c; return load_file(t, "rtc", d, s); }
static bool cb_save_rtc(GBContext *c, const char *t, const void *d, size_t s) { (void)c; return store_file(t, "rtc", d, s); }

static uint32_t eram_hash(const GBContext *ctx)
{
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < ctx->eram_size; i++) { h ^= ctx->eram[i]; h *= 16777619u; }
    return h;
}

/* ------------------------------------------------------------- scripting */
#define MAX_PRESS 1024
#define PRESS_FRAMES 6
static struct { unsigned frame; int btn; } presses[MAX_PRESS];
static int press_count;

static int parse_presses(const char *spec)
{
    char *copy = strdup(spec), *tok, *save = NULL;
    if (!copy) return 0;
    for (tok = strtok_r(copy, ",", &save); tok; tok = strtok_r(NULL, ",", &save)) {
        char *colon = strchr(tok, ':');
        int btn = -1;
        if (!colon || press_count >= MAX_PRESS) { free(copy); return 0; }
        *colon = 0;
        for (int i = 0; i < JP_COUNT; i++) if (!strcmp(colon + 1, btn_names[i])) btn = i;
        if (btn < 0) { free(copy); return 0; }
        presses[press_count].frame = (unsigned)strtoul(tok, NULL, 10);
        presses[press_count].btn = btn;
        press_count++;
    }
    free(copy);
    return 1;
}

/* --random: deterministic pseudo-random play for coverage traces.  Picks a
 * button (mostly A and the D-pad); directions are held 4-67 frames so the
 * player walks between rooms, buttons 6 frames; then a short gap. */
static uint32_t random_state;
static uint8_t random_mask;
static unsigned random_next;

static uint32_t random_u32(void)
{
    random_state ^= random_state << 13;
    random_state ^= random_state >> 17;
    random_state ^= random_state << 5;
    return random_state;
}

static void random_update(unsigned frame)
{
    static const uint8_t pick[16] = {
        JP_A, JP_A, JP_A, JP_A, JP_B, JP_START, JP_SELECT, JP_UP,
        JP_UP, JP_DOWN, JP_DOWN, JP_LEFT, JP_LEFT, JP_RIGHT, JP_RIGHT, JP_A
    };
    uint32_t r;
    int btn;
    if (!random_state || frame < random_next) return;
    if (random_mask) {               /* release, short gap */
        random_mask = 0;
        random_next = frame + 2;
        return;
    }
    r = random_u32();
    btn = pick[r & 15];
    /* Start/Select are rare: re-roll them to A half of the time. */
    if ((btn == JP_START || btn == JP_SELECT) && (r & 0x100)) btn = JP_A;
    random_mask = (uint8_t)(1u << btn);
    random_next = frame + (btn >= JP_RIGHT ? 4 + ((r >> 9) & 63) : 6);
}

static void script_update(unsigned frame)
{
    random_update(frame);
    script_mask = random_mask;
    for (int i = 0; i < press_count; i++)
        if (frame >= presses[i].frame && frame < presses[i].frame + PRESS_FRAMES)
            script_mask |= (uint8_t)(1u << presses[i].btn);
}

static int in_list(const char *list, unsigned frame)
{
    char buf[16];
    const char *p = list;
    if (!list) return 0;
    snprintf(buf, sizeof(buf), "%u", frame);
    while (*p) {
        size_t n = strcspn(p, ",");
        if (n == strlen(buf) && !strncmp(p, buf, n)) return 1;
        p += n;
        if (*p == ',') p++;
    }
    return 0;
}

/* -------------------------------------------------------------- ROM file */
#ifdef GB_ROM_FILE
/* The ROM is read from a file into its own heap block instead of being
 * linked in, keeping the executable's single contiguous no-MMU allocation
 * one power-of-two size smaller.  The generated code must match the ROM it
 * was recompiled from, so size and header checksums are checked against
 * values recorded at build time (GB_ROM_SIZE, GB_ROM_CHECKSUM). */
const uint8_t rom_data[1]; /* satisfies the unused generated rom_init() */

/* The installed ROM is gzip-compressed to keep the RAM-held initramfs small;
 * gzread also reads an uncompressed file unchanged. */
static int load_rom_file(GBContext *ctx, const char *path)
{
    gzFile f = gzopen(path, "rb");
    uint8_t *buf;
    size_t got = 0;
    int n;
    uint16_t sum = 0, header;
    if (!f) { fprintf(stderr, "gb: %s: %s\n", path, strerror(errno)); return 0; }
    buf = malloc(GB_ROM_SIZE + 1);
    if (!buf) { gzclose(f); fprintf(stderr, "gb: no memory for ROM\n"); return 0; }
    while (got < GB_ROM_SIZE + 1 && (n = gzread(f, buf + got, (unsigned)(GB_ROM_SIZE + 1 - got))) > 0)
        got += (size_t)n;
    gzclose(f);
    if (got != GB_ROM_SIZE) {
        fprintf(stderr, "gb: %s: expected %u bytes, got %zu\n", path, (unsigned)GB_ROM_SIZE, got);
        free(buf);
        return 0;
    }
    for (size_t i = 0; i < GB_ROM_SIZE; i++)
        if (i != 0x14e && i != 0x14f) sum = (uint16_t)(sum + buf[i]);
    header = (uint16_t)(buf[0x14e] << 8 | buf[0x14f]);
    if (header != GB_ROM_CHECKSUM || sum != header) {
        fprintf(stderr, "gb: %s does not match this build (checksum %04x, expected %04x)\n",
                path, sum, (unsigned)GB_ROM_CHECKSUM);
        free(buf);
        return 0;
    }
    if (!gb_context_adopt_rom(ctx, buf, GB_ROM_SIZE)) { free(buf); return 0; }
    ctx->mbc_type = buf[0x147];
    return 1;
}
#endif

/* ------------------------------------------------------------------ main */
static void on_signal(int sig) { (void)sig; quit_requested = 1; }

static void usage(const char *argv0)
{
    fprintf(stderr,
        "usage: %s [--headless] [--frames N] [--press F:BTN,...] [--checksum N]\n"
        "          [--dump F,...] [--profile] [--fps N] [--frameskip N] [--trace-entries FILE]\n"
        "          [--random SEED] [--rom FILE]\n"
        "keys: arrows/WASD move, Z/C = A, X = B, Enter = Start, Tab/\\ = Select, Ctrl-C quits\n",
        argv0);
}

int main(int argc, char **argv)
{
    unsigned max_frames = 0, checksum_every = 0, frame = 0, target_fps = 60, frameskip = 0;
    int headless = 0, profile = 0, check_lcd = 0;
    const char *dump = NULL, *rom_path = NULL;
    GBPlatformCallbacks cb;
    GBContext *ctx;
    uint32_t saved_hash = 0;
    uint64_t t_game = 0, t_present = 0, t_wait = 0, t_window = 0, frame_start;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--headless")) headless = 1;
        else if (!strcmp(argv[i], "--profile")) profile = 1;
        else if (!strcmp(argv[i], "--check-present")) check_lcd = 1;
        else if (!strcmp(argv[i], "--frames") && i + 1 < argc) max_frames = (unsigned)strtoul(argv[++i], NULL, 10);
        else if (!strcmp(argv[i], "--checksum") && i + 1 < argc) checksum_every = (unsigned)strtoul(argv[++i], NULL, 10);
        else if (!strcmp(argv[i], "--frameskip") && i + 1 < argc) frameskip = (unsigned)strtoul(argv[++i], NULL, 10);
        else if (!strcmp(argv[i], "--fps") && i + 1 < argc) target_fps = (unsigned)strtoul(argv[++i], NULL, 10);
        else if (!strcmp(argv[i], "--dump") && i + 1 < argc) dump = argv[++i];
        else if (!strcmp(argv[i], "--rom") && i + 1 < argc) rom_path = argv[++i];
        else if (!strcmp(argv[i], "--random") && i + 1 < argc) random_state = (uint32_t)strtoul(argv[++i], NULL, 10) | 1;
        else if (!strcmp(argv[i], "--trace-entries") && i + 1 < argc) gbrt_set_trace_file(argv[++i]);
        else if (!strcmp(argv[i], "--press") && i + 1 < argc) {
            if (!parse_presses(argv[++i])) { fprintf(stderr, "gb: bad --press list\n"); return 2; }
        } else { usage(argv[0]); return 2; }
    }
    if (getenv("GB_SAVE_DIR") && *getenv("GB_SAVE_DIR")) save_dir = getenv("GB_SAVE_DIR");

    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);

    {
        GBConfig cfg;
        memset(&cfg, 0, sizeof(cfg));
        cfg.model = GB_MODEL_CGB;
        cfg.speed_percent = 100;
        ctx = gb_context_create(&cfg);
    }
    if (!ctx) { fprintf(stderr, "gb: cannot create context\n"); return 1; }
    memset(&cb, 0, sizeof(cb));
    cb.load_battery_ram = cb_load_ram;
    cb.save_battery_ram = cb_save_ram;
    cb.load_rtc_state = cb_load_rtc;
    cb.save_rtc_state = cb_save_rtc;
    gb_set_platform_callbacks(ctx, &cb);
#ifdef GB_ROM_FILE
    if (!rom_path) rom_path = getenv("GB_ROM");
    if (!rom_path || !*rom_path) rom_path = GB_ROM_FILE;
    if (!load_rom_file(ctx, rom_path)) { gb_context_destroy(ctx); return 1; }
#else
    rom_init(ctx);
#endif
    if (ctx->eram) saved_hash = eram_hash(ctx);

    if (!headless) {
        touch_open();
        if (!lcd_open()) { touch_close(); gb_context_destroy(ctx); return 1; }
        term_open();
    }
    fprintf(stderr, "gb: running%s%s\n", headless ? " headless" : " on LCD",
            touch_fd >= 0 ? " with touch buttons" : "");

    frame_start = now_us();
    while (!quit_requested && (!max_frames || frame < max_frames)) {
        uint64_t t0 = now_us(), t1, t2;
        int draw = !frameskip || frame % (frameskip + 1) == 0 ||
                   (checksum_every && frame % checksum_every == 0) || (dump && in_list(dump, frame));
        script_update(frame);
        input_update((uint32_t)(t0 / 1000));
#ifdef GBRT_FB16
        gb_set_render_enabled(ctx, draw);
#endif
        gb_run_frame(ctx);
        t1 = now_us();
        const uint16_t *fb = draw ? frame_pixels(ctx) : NULL;
        if (fb) {
            if (checksum_every && frame % checksum_every == 0)
                printf("frame %u checksum %08x\n", frame, frame_hash(fb));
            if (dump && in_list(dump, frame)) dump_ppm(fb, frame);
            if (!headless && !lcd_present(ctx, fb)) break;
#ifdef GBRT_FB16
            if (headless && check_lcd) check_present(ctx, fb, frame);
#endif
        }
        gb_reset_frame(ctx);
        ctx->stopped = 0;
        t2 = now_us();
        frame++;
        if (ctx->eram && frame % SAVE_CHECK_FRAMES == 0) {
            uint32_t h = eram_hash(ctx);
            if (h != saved_hash && gb_context_save_ram(ctx)) saved_hash = h;
        }
        /* Pace to the Game Boy's ~59.7 Hz when running ahead. */
        if (!headless && target_fps) {
            uint64_t due = frame_start + (uint64_t)frame * 1000000u / target_fps, now = now_us();
            if (now < due) { usleep((useconds_t)(due - now)); t_wait += due - now; }
            else if (now - due > 250000) frame_start = now - (uint64_t)frame * 1000000u / target_fps;
        }
        t_game += t1 - t0;
        t_present += t2 - t1;
        if (profile && frame % 60 == 0) {
            uint64_t now = now_us();
            fprintf(stderr, "gb: frame %u: game %.2f ms, present %.2f ms, idle %.2f ms, %.1f fps\n",
                    frame, t_game / 60000.0, t_present / 60000.0, t_wait / 60000.0,
                    t_window ? 60e6 / (double)(now - t_window) : 0.0);
            t_window = now;
            t_game = t_present = t_wait = 0;
#ifdef GBRT_FB16
            {
                GBPPU *ppu = (GBPPU *)ctx->ppu;
                uint32_t all = ppu->lines_rendered + ppu->lines_cached;
                if (all) fprintf(stderr, "gb: lines reused %u%%\n", (unsigned)(100ull * ppu->lines_cached / all));
                ppu->lines_rendered = ppu->lines_cached = 0;
            }
#endif
        }
    }

    if (ctx->eram && eram_hash(ctx) != saved_hash) gb_context_save_ram(ctx);
    term_close();
    touch_close();
    if (lcd_fd >= 0) close(lcd_fd);
    fprintf(stderr, "gb: stopped after %u frames\n", frame);
    gb_context_destroy(ctx);
    return 0;
}
