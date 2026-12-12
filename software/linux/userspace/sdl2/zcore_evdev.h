/* SPDX-License-Identifier: Zlib */
/* Included by the maintained SDL backend; single-touch evdev needs no udev. */
#include <dirent.h>
#include "../../events/SDL_touch_c.h"
#include "zcore_touch_input.h"
#define ZCORE_TOUCH_ID ((SDL_TouchID)0x5a43)

static void ZCORE_CloseTouch(ZCoreData *data)
{
    if (data->touch_fd >= 0) {
        if (data->touch.active)
            SDL_SendTouch(ZCORE_TOUCH_ID, 1, data->window, SDL_FALSE,
                          data->touch.last_x, data->touch.last_y, 0);
        SDL_DelTouch(ZCORE_TOUCH_ID);
        close(data->touch_fd);
        data->touch_fd = -1;
        SDL_zero(data->touch);
    }
}

static int ZCORE_TryTouch(ZCoreData *data, const char *path)
{
    struct input_absinfo x, y;
    unsigned long keys[(KEY_MAX + 8 * sizeof(unsigned long)) / (8 * sizeof(unsigned long))];
    int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return 0;
    SDL_zeroa(keys);
    if (ioctl(fd, EVIOCGABS(ABS_X), &x) < 0 || ioctl(fd, EVIOCGABS(ABS_Y), &y) < 0 ||
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keys)), keys) < 0 ||
        !(keys[BTN_TOUCH / (8 * sizeof(unsigned long))] &
          (1UL << (BTN_TOUCH % (8 * sizeof(unsigned long))))) ||
        x.maximum <= x.minimum || y.maximum <= y.minimum) {
        close(fd);
        return 0;
    }
    if (SDL_AddTouch(ZCORE_TOUCH_ID, SDL_TOUCH_DEVICE_DIRECT, "Z-Core touchscreen") < 0) {
        close(fd);
        return 0;
    }
    SDL_zero(data->touch);
    data->touch.xmin = x.minimum; data->touch.xmax = x.maximum;
    data->touch.ymin = y.minimum; data->touch.ymax = y.maximum;
    data->touch.x = x.value; data->touch.y = y.value;
    data->touch_fd = fd;
    return 1;
}

static void ZCORE_OpenTouch(ZCoreData *data)
{
    const char *explicit_path = SDL_getenv("SDL_ZCORE_TOUCH");
    DIR *dir;
    struct dirent *entry;
    if (explicit_path && *explicit_path) {
        if (SDL_strcmp(explicit_path, "none") != 0) ZCORE_TryTouch(data, explicit_path);
        return;
    }
    if (!data->lcd || !(dir = opendir("/dev/input"))) return;
    while ((entry = readdir(dir))) {
        char path[256];
        if (SDL_strncmp(entry->d_name, "event", 5) != 0) continue;
        if (SDL_snprintf(path, sizeof(path), "/dev/input/%s", entry->d_name) >= (int)sizeof(path)) continue;
        if (ZCORE_TryTouch(data, path)) break;
    }
    closedir(dir);
}

static int ZCORE_ResyncTouch(ZCoreData *data)
{
    struct input_absinfo x, y;
    unsigned long keys[(KEY_MAX + 8 * sizeof(unsigned long)) / (8 * sizeof(unsigned long))];
    if (ioctl(data->touch_fd, EVIOCGABS(ABS_X), &x) < 0 ||
        ioctl(data->touch_fd, EVIOCGABS(ABS_Y), &y) < 0 ||
        ioctl(data->touch_fd, EVIOCGKEY(sizeof(keys)), keys) < 0) return -1;
    data->touch.x = x.value; data->touch.y = y.value;
    data->touch.down = !!(keys[BTN_TOUCH / (8 * sizeof(unsigned long))] &
        (1UL << (BTN_TOUCH % (8 * sizeof(unsigned long)))));
    return 0;
}

static void ZCORE_PumpTouch(ZCoreData *data)
{
    struct input_event events[32];
    int batch;
    if (data->touch_fd < 0 || !data->window) return;
    for (batch = 0; batch < 4; ++batch) {
        ssize_t n = read(data->touch_fd, events, sizeof(events));
        int i;
        if (n < 0 && (errno == EAGAIN || errno == EINTR)) break;
        if (n <= 0 || n % sizeof(events[0])) { ZCORE_CloseTouch(data); break; }
        for (i = 0; i < n / (ssize_t)sizeof(events[0]); ++i) {
            float x, y;
            int report = zcore_touch_feed(&data->touch, &events[i]);
            int active, action;
            if (!report) continue;
            if (report == 2 && ZCORE_ResyncTouch(data) < 0) { ZCORE_CloseTouch(data); return; }
            active = data->touch.active;
            action = zcore_touch_window(&data->touch, &x, &y);
            if (action < 0 || (action > 0 && !active))
                SDL_SendTouch(ZCORE_TOUCH_ID, 1, data->window, action > 0 ? SDL_TRUE : SDL_FALSE,
                              x, y, action > 0 ? 1.0f : 0.0f);
            else if (action > 0)
                SDL_SendTouchMotion(ZCORE_TOUCH_ID, 1, data->window, x, y, 1.0f);
        }
    }
}
