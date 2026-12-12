/* Test the actual Linux driver's presentation loops with modeled MMIO. */
#include <assert.h>
#include <errno.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include "zcore_lcd.h"
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
#define __iomem
#define __user
#define barrier() ((void)0)
#define cond_resched() ((void)0)
#define min_t(t,a,b) ((t)(a)<(t)(b)?(t)(a):(t)(b))
static u8 regs[0x30], stream[160000];
static unsigned len, count, drains, reads, fault_read;
static int access_valid = 1, ram_valid = 1;
#define virt_addr_valid(p) (ram_valid)
#define access_ok(p,n) (access_valid)
#define get_user(v,p) (++reads == fault_read ? -EFAULT : ((v)=*(p),0))
#define readl_poll_timeout(addr,status,cond,us,timeout) (++drains, (status)=0, (cond)?0:-ETIMEDOUT)
static void emit(u16 c) { assert(len+2<=sizeof stream); stream[len++]=c>>8; stream[len++]=c; }
static u16 rgb332(u8 p)
{
    unsigned r=p>>5,g=(p>>2)&7,b=p&3;
    return ((r<<2|r>>1)<<11)|((g<<3|g)<<5)|(b<<3|b<<1|b>>1);
}
static void __raw_writel(u32 value, void *address)
{
    switch ((u8*)address-regs) {
    case 8: assert(len<sizeof stream); stream[len++]=value; break;
    case 12: emit(value);emit(value>>16);break;
    case 16: for(unsigned i=0;i<4;i++) emit(rgb332(value>>(i*8)));break;
    case 24: count=value;break;
    case 20: for(unsigned i=0;i<count;i++) emit(value);break;
    default: assert(0);
    }
}
#include "../drivers/lcd-zcore-stream.h"
static u16 expected(const u8 *p, unsigned format, const struct zcore_lcd_palette *pal)
{
    if(format==ZCORE_LCD_RGB332)return rgb332(*p);
    if(format==ZCORE_LCD_INDEX8)return pal->rgb565[*p];
    u16 v=p[0]|p[1]<<8;
    if(format==ZCORE_LCD_RGB565)return v;
    unsigned r=v&31,g=(v>>5)&31,b=(v>>10)&31;
    return r<<11|((g*63+15)/31)<<5|b;
}
int main(void)
{
    struct zcore_lcd_palette pal;
    u8 memory[320*240*2+4096];
    base=regs;
    for(unsigned i=0;i<256;i++)pal.rgb565[i]=i*251;
    for(unsigned i=0;i<sizeof memory;i++)memory[i]=(i*13+i/7)&255;
    for(unsigned f=1;f<=4;f++)for(unsigned align=0;align<4;align++)
    for(unsigned w=1;w<=320;w++) {
        unsigned bytes=f==2||f==3?2:1;
        struct zcore_lcd_blit b={(uintptr_t)(memory+align),0,20,w,3,w*bytes+align,f};
        len=reads=drains=0; fault_read=0;
        assert(present(&b,&pal)==0);assert(drains==1);assert(len==11+w*3*2);
        assert(stream[0]==0x2a&&stream[5]==0x2b&&stream[10]==0x2c);
        for(unsigned y=0;y<3;y++)for(unsigned x=0;x<w;x++) {
            u16 c=expected(memory+align+y*b.pitch+x*bytes,f,&pal);
            unsigned i=11+(y*w+x)*2;
            assert(stream[i]==c>>8&&stream[i+1]==(c&255));
        }
    }
    for(unsigned p=0;p<65536;p++) {
        u8 bytes[]={p,p>>8};
        assert(zcore_lcd_bgr555(p)==expected(bytes,ZCORE_LCD_BGR555,&pal));
    }
    struct zcore_lcd_blit bad={(uintptr_t)memory,319,0,2,1,4,2};
    len=0;assert(present(&bad,&pal)==-EINVAL&&len==0);
    bad.x=0;bad.pitch=3;assert(present(&bad,&pal)==-EINVAL);
    bad.pitch=4;bad.format=99;assert(present(&bad,&pal)==-EINVAL);
    bad.format=2;bad.width=0;assert(present(&bad,&pal)==-EINVAL);
    bad.width=2;access_valid=0;assert(present(&bad,&pal)==-EFAULT);access_valid=1;
    ram_valid=0;assert(present(&bad,&pal)==-EFAULT);ram_valid=1;
    reads=drains=0;fault_read=1;assert(present(&bad,&pal)==-EFAULT&&drains==1);fault_read=0;
    struct zcore_lcd_fill fill={0,0,320,240,0x1234};len=0;
    assert(fill_rect(&fill)==0&&len==153611);
    for(unsigned i=11;i<len;i+=2)assert(stream[i]==0x12&&stream[i+1]==0x34);
    puts("LCD_STREAM_OK: 5120 format/stride/alignment cases, all BGR555 colors, bounds, faults, full fill");
}
