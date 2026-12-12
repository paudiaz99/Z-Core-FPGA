/* Real renderer equivalence fixture; host timings are not target predictions. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "global.h"
#include "platform/dma.h"
unsigned char REG_BASE[0x400] __attribute__((aligned(4)));
unsigned char PLTT[PLTT_SIZE] __attribute__((aligned(4)));
unsigned char VRAM_[VRAM_SIZE] __attribute__((aligned(4)));
unsigned char OAM[OAM_SIZE] __attribute__((aligned(4)));
static unsigned vcalls,hcalls,dmacalls;
static void vcallback(void){vcalls++;}
static void hcallback(void){hcalls++;REG_BG0HOFS=(REG_BG0HOFS+1)&511;}
static void nothing(void){}
void (*const gIntrTable[])(void)={vcallback,nothing,nothing,hcallback};
void RunDMAs(u32 timing){if(timing==DMA_HBLANK)dmacalls++;}
extern void DrawFrame(uint16_t *);
int main(void) {
    static uint16_t pixels[240*160];
    uint32_t hash=2166136261u,rng=0x764219aa;
    for(unsigned i=0;i<sizeof(VRAM_);i++){rng=rng*1664525+1013904223;VRAM_[i]=rng>>24;}
    for(unsigned i=0;i<512;i++)((uint16_t *)PLTT)[i]=(i*97)&0x7fff;
    for(unsigned i=0;i<128;i++)((uint16_t *)OAM)[i*4]=0x0200;
    for(unsigned i=0;i<8;i++) {
        ((uint16_t *)OAM)[i*4]=i*17|(i==0?0x0800:0);
        ((uint16_t *)OAM)[i*4+1]=i*23;
        ((uint16_t *)OAM)[i*4+2]=(i*7)|((i%4)<<10);
    }
    REG_DISPSTAT=DISPSTAT_HBLANK_INTR|DISPSTAT_VCOUNT_INTR|(10<<8);
    for(unsigned f=0;f<70;f++) {
        REG_DISPCNT=(f%2)|DISPCNT_BG0_ON|DISPCNT_BG1_ON|DISPCNT_BG2_ON|DISPCNT_OBJ_ON|(1<<6);
        if(f%3==0)REG_DISPCNT|=DISPCNT_WIN0_ON;
        if(f%5==0)REG_DISPCNT|=DISPCNT_OBJWIN_ON;
        REG_WIN0H=(20<<8)|200;REG_WIN0V=(10<<8)|140;
        REG_WININ=0x3f;REG_WINOUT=0x3f;
        REG_BLDCNT=((f%4)<<6)|0x3f|(0x3f<<8);REG_BLDALPHA=0x0808;REG_BLDY=4;
        REG_BG0CNT=(20<<8)|0;REG_BG1CNT=(21<<8)|1;REG_BG2CNT=(22<<8)|2;
        REG_BG2PA=256;REG_BG2PD=256;
        DrawFrame(pixels);
        for(unsigned i=0;i<240*160;i++){hash^=pixels[i];hash*=16777619u;}
    }
    printf("RENDER_EQ hash=%08x vcount=%u hblank=%u dma=%u\n",hash,vcalls,hcalls,dmacalls);
    return 0;
}
