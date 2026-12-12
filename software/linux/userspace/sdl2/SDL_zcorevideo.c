/* SPDX-License-Identifier: Zlib */
#include "../../SDL_internal.h"
#ifdef SDL_VIDEO_DRIVER_ZCORE
#include "../SDL_sysvideo.h"
#include "../../events/SDL_keyboard_c.h"
#include "SDL_timer.h"
#include <errno.h>
#include <fcntl.h>
#include <termios.h>
#include <unistd.h>
#include <stdint.h>
#include <sys/ioctl.h>
#include "zcore_lcd.h"
#include "zcore_touch_input.h"

#define WIDTH 320
#define HEIGHT 200
#define LCD_HEIGHT 240 /* full-panel window, LCD only; 320x200 stays the default */
#define FRAME_BYTES (WIDTH * HEIGHT)
#define RELEASE_MS 140
#define ESCAPE_MS 40

typedef struct {
    int vga, input, input_flags;
    SDL_bool lcd;
    SDL_bool flags_saved, terminal_saved;
    struct termios terminal;
    SDL_Window *window;
    int top; /* LCD row of window row 0 */
    Uint8 *frame;
    Uint32 release_at[SDL_NUM_SCANCODES];
    Uint8 held[SDL_NUM_SCANCODES];
    int escape_state;
    Uint32 escape_at;
    int touch_fd;
    struct zcore_touch_input touch;
} ZCoreData;

#include "zcore_evdev.h"

static void ZCORE_VideoQuit(_THIS)
{
    ZCoreData *data = _this->driverdata;
    ZCORE_CloseTouch(data);
    SDL_zeroa(data->held);
    if (data->terminal_saved) tcsetattr(data->input, TCSANOW, &data->terminal);
    if (data->flags_saved) fcntl(data->input, F_SETFL, data->input_flags);
    if (data->input >= 0) close(data->input);
    if (data->vga >= 0) close(data->vga);
    data->input = data->vga = -1;
    data->terminal_saved = data->flags_saved = SDL_FALSE;
    SDL_free(data->frame);
    data->frame = NULL;
    data->window = NULL;
    data->escape_state = 0;
}

static int ZCORE_VideoInit(_THIS)
{
    ZCoreData *data = _this->driverdata;
    SDL_DisplayMode mode;
    struct termios raw;
    const char *path = SDL_getenv("SDL_ZCORE_VGA");
    const char *display = SDL_getenv("ZCORE_DISPLAY");
    struct zcore_lcd_info info;
    data->lcd = SDL_FALSE;
    if ((!path || !*path) && (!display || SDL_strcmp(display, "vga") != 0)) {
        data->vga = open("/dev/zcore-lcd", O_WRONLY);
        if (data->vga >= 0) {
            if (ioctl(data->vga, ZCORE_LCD_GETINFO, &info) == 0 && info.id == ZCORE_LCD_ID)
                data->lcd = SDL_TRUE;
            else { close(data->vga); data->vga = -1; }
        }
        if (!data->lcd && display && SDL_strcmp(display, "lcd") == 0)
            return SDL_SetError("Z-Core LCD unavailable: %s", strerror(errno));
    }
    if (!data->lcd) data->vga = open(path && *path ? path : "/dev/zcore-vga", O_WRONLY);
    if (data->vga < 0) return SDL_SetError("Z-Core display open: %s", strerror(errno));
    data->frame = data->lcd ? NULL : SDL_malloc(FRAME_BYTES);
    if (!data->lcd && !data->frame) {
        ZCORE_VideoQuit(_this);
        return SDL_OutOfMemory();
    }
    data->input = dup(STDIN_FILENO);
    if (data->input < 0 || (data->input_flags = fcntl(data->input, F_GETFL)) < 0) goto input_error;
    data->flags_saved = SDL_TRUE;
    if (fcntl(data->input, F_SETFL, data->input_flags | O_NONBLOCK) < 0) goto input_error;
    if (tcgetattr(data->input, &data->terminal) == 0) {
        raw = data->terminal;
        raw.c_iflag &= ~(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL | IXON);
        raw.c_lflag &= ~(ECHO | ECHONL | ICANON | ISIG | IEXTEN);
        raw.c_cflag = (raw.c_cflag & ~(CSIZE | PARENB)) | CS8;
        raw.c_cc[VMIN] = 0;
        raw.c_cc[VTIME] = 0;
        if (tcsetattr(data->input, TCSANOW, &raw) < 0) goto input_error;
        data->terminal_saved = SDL_TRUE;
    } else if (errno != ENOTTY) {
        goto input_error;
    }
    SDL_zero(mode);
    mode.format = data->lcd ? SDL_PIXELFORMAT_RGB565 : SDL_PIXELFORMAT_RGB888;
    mode.w = WIDTH;
    mode.h = HEIGHT;
    /* Scanout refresh does not promise this software rendering rate. */
    mode.refresh_rate = 60;
    if (SDL_AddBasicVideoDisplay(&mode) < 0) {
        ZCORE_VideoQuit(_this);
        return -1;
    }
    SDL_AddDisplayMode(&_this->displays[0], &mode);
    if (data->lcd) {
        mode.h = LCD_HEIGHT;
        SDL_AddDisplayMode(&_this->displays[0], &mode);
    }
    ZCORE_OpenTouch(data);
    return 0;
input_error:
    {
        int saved_errno = errno;
        ZCORE_VideoQuit(_this);
        return SDL_SetError("Z-Core input setup: %s", strerror(saved_errno));
    }
}

static int ZCORE_CreateWindow(_THIS, SDL_Window *window)
{
    ZCoreData *data = _this->driverdata;
    if (data->window) return SDL_SetError("Z-Core supports one window");
    if (window->w != WIDTH || (window->h != HEIGHT && !(data->lcd && window->h == LCD_HEIGHT)))
        return SDL_SetError(data->lcd ? "Z-Core LCD requires a 320x200 or 320x240 window"
                                      : "Z-Core requires a 320x200 window");
    if (window->flags & SDL_WINDOW_RESIZABLE)
        return SDL_SetError("Z-Core window cannot be resized");
    data->window = window;
    data->top = data->lcd ? (LCD_HEIGHT - window->h) / 2 : 0;
    /* VGA output keeps the legacy mapping: the centered 200-row band of the panel. */
    data->touch.view_top = data->lcd ? data->top : 20;
    data->touch.view_height = window->h;
    SDL_SetKeyboardFocus(window);
    return 0;
}

static void ZCORE_DestroyWindow(_THIS, SDL_Window *window)
{
    ZCoreData *data = _this->driverdata;
    if (data->window == window) {
        if (data->touch.active) {
            SDL_SendTouch(ZCORE_TOUCH_ID, 1, window, SDL_FALSE,
                          data->touch.last_x, data->touch.last_y, 0);
            data->touch.active = 0;
            data->touch.blocked = 1;
        }
        SDL_SetKeyboardFocus(NULL);
        data->window = NULL;
    }
}

static int ZCORE_SetDisplayMode(_THIS, SDL_VideoDisplay *display, SDL_DisplayMode *mode)
{
    ZCoreData *data = _this->driverdata;
    (void)display;
    if (mode->w != WIDTH || (mode->h != HEIGHT && !(data->lcd && mode->h == LCD_HEIGHT)))
        return SDL_SetError("Z-Core display mode is fixed at 320x200");
    return 0;
}

static void ZCORE_DestroyFramebuffer(_THIS, SDL_Window *window)
{
    (void)_this;
    SDL_FreeSurface(SDL_SetWindowData(window, "zcore.surface", NULL));
}

static int ZCORE_CreateFramebuffer(_THIS, SDL_Window *window, Uint32 *format, void **pixels, int *pitch)
{
    SDL_Surface *surface;
    ZCoreData *data = _this->driverdata;
    if (window->w != WIDTH || (window->h != HEIGHT && !(data->lcd && window->h == LCD_HEIGHT)))
        return SDL_SetError("Z-Core framebuffer is fixed at 320x200");
    ZCORE_DestroyFramebuffer(_this, window);
    surface = SDL_CreateRGBSurfaceWithFormat(0, WIDTH, window->h, data->lcd ? 16 : 32,
        data->lcd ? SDL_PIXELFORMAT_RGB565 : SDL_PIXELFORMAT_RGB888);
    if (!surface) return -1;
    SDL_SetWindowData(window, "zcore.surface", surface);
    *format = surface->format->format;
    *pixels = surface->pixels;
    *pitch = surface->pitch;
    return 0;
}

static int ZCORE_UpdateFramebuffer(_THIS, SDL_Window *window, const SDL_Rect *rects, int count)
{
    ZCoreData *data = _this->driverdata;
    SDL_Surface *surface = SDL_GetWindowData(window, "zcore.surface");
    int x, y;
    ssize_t written;
    (void)rects;
    (void)count;
    if (!surface) return SDL_SetError("Z-Core framebuffer is missing");
    if (data->lcd) {
        int i;
        for (i = 0; i < count; i++) {
            SDL_Rect clipped, bounds = { 0, 0, WIDTH, surface->h };
            struct zcore_lcd_blit b;
            int result;
            if (!SDL_IntersectRect(&rects[i], &bounds, &clipped)) continue;
            SDL_zero(b);
            b.pixels = (uintptr_t)((Uint8 *)surface->pixels + clipped.y * surface->pitch + clipped.x * 2);
            b.x = clipped.x; b.y = clipped.y + data->top;
            b.width = clipped.w; b.height = clipped.h;
            b.pitch = surface->pitch; b.format = ZCORE_LCD_RGB565;
            do { result = ioctl(data->vga, ZCORE_LCD_PRESENT, &b); } while (result < 0 && errno == EINTR);
            if (result < 0) return SDL_SetError("Z-Core LCD present: %s", strerror(errno));
        }
        return 0;
    }
    /* RGB888 is stored in native Uint32 values as 0x00RRGGBB. Respect pitch. */
    for (y = 0; y < HEIGHT; ++y) {
        const Uint32 *row = (const Uint32 *)((const Uint8 *)surface->pixels + y * surface->pitch);
        for (x = 0; x < WIDTH; ++x) {
            Uint32 p = row[x];
            data->frame[y * WIDTH + x] = ((p >> 16) & 0xe0) | ((p >> 11) & 0x1c) | ((p >> 6) & 3);
        }
    }
    do {
        written = write(data->vga, data->frame, FRAME_BYTES);
    } while (written < 0 && errno == EINTR);
    /* The device accepts complete frames only; do not retry a partial frame. */
    if (written < 0) return SDL_SetError("Z-Core VGA write: %s", strerror(errno));
    if (written != FRAME_BYTES) return SDL_SetError("Z-Core VGA short frame write");
    return 0;
}

static void ZCORE_Key(ZCoreData *data, SDL_Scancode key, Uint32 now)
{
    if (key == SDL_SCANCODE_UNKNOWN) return;
    if (!data->held[key]) SDL_SendKeyboardKey(SDL_PRESSED, key);
    data->held[key] = 1;
    data->release_at[key] = now + RELEASE_MS;
}

static void ZCORE_Byte(ZCoreData *data, Uint8 ch, Uint32 now)
{
    SDL_Scancode key = SDL_SCANCODE_UNKNOWN;
    if (data->escape_state) {
        if (data->escape_state == 1 && (ch == '[' || ch == 'O')) {
            data->escape_state = 2;
            data->escape_at = now + ESCAPE_MS;
            return;
        }
        if (data->escape_state == 2) {
            switch (ch) {
            case 'A': key = SDL_SCANCODE_UP; break;
            case 'B': key = SDL_SCANCODE_DOWN; break;
            case 'C': key = SDL_SCANCODE_RIGHT; break;
            case 'D': key = SDL_SCANCODE_LEFT; break;
            }
            data->escape_state = 0;
            ZCORE_Key(data, key, now);
            return;
        }
        data->escape_state = 0;
        ZCORE_Key(data, SDL_SCANCODE_ESCAPE, now);
    }
    if (ch == 27) {
        data->escape_state = 1;
        data->escape_at = now + ESCAPE_MS;
        return;
    }
    if (ch == 3) {
        SDL_Event event;
        SDL_zero(event);
        event.type = SDL_QUIT;
        SDL_PushEvent(&event);
        return;
    }
    if (ch >= 'A' && ch <= 'Z') ch += 'a' - 'A';
    if (ch >= 'a' && ch <= 'z') key = (SDL_Scancode)(SDL_SCANCODE_A + ch - 'a');
    else if (ch >= '1' && ch <= '9') key = (SDL_Scancode)(SDL_SCANCODE_1 + ch - '1');
    else switch (ch) {
    case '0': key = SDL_SCANCODE_0; break;
    case ' ': key = SDL_SCANCODE_SPACE; break;
    case '\r': case '\n': key = SDL_SCANCODE_RETURN; break;
    case '\t': key = SDL_SCANCODE_TAB; break;
    case 8: case 127: key = SDL_SCANCODE_BACKSPACE; break;
    }
    ZCORE_Key(data, key, now);
}

static void ZCORE_PumpEvents(_THIS)
{
    ZCoreData *data = _this->driverdata;
    Uint32 now = SDL_GetTicks();
    Uint8 bytes[64];
    int i, batch;
    ssize_t n;
    ZCORE_PumpTouch(data);
    for (i = 0; i < SDL_NUM_SCANCODES; ++i) {
        if (data->held[i] && SDL_TICKS_PASSED(now, data->release_at[i])) {
            SDL_SendKeyboardKey(SDL_RELEASED, (SDL_Scancode)i);
            data->held[i] = 0;
        }
    }
    for (batch = 0; batch < 4; ++batch) {
        n = read(data->input, bytes, sizeof(bytes));
        if (n <= 0) break;
        for (i = 0; i < n; ++i) ZCORE_Byte(data, bytes[i], now);
    }
    /* Drain queued sequence bytes before timing out: the UART console paces
       characters, and games can poll less often than the escape timeout. */
    if (data->escape_state && SDL_TICKS_PASSED(now, data->escape_at)) {
        if (data->escape_state == 1) ZCORE_Key(data, SDL_SCANCODE_ESCAPE, now);
        data->escape_state = 0;
    }
}

static void ZCORE_DeleteDevice(SDL_VideoDevice *device)
{
    ZCORE_VideoQuit(device);
    SDL_free(device->driverdata);
    SDL_free(device);
}

static SDL_VideoDevice *ZCORE_CreateDevice(void)
{
    SDL_VideoDevice *device = SDL_calloc(1, sizeof(*device));
    ZCoreData *data = SDL_calloc(1, sizeof(*data));
    if (!device || !data) {
        SDL_free(device);
        SDL_free(data);
        SDL_OutOfMemory();
        return NULL;
    }
    data->vga = data->input = data->touch_fd = -1;
    device->driverdata = data;
    device->VideoInit = ZCORE_VideoInit;
    device->VideoQuit = ZCORE_VideoQuit;
    device->SetDisplayMode = ZCORE_SetDisplayMode;
    device->CreateSDLWindow = ZCORE_CreateWindow;
    device->DestroyWindow = ZCORE_DestroyWindow;
    device->CreateWindowFramebuffer = ZCORE_CreateFramebuffer;
    device->UpdateWindowFramebuffer = ZCORE_UpdateFramebuffer;
    device->DestroyWindowFramebuffer = ZCORE_DestroyFramebuffer;
    device->PumpEvents = ZCORE_PumpEvents;
    device->free = ZCORE_DeleteDevice;
    return device;
}

VideoBootStrap ZCORE_bootstrap = {
    "zcore", "Z-Core 320x200 RGB332 VGA", ZCORE_CreateDevice, NULL
};
#endif
