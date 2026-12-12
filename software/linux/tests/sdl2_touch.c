/* SPDX-License-Identifier: MIT */
#define _GNU_SOURCE
#include <SDL.h>
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int channel[2],touchfd=-1,actual_down=0,actual_x=160,actual_y=100;
int __real_open(const char *, int, ...);
int __real_ioctl(int, unsigned long, ...);
int __wrap_open(const char *path,int flags,...)
{
    mode_t mode=0;
    if(flags&O_CREAT) {va_list a;va_start(a,flags);mode=va_arg(a,int);va_end(a);}
    if(!strcmp(path,"/mock-touch")) {touchfd=dup(channel[0]);return touchfd;}
    return __real_open(path,flags,mode);
}
int __wrap_ioctl(int fd,unsigned long request,...)
{
    va_list a;void *p;
    va_start(a,request);p=va_arg(a,void *);va_end(a);
    if(fd!=touchfd) return __real_ioctl(fd,request,p);
    if(request==EVIOCGABS(ABS_X) || request==EVIOCGABS(ABS_Y)) {
        struct input_absinfo *abs=p;
        memset(abs,0,sizeof(*abs));
        abs->maximum=request==EVIOCGABS(ABS_X)?319:239;
        abs->value=request==EVIOCGABS(ABS_X)?actual_x:actual_y;
        return 0;
    }
    if(_IOC_NR(request)==_IOC_NR(EVIOCGBIT(EV_KEY,0)) || _IOC_NR(request)==_IOC_NR(EVIOCGKEY(0))) {
        unsigned long *bits=p;
        memset(bits,0,_IOC_SIZE(request));
        if(_IOC_NR(request)==_IOC_NR(EVIOCGBIT(EV_KEY,0)) || actual_down)
            bits[BTN_TOUCH/(8*sizeof(long))]|=1UL<<(BTN_TOUCH%(8*sizeof(long)));
        return 0;
    }
    errno=EINVAL;return -1;
}
static void send_event(int type,int code,int value)
{
    struct input_event e={.type=type,.code=code,.value=value};
    assert(write(channel[1],&e,sizeof(e))==(ssize_t)sizeof(e));
}
static SDL_Event next_finger(int type)
{
    SDL_Event e;
    int tries;
    for(tries=0;tries<100;tries++) {
        while(SDL_PollEvent(&e)) {
            if(e.type==SDL_FINGERDOWN || e.type==SDL_FINGERMOTION || e.type==SDL_FINGERUP) {
                assert(e.type==(Uint32)type);return e;
            }
        }
        SDL_Delay(1);
    }
    fprintf(stderr,"missing SDL finger event %d: %s\n",type,SDL_GetError());abort();
}
int main(void)
{
    SDL_Window *w;
    SDL_Event e;
    char capture[]="/tmp/zcore-touch-test-XXXXXX";
    int sink=mkstemp(capture);
    assert(sink>=0);close(sink);
    assert(pipe2(channel,O_NONBLOCK|O_CLOEXEC)==0);
    setenv("SDL_ZCORE_VGA",capture,1);setenv("SDL_ZCORE_TOUCH","/mock-touch",1);
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS,"0");
    assert(SDL_Init(SDL_INIT_VIDEO)==0);
    w=SDL_CreateWindow("touch fixture",0,0,320,200,0);assert(w);
    send_event(EV_ABS,ABS_X,160);send_event(EV_ABS,ABS_Y,20);
    send_event(EV_KEY,BTN_TOUCH,1);send_event(EV_SYN,SYN_REPORT,0);
    e=next_finger(SDL_FINGERDOWN);assert(e.tfinger.y==0 && e.tfinger.fingerId==1);
    send_event(EV_ABS,ABS_Y,239);send_event(EV_SYN,SYN_REPORT,0);
    e=next_finger(SDL_FINGERMOTION);assert(e.tfinger.y==1);
    // Drop a queued up and restore the real current state via EVIOCGKEY.
    actual_down=0;send_event(EV_SYN,SYN_DROPPED,0);
    send_event(EV_KEY,BTN_TOUCH,1);send_event(EV_SYN,SYN_REPORT,0);
    e=next_finger(SDL_FINGERUP);assert(e.tfinger.fingerId==1);
    send_event(EV_ABS,ABS_Y,0);send_event(EV_KEY,BTN_TOUCH,1);
    send_event(EV_SYN,SYN_REPORT,0);
    SDL_PumpEvents();
    while(SDL_PollEvent(&e)) assert(e.type!=SDL_FINGERDOWN);
    send_event(EV_KEY,BTN_TOUCH,0);send_event(EV_SYN,SYN_REPORT,0);
    send_event(EV_ABS,ABS_Y,100);send_event(EV_KEY,BTN_TOUCH,1);
    send_event(EV_SYN,SYN_REPORT,0);next_finger(SDL_FINGERDOWN);
    close(channel[1]);next_finger(SDL_FINGERUP); // device disconnect releases
    SDL_DestroyWindow(w);SDL_Quit();close(channel[0]);unlink(capture);
    puts("SDL_TOUCH_PASS evdev-to-finger down/motion/up, border suppression, dropped reports, disconnect release");
    return 0;
}
