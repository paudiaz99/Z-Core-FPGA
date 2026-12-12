/* SPDX-License-Identifier: MIT */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>
#include "zcore_lcd.h"
static uint64_t now(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t);
    return (uint64_t)t.tv_sec*1000000000ull+t.tv_nsec;
}
static void check(int result) { if(result<0) { perror("lcd-bench");exit(1); } }
static uint32_t hash(const uint8_t *p,unsigned w,unsigned h,unsigned pitch,unsigned bpp) {
    uint32_t v=0x811c9dc5;
    for(unsigned y=0;y<h;y++)for(unsigned x=0;x<w;x++) {
        const uint8_t *s=p+y*pitch+x*bpp;
        v=((v<<5)|(v>>27))^(s[0]|(bpp==2?(unsigned)s[1]<<8:0));
    }
    return v;
}
int main(void) {
    int fd=open("/dev/zcore-lcd",O_WRONLY);
    struct zcore_lcd_info info;
    struct zcore_lcd_stats before,after;
    struct zcore_lcd_dma_info d0={0},d1={0};
    struct zcore_lcd_palette pal;
    struct zcore_lcd_fill f={0,0,320,240,0};
    uint8_t *pixels=malloc(320*240*2+4);
    uint64_t t,elapsed;
    check(fd);check(ioctl(fd,ZCORE_LCD_GETINFO,&info));
    if(!pixels || info.id!=ZCORE_LCD_ID)return 1;
    if(ioctl(fd,ZCORE_LCD_GETDMAINFO,&d0)<0 && errno!=ENOTTY)check(-1);
    printf("LCD: transport=%s, DMA supported=%u\n",d0.enabled?"DMA":"MMIO",d0.supported);
    check(ioctl(fd,ZCORE_LCD_GETSTATS,&before));
    t=now();check(ioctl(fd,ZCORE_LCD_FILL,&f));elapsed=now()-t;
    check(ioctl(fd,ZCORE_LCD_GETSTATS,&after));
    if(after.busy || (uint32_t)(after.bytes_sent-before.bytes_sent)!=153611u)return 1;
    printf("LCD: fill 320x240 %llu us (physical completion)\n",(unsigned long long)(elapsed/1000));
    for(unsigned i=0;i<256;i++)pal.rgb565[i]=(i*257)^0x59a6;
    check(ioctl(fd,ZCORE_LCD_PALETTE,&pal));
    for(unsigned fmt=1;fmt<=4;fmt++) {
        unsigned bpp=(fmt==2 || fmt==3)?2:1;
        unsigned w=fmt==3?240:320,h=fmt==3?160:fmt==4?200:240;
        struct zcore_lcd_blit b={(uintptr_t)pixels,(320-w)/2,(240-h)/2,w,h,w*bpp,fmt};
        static const char *names[]={"","RGB332","RGB565","BGR555","INDEX8"};
        for(unsigned i=0;i<w*h*bpp;i++)pixels[i]=(i*13)^(i>>8);
        elapsed=0;
        check(ioctl(fd,ZCORE_LCD_GETSTATS,&before));
        if(d0.supported)check(ioctl(fd,ZCORE_LCD_GETDMAINFO,&d0));
        for(unsigned i=0;i<10;i++) {
            /* Dirty the actual source before every submit. Hardware hash proves
             * DMA saw current cache contents, including the final partial row. */
            pixels[0]=(uint8_t)i;
            t=now();check(ioctl(fd,ZCORE_LCD_PRESENT,&b));elapsed+=now()-t;
            if(d0.enabled) {
                check(ioctl(fd,ZCORE_LCD_GETDMAINFO,&d1));
                if(d1.source_hash!=hash(pixels,w,h,w*bpp,bpp)) {
                    fprintf(stderr,"LCD: DMA source hash mismatch %08x\n",d1.source_hash);return 1;
                }
            }
        }
        check(ioctl(fd,ZCORE_LCD_GETSTATS,&after));
        if(after.busy || (uint32_t)(after.bytes_sent-before.bytes_sent)!=10*(w*h*2+11))return 1;
        if(d0.enabled && (d1.frames-d0.frames!=10 || d1.read_bytes-d0.read_bytes!=10*w*h*bpp))return 1;
        printf("LCD: %s %ux%u %llu us/frame, ten frames, %u physical bytes%s\n",names[fmt],w,h,
            (unsigned long long)(elapsed/10000),(uint32_t)(after.bytes_sent-before.bytes_sent),
            d0.enabled?", DMA source hash verified":"");
        fflush(stdout);
    }
    if(d0.enabled) {
        for(unsigned fmt=1;fmt<=4;fmt++) {
            unsigned bpp=(fmt==2 || fmt==3)?2:1;
            unsigned pitch=7*bpp+3;
            struct zcore_lcd_blit b={(uintptr_t)(pixels+1),11,13,7,3,pitch,fmt};
            for(unsigned i=0;i<3*pitch+4;i++)pixels[i]=(i*71)^0x5a;
            check(ioctl(fd,ZCORE_LCD_GETSTATS,&before));
            check(ioctl(fd,ZCORE_LCD_PRESENT,&b));
            check(ioctl(fd,ZCORE_LCD_GETDMAINFO,&d1));
            check(ioctl(fd,ZCORE_LCD_GETSTATS,&after));
            if(d1.source_hash!=hash(pixels+1,7,3,pitch,bpp) || after.busy ||
                (uint32_t)(after.bytes_sent-before.bytes_sent)!=53u)return 1;
        }
        puts("LCD: unaligned source, odd widths/pitches, all native hashes verified");
        struct zcore_lcd_blit bad={0x04001000,0,0,1,1,2,ZCORE_LCD_RGB565};
        if(ioctl(fd,ZCORE_LCD_PRESENT,&bad)!=-1 || errno!=EFAULT)return 1;
        bad.pixels=0x10001000;
        if(ioctl(fd,ZCORE_LCD_PRESENT,&bad)!=-1 || errno!=EFAULT)return 1;
        puts("LCD: peripheral and kernel sources rejected");
    }
    puts("LCD_BENCH_OK");free(pixels);close(fd);return 0;
}
