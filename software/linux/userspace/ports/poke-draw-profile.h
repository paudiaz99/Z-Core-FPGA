/* SPDX-License-Identifier: MIT
 * Optional renderer-only probes. Compiled out of normal builds. No per-pixel
 * probes or printing during a frame. Nested buckets are EXCLUSIVE; raw frame
 * time and residual include probe overhead. Target tick source is rdcycle;
 * host uses CLOCK_MONOTONIC for correctness tests, never target predictions.
 */
#ifndef ZCORE_POKE_DRAW_PROFILE_H
#define ZCORE_POKE_DRAW_PROFILE_H
#ifdef ZCORE_POKE_DRAW_PROFILE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <limits.h>
enum {
    ZCD_SETUP, ZCD_SCANLINE, ZCD_BG, ZCD_BG_WIN, ZCD_BG_BLEND, ZCD_BG_WIN_BLEND,
    ZCD_AFF_BG, ZCD_AFF_BG_WIN, ZCD_AFF_BG_BLEND, ZCD_AFF_BG_WIN_BLEND,
    ZCD_OBJ_MASK, ZCD_SPRITE_DISPATCH,
    ZCD_BACKDROP, ZCD_VCOUNT, ZCD_HBLANK_STATE, ZCD_HBLANK_DMA, ZCD_HBLANK_CB,
    ZCD_PHASES
};
static const char *const zcd_names[] = {
    "scanline_setup", "scanline_dispatch", "text_bg_plain", "text_bg_window",
    "text_bg_blend", "text_bg_window_blend", "affine_bg_plain", "affine_bg_window",
    "affine_bg_blend", "affine_bg_window_blend", "object_window_mask",
    "sprites_scan_filter_raster", "backdrop_clear",
    "vcount_checks_callbacks", "hblank_bookkeeping", "hblank_emulated_dma", "hblank_callbacks"
};
enum { ZCD_PMU_EVENTS = 9 };
static const char *const zcd_pmu_names[ZCD_PMU_EVENTS] = {
    "cycles", "instructions", "icache_misses", "dcache_misses",
    "instruction_refills", "branch_misses", "loads", "stores", "uncached"
};
#if defined(__riscv) || defined(ZCD_READ_PHASE_PMU)
#define ZCD_PHASE_PMU_AVAILABLE 1
#else
#define ZCD_PHASE_PMU_AVAILABLE 0
#endif
#if defined(__riscv) && !defined(ZCD_READ_PHASE_PMU)
static inline void zcd_phase_pmu_read(uint32_t p[ZCD_PMU_EVENTS])
{
    /* Public counters. User-filtered FCx aliases are machine-only. */
    __asm__ volatile("csrr %0, 0xc00" : "=r"(p[0]) :: "memory");
    __asm__ volatile("csrr %0, 0xc02" : "=r"(p[1]) :: "memory");
    __asm__ volatile("csrr %0, 0xc09" : "=r"(p[2]) :: "memory");
    __asm__ volatile("csrr %0, 0xc0c" : "=r"(p[3]) :: "memory");
    __asm__ volatile("csrr %0, 0xc0a" : "=r"(p[4]) :: "memory");
    __asm__ volatile("csrr %0, 0xc07" : "=r"(p[5]) :: "memory");
    __asm__ volatile("csrr %0, 0xc05" : "=r"(p[6]) :: "memory");
    __asm__ volatile("csrr %0, 0xc06" : "=r"(p[7]) :: "memory");
    __asm__ volatile("csrr %0, 0xc0b" : "=r"(p[8]) :: "memory");
}
#define ZCD_READ_PHASE_PMU(p) zcd_phase_pmu_read(p)
#endif
#ifndef ZCD_READ_PHASE_PMU
#define ZCD_READ_PHASE_PMU(p) memset((p), 0, sizeof(uint32_t)*ZCD_PMU_EVENTS)
#endif
static struct {
    unsigned phase_pmu_enabled;
    uint32_t phase_pmu_start[ZCD_PMU_EVENTS];
    uint64_t phase_pmu_total[ZCD_PMU_EVENTS],phase_pmu[ZCD_PHASES][ZCD_PMU_EVENTS];
    unsigned initialized,enabled,active,completed,sampled,period,depth,failed;
    uint32_t frame_start,tick_min;
    struct { unsigned id; uint32_t begin,children;
        uint32_t pmu_begin[ZCD_PMU_EVENTS],pmu_children[ZCD_PMU_EVENTS];
    } stack[8];
    uint64_t frame_ticks,exclusive[ZCD_PHASES],calls[ZCD_PHASES],residual;
#ifdef __riscv
    uint32_t pmu_start[6];
    uint64_t pmu[6];
#endif
} zcd;
#ifndef ZCD_READ_TICK
static inline uint32_t zcd_read_tick(void)
{
#ifdef __riscv
    uint32_t t;
    __asm__ volatile("rdcycle %0" : "=r"(t) :: "memory");
    return t;
#else
    struct timespec t;
    if(clock_gettime(CLOCK_MONOTONIC,&t)) { zcd.failed=1; return 0; }
    return (uint32_t)((uint64_t)t.tv_sec*1000000000ull+t.tv_nsec);
#endif
}
#define ZCD_READ_TICK() zcd_read_tick()
#endif
#ifdef __riscv
static void zcd_pmu_read(uint32_t p[6])
{
    /* Public, system-wide fixed counters (all privilege modes); unsigned per-frame deltas allow low-word wrap.
     * These cannot overflow within one valid rendered frame on this target. */
    __asm__ volatile("csrr %0, 0xc00" : "=r"(p[0]) :: "memory");
    __asm__ volatile("csrr %0, 0xc02" : "=r"(p[1]) :: "memory");
    __asm__ volatile("csrr %0, 0xc09" : "=r"(p[2]) :: "memory");
    __asm__ volatile("csrr %0, 0xc0c" : "=r"(p[3]) :: "memory");
    __asm__ volatile("csrr %0, 0xc0a" : "=r"(p[4]) :: "memory");
    __asm__ volatile("csrr %0, 0xc07" : "=r"(p[5]) :: "memory");
}
#endif
static void zcd_report(void)
{
    if(!zcd.enabled)return;
    unsigned i;
    uint64_t attributed=0;
    for(i=0;i<ZCD_PHASES;i++)attributed+=zcd.exclusive[i];
    if(zcd.active || zcd.depth || !zcd.sampled || attributed>zcd.frame_ticks)zcd.failed=1;
    if(zcd.phase_pmu_enabled)for(unsigned j=0;j<ZCD_PMU_EVENTS;j++) {
        uint64_t sum=0;
        for(i=0;i<ZCD_PHASES;i++)sum+=zcd.phase_pmu[i][j];
        if(sum>zcd.phase_pmu_total[j])zcd.failed=1;
    }
    fprintf(stderr,"POKE_DRAW_PROFILE {\"version\":1,\"valid\":%s,\"clock\":\"%s\","
        "\"ticks_per_second\":%u,\"warmup\":30,\"completed_draws\":%u,"
        "\"sample_period\":%u,\"sampled_draws\":%u,\"frame_ticks\":%llu,"
        "\"residual_ticks\":%llu,\"tick_pair_min\":%u,\"exclusive_ticks\":{",
        zcd.failed?"false":"true",
#ifdef __riscv
        "rdcycle_nominal_50MHz",50000000u,
#else
        "CLOCK_MONOTONIC",1000000000u,
#endif
        zcd.completed,zcd.period,zcd.sampled,(unsigned long long)zcd.frame_ticks,
        (unsigned long long)(attributed<=zcd.frame_ticks?zcd.frame_ticks-attributed:0),zcd.tick_min);
    for(i=0;i<ZCD_PHASES;i++)fprintf(stderr,"%s\"%s\":%llu",i?",":"",zcd_names[i],(unsigned long long)zcd.exclusive[i]);
    fputs("},\"calls\":{",stderr);
    for(i=0;i<ZCD_PHASES;i++)fprintf(stderr,"%s\"%s\":%llu",i?",":"",zcd_names[i],(unsigned long long)zcd.calls[i]);
    fputc('}',stderr);
#ifdef __riscv
    static const char *const names[]={"all_cycles","all_instructions","all_icache_misses","all_dcache_misses","all_memory_fetches","all_branch_misses"};
    fputs(",\"render_pmu\":{",stderr);
    for(i=0;i<6;i++)fprintf(stderr,"%s\"%s\":%llu",i?",":"",names[i],(unsigned long long)zcd.pmu[i]);
    fputc('}',stderr);
#endif
    if(zcd.phase_pmu_enabled) {
        fputs(",\"phase_pmu\":{\"scope\":\"all_privilege_modes\",\"totals\":{",stderr);
        for(unsigned j=0;j<ZCD_PMU_EVENTS;j++)fprintf(stderr,"%s\"%s\":%llu",j?",":"",zcd_pmu_names[j],(unsigned long long)zcd.phase_pmu_total[j]);
        fputs("},\"exclusive\":{",stderr);
        for(i=0;i<ZCD_PHASES;i++) {
            fprintf(stderr,"%s\"%s\":{",i?",":"",zcd_names[i]);
            for(unsigned j=0;j<ZCD_PMU_EVENTS;j++)fprintf(stderr,"%s\"%s\":%llu",j?",":"",zcd_pmu_names[j],(unsigned long long)zcd.phase_pmu[i][j]);
            fputc('}',stderr);
        }
        fputs("},\"residual\":{",stderr);
        for(unsigned j=0;j<ZCD_PMU_EVENTS;j++) {
            uint64_t sum=0;
            for(i=0;i<ZCD_PHASES;i++)sum+=zcd.phase_pmu[i][j];
            fprintf(stderr,"%s\"%s\":%llu",j?",":"",zcd_pmu_names[j],(unsigned long long)(sum<=zcd.phase_pmu_total[j]?zcd.phase_pmu_total[j]-sum:0));
        }
        fputs("}}",stderr);
    }
    fputs("}\n",stderr);
}
static void zcd_frame_begin(void)
{
    if(!zcd.initialized) {
        const char *f=getenv("POKE_DRAW_PROFILE"),*p=getenv("POKE_DRAW_SAMPLE");
        zcd.initialized=1;zcd.enabled=f && !strcmp(f,"1");zcd.period=16;
        const char *pmu=getenv("POKE_DRAW_PMU");
        zcd.phase_pmu_enabled=ZCD_PHASE_PMU_AVAILABLE && pmu && !strcmp(pmu,"1");
        if(p && *p) { char *end;unsigned long n=strtoul(p,&end,10);
            if(!*end && n && n<=1000000)zcd.period=(unsigned)n;
            else { zcd.failed=1;zcd.enabled=0; } }
        if(zcd.enabled) {
            if(atexit(zcd_report)) { zcd.failed=1;zcd.enabled=0;return; }
            zcd.tick_min=UINT_MAX;
            for(unsigned i=0;i<32;i++) { uint32_t a=ZCD_READ_TICK(),b=ZCD_READ_TICK();
                if((uint32_t)(b-a)<zcd.tick_min)zcd.tick_min=(uint32_t)(b-a); }
        }
    }
    if(!zcd.enabled || zcd.failed)return;
    if(zcd.active || zcd.depth) { zcd.failed=1;return; }
    zcd.active=zcd.completed>=30 && (zcd.completed-30)%zcd.period==0;
    if(zcd.active) {
#ifdef __riscv
        zcd_pmu_read(zcd.pmu_start);
#endif
        if(zcd.phase_pmu_enabled)ZCD_READ_PHASE_PMU(zcd.phase_pmu_start);
        zcd.frame_start=ZCD_READ_TICK();
    }
}
static inline void zcd_begin(unsigned id)
{
    if(!zcd.active || zcd.failed)return;
    if(id>=ZCD_PHASES || zcd.depth>=8) { zcd.failed=1;return; }
    zcd.stack[zcd.depth].id=id;zcd.stack[zcd.depth].children=0;
    if(zcd.phase_pmu_enabled) {
        memset(zcd.stack[zcd.depth].pmu_children,0,sizeof(zcd.stack[zcd.depth].pmu_children));
        ZCD_READ_PHASE_PMU(zcd.stack[zcd.depth].pmu_begin);
    }
    zcd.stack[zcd.depth].begin=ZCD_READ_TICK();zcd.depth++;
}
static inline void zcd_end(unsigned id)
{
    if(!zcd.active || zcd.failed)return;
    uint32_t end=ZCD_READ_TICK();
    uint32_t pmu_end[ZCD_PMU_EVENTS];
    if(zcd.phase_pmu_enabled)ZCD_READ_PHASE_PMU(pmu_end);
    if(!zcd.depth || zcd.stack[zcd.depth-1].id!=id) { zcd.failed=1;return; }
    --zcd.depth;
    uint32_t dt=end-zcd.stack[zcd.depth].begin;
    if(zcd.stack[zcd.depth].children>dt) { zcd.failed=1;return; }
    if(zcd.phase_pmu_enabled)for(unsigned j=0;j<ZCD_PMU_EVENTS;j++) {
        uint32_t delta=pmu_end[j]-zcd.stack[zcd.depth].pmu_begin[j];
        if(zcd.stack[zcd.depth].pmu_children[j]>delta) { zcd.failed=1;return; }
        zcd.phase_pmu[id][j]+=delta-zcd.stack[zcd.depth].pmu_children[j];
        if(zcd.depth)zcd.stack[zcd.depth-1].pmu_children[j]+=delta;
    }
    zcd.exclusive[id]+=dt-zcd.stack[zcd.depth].children;zcd.calls[id]++;
    if(zcd.depth)zcd.stack[zcd.depth-1].children+=dt;
}
static void zcd_frame_end(void)
{
    if(!zcd.enabled || zcd.failed)return;
    if(zcd.depth) { zcd.failed=1;return; }
    if(zcd.active) {
        zcd.frame_ticks+=(uint32_t)(ZCD_READ_TICK()-zcd.frame_start);
#ifdef __riscv
        uint32_t p[6];zcd_pmu_read(p);
        for(unsigned i=0;i<6;i++)zcd.pmu[i]+=(uint32_t)(p[i]-zcd.pmu_start[i]);
#endif
        if(zcd.phase_pmu_enabled) {
            uint32_t p[ZCD_PMU_EVENTS];ZCD_READ_PHASE_PMU(p);
            for(unsigned j=0;j<ZCD_PMU_EVENTS;j++)zcd.phase_pmu_total[j]+=(uint32_t)(p[j]-zcd.phase_pmu_start[j]);
        }
        zcd.sampled++;zcd.active=0;
    }
    zcd.completed++;
}
#define ZCD_CALL(id,call) do { zcd_begin(id);call;zcd_end(id); } while(0)
#define ZCD_BEGIN(id) zcd_begin(id)
#define ZCD_END(id) zcd_end(id)
#define ZCD_FRAME_BEGIN() zcd_frame_begin()
#define ZCD_FRAME_END() zcd_frame_end()
#else
#define ZCD_CALL(id,call) do { call; } while(0)
#define ZCD_BEGIN(id) ((void)0)
#define ZCD_END(id) ((void)0)
#define ZCD_FRAME_BEGIN() ((void)0)
#define ZCD_FRAME_END() ((void)0)
#endif
#endif
