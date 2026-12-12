/* SPDX-License-Identifier: GPL-2.0-only */
#include <stdint.h>
#include <stdio.h>
static uint64_t counter(unsigned n) {
    uint32_t hi,lo,again;
#define C(n) case n: do { __asm__ volatile("csrr %0, %1" : "=r"(hi) : "i"(0xc80+n)); \
    __asm__ volatile("csrr %0, %1" : "=r"(lo) : "i"(0xc00+n)); \
    __asm__ volatile("csrr %0, %1" : "=r"(again) : "i"(0xc80+n)); } while(hi!=again); break
    switch(n) { C(0); C(2); C(3); C(4); C(5); C(6); C(7); C(8); C(9); C(10); C(11); C(12);
        C(13); C(14); C(15); C(16); C(17); C(18); C(19); C(20); C(21); C(22); C(23);
        C(24); C(25); C(26); C(27); C(28); C(29); C(30); C(31); default:return 0; }
    return ((uint64_t)hi<<32)|lo;
}
int main(void) {
    static const char *names[]={"cycles","time (not implemented)","instructions","icache-hits",
        "dcache-hits","load-requests","store-requests","branch-misses","pipeline-flushes",
        "icache-misses","memory-fetches","uncached-accesses","dcache-misses",
        "mshr-load-occupancy","mshr-full-stalls","mshr-line-occupancy","mshr-filled",
        "mshr-store-waits","mshr-wb-waits","mshr-bus-waits","bus-lfb-inflight",
        "bus-lfb-requests","bus-ifetch-inflight","bus-ifetch-requests","bus-dread-inflight",
        "bus-dread-requests","bus-write-inflight","bus-write-requests","bus-ar-stalls",
        "bus-single-waits","sdram-full-waits","sdram-lcd-waits"};
    puts("System-wide counters since reset (sequential 64-bit snapshots)");
    for(unsigned n=0;n<32;n++) if(n!=1)
        printf("%-20s %llu\n",names[n],(unsigned long long)counter(n));
    return 0;
}
