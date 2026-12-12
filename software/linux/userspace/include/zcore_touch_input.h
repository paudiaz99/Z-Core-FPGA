/* SPDX-License-Identifier: MIT */
#ifndef ZCORE_TOUCH_INPUT_H
#define ZCORE_TOUCH_INPUT_H
#include <linux/input.h>

struct zcore_touch_input {
    int x, y, down, dropped, active, blocked;
    int xmin, xmax, ymin, ymax;
    /* LCD rows covered by the SDL window; 0 height means the 320x200 band at row 20. */
    int view_top, view_height;
    float last_x, last_y;
};

/* 0: partial report; 1: complete report; 2: query current evdev state.
 * Ignore every queued event after SYN_DROPPED through the next SYN_REPORT.
 */
static inline int zcore_touch_feed(struct zcore_touch_input *s,
                                   const struct input_event *e)
{
    if (e->type == EV_SYN && e->code == SYN_DROPPED) {
        s->dropped = 1;
        return 0;
    }
    if (e->type == EV_SYN && e->code == SYN_REPORT) {
        if (s->dropped) { s->dropped = 0; return 2; }
        return 1;
    }
    if (s->dropped) return 0;
    if (e->type == EV_ABS && e->code == ABS_X) s->x = e->value;
    if (e->type == EV_ABS && e->code == ABS_Y) s->y = e->value;
    if (e->type == EV_KEY && e->code == BTN_TOUCH) s->down = !!e->value;
    return 0;
}

/* 0: no event; 1: down/motion; -1: release. Kernel calibration/rotation
 * determines the physical axes; here only panel-to-window mapping is applied.
 */
static inline int zcore_touch_window(struct zcore_touch_input *s, float *x, float *y)
{
    float px, py;
    int was_active = s->active;
    int top = s->view_height ? s->view_top : 20;
    int bottom = top + (s->view_height ? s->view_height : 200) - 1;
    if (!s->down) {
        s->active = s->blocked = 0;
        *x = s->last_x; *y = s->last_y;
        return was_active ? -1 : 0;
    }
    if (s->blocked || s->xmax <= s->xmin || s->ymax <= s->ymin) return 0;
    px = (float)(s->x - s->xmin) * 319.0f / (s->xmax - s->xmin);
    py = (float)(s->y - s->ymin) * 239.0f / (s->ymax - s->ymin);
    if (!was_active && (px < 0 || px > 319 || py < top || py > bottom)) {
        s->blocked = 1;
        return 0;
    }
    if (px < 0) px = 0;
    if (px > 319) px = 319;
    if (py < top) py = top;
    if (py > bottom) py = bottom;
    *x = s->last_x = px / 319.0f;
    *y = s->last_y = (py - top) / (float)(bottom - top);
    s->active = 1;
    return 1;
}
#endif
