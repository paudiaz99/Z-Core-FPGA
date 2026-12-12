/* SPDX-License-Identifier: MIT */
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "zcore_touch_input.h"
static int event(struct zcore_touch_input *s, int type, int code, int value)
{
    struct input_event e = { .type=type, .code=code, .value=value };
    return zcore_touch_feed(s,&e);
}
int main(void)
{
    struct zcore_touch_input s = { .xmax=319, .ymax=239 };
    float x,y;
    assert(!event(&s,EV_ABS,ABS_X,159));
    assert(!event(&s,EV_ABS,ABS_Y,20));
    assert(!event(&s,EV_KEY,BTN_TOUCH,1));
    assert(!s.active);
    assert(event(&s,EV_SYN,SYN_REPORT,0)==1);
    assert(zcore_touch_window(&s,&x,&y)==1 && s.active && y==0);
    event(&s,EV_ABS,ABS_Y,239);
    assert(zcore_touch_window(&s,&x,&y)==1 && y==1); // clamp active drag
    event(&s,EV_KEY,BTN_TOUCH,0);
    assert(zcore_touch_window(&s,&x,&y)==-1 && y==1);
    assert(zcore_touch_window(&s,&x,&y)==0);
    s.down=1;s.y=0;
    assert(zcore_touch_window(&s,&x,&y)==0 && s.blocked);
    s.y=100;
    assert(zcore_touch_window(&s,&x,&y)==0); // border-start stays ignored
    s.down=0;zcore_touch_window(&s,&x,&y);
    s.down=1;
    assert(zcore_touch_window(&s,&x,&y)==1);
    event(&s,EV_SYN,SYN_DROPPED,0);
    event(&s,EV_KEY,BTN_TOUCH,0);
    event(&s,EV_ABS,ABS_X,999);
    assert(s.down && s.x==159);
    assert(event(&s,EV_SYN,SYN_REPORT,0)==2);
    // After the adapter queries the actual device, an up must release the finger.
    s.down=0;
    assert(zcore_touch_window(&s,&x,&y)==-1);
    s.xmin=100;s.xmax=2700;s.ymin=50;s.ymax=2650;
    s.x=1400;s.y=1350;s.down=1;
    assert(zcore_touch_window(&s,&x,&y)==1);
    assert(fabsf(x-0.5f)<0.001f && fabsf(y-0.5f)<0.001f);
    // Full-panel 320x240 window: whole panel is touchable, rows map to 0..1.
    {
        struct zcore_touch_input f = { .xmax=319, .ymax=239, .view_top=0, .view_height=240 };
        f.x=0; f.y=0; f.down=1;
        assert(zcore_touch_window(&f,&x,&y)==1 && x==0 && y==0);
        f.x=319; f.y=239;
        assert(zcore_touch_window(&f,&x,&y)==1 && x==1 && y==1);
        f.down=0; zcore_touch_window(&f,&x,&y);
        f.down=1; f.y=5; // would be a blocked border start in the 200-row band
        assert(zcore_touch_window(&f,&x,&y)==1 && fabsf(y-5.0f/239)<0.001f);
    }
    puts("TOUCH_INPUT_PASS reports, dropped-event recovery, viewport calibration, border drags, release");
    return 0;
}
