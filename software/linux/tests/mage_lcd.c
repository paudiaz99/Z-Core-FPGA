/* Native adapter test: real Mage presenter with a deterministic engine stub. */
#define main mage_main
#include "../userspace/ports/mage.c"
#undef main
#include <assert.h>
#include <stdarg.h>
unsigned char GAME_STATE=1,CURSOR_POS[2],MAP_NUM,N_PLAYERS=1;
void zcore_mage_step(void) {
    for(unsigned i=0;i<320*240;i++)zcore_mage_buffers[i]=i&255;
}
static int lcd_fds[1024], presents, palettes;
int __real_open(const char *,int,...);
int __wrap_open(const char *path,int flags,...) {
    if(!strcmp(path,"/dev/zcore-lcd")) {
        int fd=__real_open("/dev/null",flags,0);assert(fd>=0&&fd<1024);lcd_fds[fd]=1;return fd;
    }
    return __real_open(path,flags,0);
}
int __real_ioctl(int,unsigned long,...);
int __wrap_ioctl(int fd,unsigned long op,...) {
    va_list args;va_start(args,op);void *p=va_arg(args,void*);va_end(args);
    if(fd<0||fd>=1024||!lcd_fds[fd])return __real_ioctl(fd,op,p);
    if(op==ZCORE_LCD_GETINFO) {
        struct zcore_lcd_info info={ZCORE_LCD_ID,320,240,0x1e};memcpy(p,&info,sizeof info);return 0;
    }
    if(op==ZCORE_LCD_PALETTE) {
        struct zcore_lcd_palette *pal=p;palettes++;
        assert(pal->rgb565[7]==0xf800&&pal->rgb565[56]==0x07e0&&pal->rgb565[192]==0x001f);return 0;
    }
    if(op==ZCORE_LCD_PRESENT) {
        struct zcore_lcd_blit *b=p;presents++;
        assert(b->pixels==(uintptr_t)zcore_mage_buffers&&b->format==ZCORE_LCD_INDEX8);
        assert(!b->x&&!b->y&&b->width==320&&b->height==240&&b->pitch==320);return 0;
    }
    assert(0);return -1;
}
int main(void) {
    char *args[]={"mage-embler","--frames","1",NULL};
    SDL_setenv("ZCORE_DISPLAY","lcd",1);unsetenv("SDL_ZCORE_VGA");
    assert(mage_main(3,args)==0&&presents==1&&palettes==1);
    puts("MAGE_LCD_OK: native indexed engine pointer and palette, full 320x240, no staging surface");
}
