#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
static uint32_t tick=0;static unsigned reads=0;
static uint32_t read_tick(void){reads++;return tick++;}
static unsigned pmu_reads;
static void read_phase_pmu(uint32_t *p){pmu_reads++;for(unsigned j=0;j<9;j++)p[j]=tick*(j+1);}
#define ZCD_READ_TICK() read_tick()
#define ZCD_READ_PHASE_PMU(p) read_phase_pmu(p)
#define ZCORE_POKE_DRAW_PROFILE 1
#include "poke-draw-profile.h"
int main(int argc,char **argv) {
    int off=argc>1&&!strcmp(argv[1],"off");
    int bad=argc>1&&!strcmp(argv[1],"bad");
    int pmu=argc>1&&!strcmp(argv[1],"pmu");
    setenv("POKE_DRAW_PMU",(pmu||off)?"1":"0",1);
    setenv("POKE_DRAW_PROFILE",off?"0":"1",1);setenv("POKE_DRAW_SAMPLE","2",1);
    tick=UINT32_MAX-40;
    for(unsigned i=0;i<34;i++) {
        if(i==30)tick=UINT32_MAX-15;
        ZCD_FRAME_BEGIN();
        ZCD_BEGIN(ZCD_SCANLINE);tick+=10;
        ZCD_BEGIN(ZCD_BG);tick+=20;
        ZCD_END(ZCD_BG);tick+=5;
        ZCD_END(ZCD_SCANLINE);
        ZCD_CALL(ZCD_BACKDROP,tick+=3);
        ZCD_FRAME_END();
    }
    if(off){assert(!reads&&!pmu_reads&&!zcd.enabled);return 0;}
    assert(!zcd.failed && zcd.completed==34 && zcd.sampled==2);
    assert(zcd.calls[ZCD_SCANLINE]==2 && zcd.calls[ZCD_BG]==2);
    assert(zcd.exclusive[ZCD_BG]==42);assert(zcd.exclusive[ZCD_SCANLINE]==34);
    assert(zcd.exclusive[ZCD_BACKDROP]==8);
    assert(zcd.frame_ticks>=84);
    assert(zcd.phase_pmu_enabled==(unsigned)pmu);
    if(pmu)for(unsigned j=0;j<ZCD_PMU_EVENTS;j++) {
        uint64_t sum=0;
        for(unsigned k=0;k<ZCD_PHASES;k++)sum+=zcd.phase_pmu[k][j];
        assert(sum<=zcd.phase_pmu_total[j]);
        /* PMU snapshots surround the two timestamp reads as well. */
        assert(zcd.phase_pmu[ZCD_BG][j]==44*(j+1));
    }
    if(bad){ZCD_FRAME_BEGIN();ZCD_BEGIN(ZCD_BG);ZCD_END(ZCD_BG_WIN);assert(zcd.failed);}
    return 0;
}
