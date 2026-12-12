/* Exercise the real SDL LCD backend while intercepting its device ABI. */
#include <SDL.h>
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include "zcore_lcd.h"
#include "../userspace/ports/poke-runtime.h"
static int lcd_fds[1024], fail_present, calls;
static struct zcore_lcd_blit last;
int __real_open(const char *, int, ...);
int __wrap_open(const char *path, int flags, ...)
{
    if(!strcmp(path,"/dev/zcore-lcd")) {
        int fd=__real_open("/dev/null",flags,0);
        assert(fd>=0&&fd<1024);lcd_fds[fd]=1;return fd;
    }
    return __real_open(path,flags,0);
}
int __real_ioctl(int, unsigned long, ...);
int __wrap_ioctl(int fd, unsigned long op, ...)
{
    va_list ap;void *p;
    va_start(ap,op);p=va_arg(ap,void*);va_end(ap);
    if(fd<0||fd>=1024||!lcd_fds[fd])return __real_ioctl(fd,op,p);
    if(op==ZCORE_LCD_GETINFO) {
        struct zcore_lcd_info info={ZCORE_LCD_ID,320,240,0x1e};
        memcpy(p,&info,sizeof info);return 0;
    }
    if(op==ZCORE_LCD_PRESENT) {
        calls++;last=*(struct zcore_lcd_blit*)p;
        if(fail_present){errno=EIO;return -1;}
        return 0;
    }
    assert(0);return -1;
}
int main(void)
{
    SDL_setenv("ZCORE_DISPLAY","lcd",1);
    SDL_setenv("SDL_VIDEODRIVER","zcore",1);
    unsetenv("SDL_ZCORE_VGA");
    assert(SDL_Init(SDL_INIT_VIDEO)==0);
    SDL_Window *w=SDL_CreateWindow("LCD",0,0,320,200,0);assert(w);
    SDL_Surface *s=SDL_GetWindowSurface(w);assert(s&&s->format->format==SDL_PIXELFORMAT_RGB565);
    assert(SDL_FillRect(s,NULL,0xf800)==0);
    assert(SDL_UpdateWindowSurface(w)==0&&calls==1);
    assert(last.pixels==(uintptr_t)s->pixels&&last.pitch==(unsigned)s->pitch);
    assert(last.x==0&&last.y==20&&last.width==320&&last.height==200&&last.format==ZCORE_LCD_RGB565);
    assert(*(uint16_t*)(uintptr_t)last.pixels==0xf800);
    SDL_Rect r={3,7,9,11};
    assert(SDL_UpdateWindowSurfaceRects(w,&r,1)==0&&calls==2);
    assert(last.pixels==(uintptr_t)((uint8_t*)s->pixels+7*s->pitch+6));
    assert(last.x==3&&last.y==27&&last.width==9&&last.height==11);
    static unsigned short native[240*160];
    native[0]=0x001f;
    assert(ZCore_PokeBlit(w,native,240,160)==0);
    assert(last.pixels==(uintptr_t)native&&last.format==ZCORE_LCD_BGR555);
    assert(last.x==40&&last.y==40&&last.width==240&&last.height==160&&last.pitch==480);
    assert(native[0]==0x001f);
    fail_present=1;assert(SDL_UpdateWindowSurface(w)<0);fail_present=0;
    SDL_DestroyWindow(w);
    /* Full-panel 320x240 window: no letterbox offset, full-height dirty rects. */
    assert(!SDL_CreateWindow("LCD",0,0,320,239,0));
    w=SDL_CreateWindow("LCD full",0,0,320,240,0);assert(w);
    s=SDL_GetWindowSurface(w);assert(s&&s->w==320&&s->h==240);
    assert(SDL_UpdateWindowSurface(w)==0);
    assert(last.pixels==(uintptr_t)s->pixels&&last.x==0&&last.y==0&&last.width==320&&last.height==240);
    SDL_Rect bottom={0,230,320,20};
    assert(SDL_UpdateWindowSurfaceRects(w,&bottom,1)==0);
    assert(last.y==230&&last.height==10);
    SDL_DestroyWindow(w);
    SDL_Quit();
    puts("SDL_LCD_OK: native RGB565, direct surface pointer, dirty rectangles, native Pokemon pointer, error propagation, full-panel 320x240");
}
