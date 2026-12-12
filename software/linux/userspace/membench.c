/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * zcore-membench: memory-system microbenchmarks that check the Z-Core
 * hardware counters against values predicted from the cache geometry.
 *
 * Geometry: 16-byte lines; 32 KiB 2-way write-back, write-allocate D-cache;
 * 32 KiB 2-way I-cache with a next-line prefetcher. A plain cacheable load
 * miss takes one of four MLOAD entries (one per load) and up to four line
 * reads are in flight. Store misses refill through the blocking single-port
 * path. Stores and uncached loads wait while load misses are queued.
 *
 * Each kernel warms up, then brackets its timed part with counter snapshots
 * (User aliases 0xC00+n, read high/low/high). The counters count in every
 * privilege mode, so the 100 Hz timer tick adds traffic. Measured on the
 * board, a tick runs about 7,800 instructions; once a kernel has evicted its
 * lines it costs up to about 230 line requests per data source and 1,300
 * code lines. The checks allow 3% plus 300 data and 1,500 code line requests
 * and 10,000 instructions per tick.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <termios.h>
#include <unistd.h>

#define LINE        16u
#define REGION      (1u << 20)
#define NLINES      (REGION / LINE)
#define ARR         (256u << 10)
#define ARR_WORDS   (ARR / 4u)
#define ARR_LINES   (ARR / LINE)
#define CODE_LINES  4096u
#define CPU_HZ      50000000.0
#define TICK        (CPU_HZ / 100.0)
#define DATA_TICK   300.0
#define CODE_TICK   1500.0
#define INSN_TICK   10000.0
#define TIMER_LO    0x04002000u

enum { CYC = 0, INS = 2, LDS = 5, STS = 6, UNC = 11, DCM = 12,
       MLOAD = 13, MFULL = 14, MLINE = 15, MFILL = 16, MSTW = 17, MWBW = 18, MBUSW = 19,
       LFBI = 20, LFBR = 21, IFI = 22, IFR = 23, DRI = 24, DRR = 25, WRI = 26, WRR = 27,
       ARST = 28, SWAIT = 29, SDF = 30, SDL = 31 };

#ifdef __riscv
#define RD(n) do { uint32_t h, l, h2; do { \
    __asm__ volatile("csrr %0, %1" : "=r"(h) : "i"(0xc80 + n)); \
    __asm__ volatile("csrr %0, %1" : "=r"(l) : "i"(0xc00 + n)); \
    __asm__ volatile("csrr %0, %1" : "=r"(h2) : "i"(0xc80 + n)); \
    } while (h != h2); v[n] = ((uint64_t)h << 32) | l; } while (0)
static void snap(uint64_t *v)
{
    RD(0); RD(2); RD(3); RD(4); RD(5); RD(6); RD(7); RD(8); RD(9); RD(10);
    RD(11); RD(12); RD(13); RD(14); RD(15); RD(16); RD(17); RD(18); RD(19);
    RD(20); RD(21); RD(22); RD(23); RD(24); RD(25); RD(26); RD(27); RD(28);
    RD(29); RD(30); RD(31);
    v[1] = 0;
}
#else
#include <time.h>
static void snap(uint64_t *v)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    memset(v, 0, 32 * sizeof(*v));
    v[0] = (uint64_t)t.tv_sec * 50000000ull + (uint64_t)t.tv_nsec / 20u;
}
#endif

static uint8_t *region;
static uint32_t resident_buf[2048];
static uint64_t t0[32], d[32];
static int nchk, nfail, ninv, ninvfail, cycle_ok;
static volatile uint32_t sink;
static double mshr_k[9], line_k[9], cpa_k[9];
static double ar_chase1 = -1.0, lfb_add = -1.0;

static double C(int i) { return (double)d[i]; }
static double ticks(void) { return C(CYC) / TICK + 1.0; }
static double dallow(void) { return ticks() * DATA_TICK; }
static double callow(void) { return ticks() * CODE_TICK; }

static void begin(void) { snap(t0); }
static void end(void)
{
    uint64_t t1[32];
    snap(t1);
    for (int i = 0; i < 32; i++) d[i] = t1[i] - t0[i];
}

static void check(const char *what, double m, double lo, double hi)
{
    int ok = m >= lo && m <= hi;
    nchk++;
    if (!ok) nfail++;
    if (hi > 1e29)
        printf("   %-4s %-38s %14.3f   expect >= %.3f\n", ok ? "ok" : "FAIL", what, m, lo);
    else
        printf("   %-4s %-38s %14.3f   expect %.3f .. %.3f\n", ok ? "ok" : "FAIL", what, m, lo, hi);
}
static void near(const char *what, double m, double expect, double allow)
{
    check(what, m, expect * 0.97 - allow, expect * 1.03 + allow);
}
static void atmost(const char *what, double m, double hi) { check(what, m, 0.0, hi); }
static void atleast(const char *what, double m, double lo) { check(what, m, lo, 1e30); }

static void inv(const char *what, int ok)
{
    ninv++;
    if (!ok) {
        ninvfail++;
        nfail++;
        printf("   FAIL invariant: %s\n", what);
    }
}

static void invariants(void)
{
    double c = C(CYC);
    static const int src[4][2] = { {LFBI, LFBR}, {IFI, IFR}, {DRI, DRR}, {WRI, WRR} };
    inv("MSHR loads waiting <= 16 per cycle", C(MLOAD) <= 16.0 * c);
    inv("MSHR lines in use <= 4 per cycle", C(MLINE) <= 4.0 * c);
    inv("filled lines <= lines in use", C(MFILL) <= C(MLINE));
    inv("line reads in flight <= lines in use", C(LFBI) <= C(MLINE));
    inv("D-side single reads in flight <= cycles", C(DRI) <= 1.02 * c);
    inv("I-side reads in flight <= 2 per cycle", C(IFI) <= 2.02 * c);
    inv("writes in flight <= 4 per cycle", C(WRI) <= 4.0 * c);
    inv("line reads in flight <= 4 per cycle", C(LFBI) <= 4.0 * c);
    for (int i = 0; i < 4; i++)
        inv("in flight >= 3 cycles per request", C(src[i][0]) >= 3.0 * C(src[i][1]));
    inv("wait counters <= cycles", C(MFULL) <= c && C(MSTW) <= c && C(MWBW) <= c &&
        C(MBUSW) <= c && C(ARST) <= c && C(SWAIT) <= c && C(SDF) <= c && C(SDL) <= c);
    inv("line reads imply MSHR lines in use", C(LFBR) == 0 || C(MLINE) > 0);
}

static double ratio(double a, double b) { return b > 0 ? a / b : 0.0; }

static void report(const char *name, const char *desc, double acc, double bytes)
{
    double c = C(CYC), reads = C(LFBR) + C(IFR) + C(DRR);
    static const char *sn[4] = { "line fills", "I-side", "D-side", "writes" };
    printf("\n-- %s: %s\n", name, desc);
    printf("   cycles %llu, instructions %llu", (unsigned long long)d[CYC],
           (unsigned long long)d[INS]);
    if (acc > 0) printf(", cycles per access %.2f", c / acc);
    if (bytes > 0) printf(", %.2f MB/s", bytes / (c / CPU_HZ) / 1e6);
    printf("\n   MSHR   lines %.3f of 4 (%.4f filled), loads waiting %.3f of 16, line-cycles per fill %.1f\n",
           C(MLINE) / c, C(MFILL) / c, C(MLOAD) / c, ratio(C(MLINE), C(LFBR)));
    printf("          waits: full %.2f%%, store behind load %.3f%%, read held by write buffer %.3f%%, by bus %.3f%%\n",
           100.0 * C(MFULL) / c, 100.0 * C(MSTW) / c, 100.0 * C(MWBW) / c, 100.0 * C(MBUSW) / c);
    printf("   bus    %-12s %9s %11s %8s\n", "source", "in flight", "requests", "cyc/req");
    for (int i = 0; i < 4; i++)
        printf("          %-12s %9.3f %11llu %8.1f\n", sn[i], C(LFBI + 2 * i) / c,
               (unsigned long long)d[LFBR + 2 * i], ratio(C(LFBI + 2 * i), C(LFBR + 2 * i)));
    printf("          AR wait %.2f cycles per read (%.2f%% of cycles); single-port held %.2f%%\n",
           ratio(C(ARST), reads), 100.0 * C(ARST) / c, 100.0 * C(SWAIT) / c);
    printf("   SDRAM  CPU request waited: queue full %.4f%%, LCD %.4f%%\n",
           100.0 * C(SDF) / c, 100.0 * C(SDL) / c);
    printf("   RAW %s", name);
    for (int i = 0; i < 32; i++)
        if (i != 1) printf(" %llu", (unsigned long long)d[i]);
    printf("\n");
    invariants();
}

static void flush_out(void)
{
    fflush(stdout);
    tcdrain(STDOUT_FILENO);
}

/* ---- data structures ---- */
static uint32_t rnd = 0x2545f491u;
static uint32_t xr(void)
{
    rnd ^= rnd << 13;
    rnd ^= rnd >> 17;
    rnd ^= rnd << 5;
    return rnd;
}

#define LP(i) ((uint32_t *)(region + (size_t)(i) * LINE))

/* One random cycle through every line of the region (Sattolo). */
static void ensure_cycle(void)
{
    uint32_t i;
    if (cycle_ok) return;
    for (i = 0; i < NLINES; i++) LP(i)[2] = i;
    for (i = NLINES - 1; i > 0; i--) {
        uint32_t j = xr() % i, t = LP(i)[2];
        LP(i)[2] = LP(j)[2];
        LP(j)[2] = t;
    }
    for (i = 0; i < NLINES; i++) *(void **)LP(i) = LP(LP(i)[2]);
    cycle_ok = 1;
}

static void *walk(void *p, uint32_t n)
{
    while (n--) p = *(void **)p;
    return p;
}

static void *starts[8];
static void find_starts(void)
{
    void *p = LP(0);
    for (int k = 0; k < 8; k++) {
        starts[k] = p;
        p = walk(p, NLINES / 8);
    }
}

static uintptr_t chase2(uint32_t n)
{
    void *a = starts[0], *b = starts[4];
    while (n--) { a = *(void **)a; b = *(void **)b; }
    return (uintptr_t)a ^ (uintptr_t)b;
}

static uintptr_t chase4(uint32_t n)
{
    void *a = starts[0], *b = starts[2], *c = starts[4], *e = starts[6];
    while (n--) { a = *(void **)a; b = *(void **)b; c = *(void **)c; e = *(void **)e; }
    return (uintptr_t)a ^ (uintptr_t)b ^ (uintptr_t)c ^ (uintptr_t)e;
}

static uintptr_t chase8(uint32_t n)
{
    void *a = starts[0], *b = starts[1], *c = starts[2], *e = starts[3];
    void *f = starts[4], *g = starts[5], *h = starts[6], *k = starts[7];
    while (n--) {
        a = *(void **)a; b = *(void **)b; c = *(void **)c; e = *(void **)e;
        f = *(void **)f; g = *(void **)g; h = *(void **)h; k = *(void **)k;
    }
    return (uintptr_t)a ^ (uintptr_t)b ^ (uintptr_t)c ^ (uintptr_t)e ^
           (uintptr_t)f ^ (uintptr_t)g ^ (uintptr_t)h ^ (uintptr_t)k;
}

/* One load per line, eight lines issued before any value is used. */
static uint32_t read_lines(uint32_t passes)
{
    uint32_t s = 0;
    for (uint32_t p = 0; p < passes; p++)
        for (uint8_t *q = region; q < region + REGION; q += 8 * LINE) {
#ifdef __riscv
            __asm__ volatile(
                "lw t0, 0(%1)\n\tlw t1, 16(%1)\n\tlw t2, 32(%1)\n\tlw t3, 48(%1)\n\t"
                "lw t4, 64(%1)\n\tlw t5, 80(%1)\n\tlw t6, 96(%1)\n\tlw a7, 112(%1)\n\t"
                "add %0, %0, t0\n\tadd %0, %0, t1\n\tadd %0, %0, t2\n\tadd %0, %0, t3\n\t"
                "add %0, %0, t4\n\tadd %0, %0, t5\n\tadd %0, %0, t6\n\tadd %0, %0, a7"
                : "+r"(s) : "r"(q) : "t0", "t1", "t2", "t3", "t4", "t5", "t6", "a7", "memory");
#else
            const uint32_t *w = (const uint32_t *)q;
            s += w[0] + w[4] + w[8] + w[12] + w[16] + w[20] + w[24] + w[28];
#endif
        }
    return s;
}

/* Every word, eight loads (two lines) issued before any value is used. */
static uint32_t read_words(uint32_t passes)
{
    uint32_t s = 0;
    for (uint32_t p = 0; p < passes; p++)
        for (uint8_t *q = region; q < region + REGION; q += 2 * LINE) {
#ifdef __riscv
            __asm__ volatile(
                "lw t0, 0(%1)\n\tlw t1, 4(%1)\n\tlw t2, 8(%1)\n\tlw t3, 12(%1)\n\t"
                "lw t4, 16(%1)\n\tlw t5, 20(%1)\n\tlw t6, 24(%1)\n\tlw a7, 28(%1)\n\t"
                "add %0, %0, t0\n\tadd %0, %0, t1\n\tadd %0, %0, t2\n\tadd %0, %0, t3\n\t"
                "add %0, %0, t4\n\tadd %0, %0, t5\n\tadd %0, %0, t6\n\tadd %0, %0, a7"
                : "+r"(s) : "r"(q) : "t0", "t1", "t2", "t3", "t4", "t5", "t6", "a7", "memory");
#else
            const uint32_t *w = (const uint32_t *)q;
            s += w[0] + w[1] + w[2] + w[3] + w[4] + w[5] + w[6] + w[7];
#endif
        }
    return s;
}

#define NOLIB __attribute__((noinline, optimize("no-tree-loop-distribute-patterns")))

NOLIB static void write_words(uint32_t passes)
{
    for (uint32_t p = 0; p < passes; p++)
        for (uint32_t *q = (uint32_t *)region; q < (uint32_t *)(region + REGION); q += 4) {
            q[0] = p; q[1] = p; q[2] = p; q[3] = p;
        }
}

NOLIB static void rmw_words(uint32_t passes)
{
    for (uint32_t p = 0; p < passes; p++)
        for (volatile uint32_t *q = (uint32_t *)region; q < (uint32_t *)(region + REGION); q++)
            *q += 1;
}

static uint32_t *sa, *sb, *sc;
NOLIB static void copy_words(uint32_t reps)
{
    for (uint32_t r = 0; r < reps; r++)
        for (uint32_t i = 0; i < ARR_WORDS; i++) sc[i] = sa[i];
}

NOLIB static void add_words(uint32_t reps)
{
    for (uint32_t r = 0; r < reps; r++)
        for (uint32_t i = 0; i < ARR_WORDS; i++) sc[i] = sa[i] + sb[i];
}

static void place(int padded)
{
    sa = (uint32_t *)region;
    sb = (uint32_t *)(region + ARR + (padded ? 5u << 10 : 0));
    sc = (uint32_t *)(region + 2 * ARR + (padded ? 10u << 10 : 0));
}

/* 64 KiB of straight-line, uncompressed code: twice the I-cache. */
__attribute__((noinline)) static void bigcode(void)
{
#ifdef __riscv
    __asm__ volatile(".option push\n\t.option norvc\n\t.rept 16384\n\taddi t0, t0, 1\n\t.endr\n\t.option pop"
                     ::: "t0");
#else
    __asm__ volatile(".rept 16384\n\tnop\n\t.endr");
#endif
}

NOLIB static void dirty_and_clean(uint32_t words, uint32_t reps)
{
    uint32_t *q = (uint32_t *)region;
    for (uint32_t r = 0; r < reps; r++) {
        for (uint32_t i = 0; i < words; i++) q[i] = r + i;
#ifdef __riscv
        __asm__ volatile("fence.i" ::: "memory");
#endif
    }
}

static uint32_t spin(uint32_t n)
{
    uint32_t x = 1;
    while (n--) {
        x = (x ^ 0x5a5a5a5au) + 3u;
        __asm__ volatile("" : "+r"(x));
    }
    return x;
}

/* ---- kernels ---- */
static void k_idle(void)
{
    begin();
    sink = spin(2500000);
    end();
    report("idle", "register-only loop: background from the timer tick", 0, 0);
    double m = C(CYC) / 1e6;
    printf("   background per million cycles: line fills %.0f, I-side %.0f, D-side %.0f, writes %.0f\n",
           C(LFBR) / m, C(IFR) / m, C(DRR) / m, C(WRR) / m);
    atmost("bus requests (all sources)", C(LFBR) + C(IFR) + C(DRR) + C(WRR), dallow() + callow());
}

static void k_resident(void)
{
    uint32_t s = 0;
    for (int w = 0; w < 4; w++)
        for (int i = 0; i < 2048; i++) resident_buf[i] += i;
    begin();
    for (int p = 0; p < 256; p++)
        for (int i = 0; i < 2048; i++) { s += resident_buf[i]; resident_buf[i] = s; }
    end();
    sink = s;
    report("resident", "8 KiB load+store loop, 256 passes (hits only)", 2.0 * 256 * 2048, 0);
    atmost("bus-lfb-requests", C(LFBR), dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    atmost("bus-write-requests", C(WRR), dallow());
    atmost("mshr-load-occupancy (background fills)", C(MLOAD), 100.0 * dallow());
}

static void k_chase1(void)
{
    double a = 2.0 * NLINES;
    ensure_cycle();
    void *p = walk(LP(0), NLINES);
    begin();
    p = walk(p, 2 * NLINES);
    end();
    sink = (uint32_t)(uintptr_t)p;
    report("chase1", "1 dependent chain, random 16-byte lines over 1 MiB, 131072 loads", a, 0);
    near("bus-lfb-requests (one per load)", C(LFBR), a, dallow());
    near("dcache-misses", C(DCM), a, dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    atmost("bus-write-requests", C(WRR), dallow());
    check("mshr-load-occupancy / cycles", C(MLOAD) / C(CYC), 0.5, 1.02);
    atmost("mshr-line-occupancy / cycles", C(MLINE) / C(CYC), 1.02);
    atmost("bus-lfb-inflight / cycles", C(LFBI) / C(CYC), 1.02);
    atmost("mshr-full-stalls / cycles", C(MFULL) / C(CYC), 0.002);
    atmost("bus-write-inflight / cycles", C(WRI) / C(CYC), 0.02);
    mshr_k[1] = C(MLOAD) / C(CYC);
    line_k[1] = C(MLINE) / C(CYC);
    cpa_k[1] = C(CYC) / a;
    ar_chase1 = ratio(C(ARST), C(LFBR) + C(IFR) + C(DRR));
}

static void k_chasek(int k)
{
    char name[16], desc[96];
    double a = 2.0 * NLINES;
    uint32_t n = (uint32_t)(a / k);
    uintptr_t r;
    ensure_cycle();
    find_starts();
    begin();
    r = k == 2 ? chase2(n) : k == 4 ? chase4(n) : chase8(n);
    end();
    sink = (uint32_t)r;
    snprintf(name, sizeof(name), "chase%d", k);
    snprintf(desc, sizeof(desc), "%d independent chains over 1 MiB, 131072 loads in total", k);
    report(name, desc, a, 0);
    near("bus-lfb-requests (one per load)", C(LFBR), a, dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    atmost("bus-write-requests", C(WRR), dallow());
    mshr_k[k] = C(MLOAD) / C(CYC);
    line_k[k] = C(MLINE) / C(CYC);
    cpa_k[k] = C(CYC) / a;
    atmost("mshr-load-occupancy / cycles", mshr_k[k], k < 4 ? k + 0.02 : 4.0);
    int prev = k == 2 ? 1 : k == 4 ? 2 : 4;
    if (mshr_k[prev] > 0) {
        char w[64];
        snprintf(w, sizeof(w), "MSHR loads above chase%d (%.3f)", prev, mshr_k[prev]);
        atleast(w, mshr_k[k], k == 8 ? mshr_k[prev] : 1.3 * mshr_k[prev]);
        snprintf(w, sizeof(w), "MSHR lines above chase%d (%.3f)", prev, line_k[prev]);
        atleast(w, line_k[k], k == 8 ? 0.9 * line_k[prev] : 1.2 * line_k[prev]);
    }
    if (k == 8) {
        atleast("mshr-load-occupancy / cycles (full)", mshr_k[k], 3.0);
        atleast("mshr-full-stalls / cycles", C(MFULL) / C(CYC), 0.2);
    } else {
        atmost("mshr-full-stalls / cycles", C(MFULL) / C(CYC), 0.002);
    }
}
static void k_chase2(void) { k_chasek(2); }
static void k_chase4(void) { k_chasek(4); }
static void k_chase8(void) { k_chasek(8); }

static void k_seqread(void)
{
    double lines = 2.0 * NLINES;
    sink = read_lines(1);
    begin();
    sink = read_lines(2);
    end();
    report("seqread", "one load per line, 8 lines ahead, 2 passes over 1 MiB", lines, lines * LINE);
    near("bus-lfb-requests (one per line)", C(LFBR), lines, dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    atmost("bus-write-requests", C(WRR), dallow());
    atleast("mshr-load-occupancy / cycles", C(MLOAD) / C(CYC), 2.0);
}

static void k_seqread4(void)
{
    double lines = 2.0 * NLINES;
    sink = read_words(1);
    begin();
    sink = read_words(2);
    end();
    report("seqread4", "every word, 2 passes over 1 MiB (4 loads per line)", 4 * lines, lines * LINE);
    near("bus-lfb-requests (one per line)", C(LFBR), lines, dallow());
    check("dcache-misses (1 to 4 per line)", C(DCM), lines * 0.97 - dallow(), 4.0 * lines * 1.03 + dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    atmost("bus-write-requests", C(WRR), dallow());
    /* The four loads of a line share one MSHR entry, so both lines of each
     * 8-load group are in flight together (one entry per load: 0.72, 50.4). */
    atleast("mshr-line-occupancy / cycles", C(MLINE) / C(CYC), 1.1);
    atmost("cycles per line", C(CYC) / lines, 40.0);
}

static void k_seqwrite(void)
{
    double lines = 2.0 * NLINES;
    cycle_ok = 0;
    write_words(1);
    begin();
    write_words(2);
    end();
    report("seqwrite", "store every word, 2 passes over 1 MiB", 4 * lines, lines * LINE);
    near("bus-lfb-requests (store-miss line fills)", C(LFBR), lines, dallow());
    near("bus-write-requests (dirty evictions)", C(WRR), lines, dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    atmost("mshr-load-occupancy (background fills)", C(MLOAD), 100.0 * dallow());
    /* Store misses retire into MSHR entries and overlap (blocking refills
     * through the D-side port: 0.02 lines in use, 72.1 cycles per line). */
    atleast("mshr-line-occupancy / cycles", C(MLINE) / C(CYC), 0.5);
    atmost("cycles per line", C(CYC) / lines, 60.0);
}

static void k_rmw(void)
{
    double lines = 2.0 * NLINES;
    cycle_ok = 0;
    rmw_words(1);
    begin();
    rmw_words(2);
    end();
    report("rmw", "load, add, store every word, 2 passes over 1 MiB", 8 * lines, lines * LINE);
    near("bus-lfb-requests (load misses)", C(LFBR), lines, dallow());
    near("bus-write-requests (dirty evictions)", C(WRR), lines, dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    /* Each store takes its data from its load (through the add), so it
     * reaches MEM after the load completed and never waits behind it. */
    atmost("mshr-store-waits / cycles", C(MSTW) / C(CYC), 0.01);
}

NOLIB static void war_words(uint32_t passes)
{
    for (uint32_t p = 0; p < passes; p++)
        for (uint8_t *q = region; q < region + REGION; q += LINE) {
#ifdef __riscv
            uint32_t t;
            __asm__ volatile("lw %0, 0(%1)\n\tsw %2, 4(%1)" : "=&r"(t) : "r"(q), "r"(p) : "memory");
            sink += t;
#else
            sink += ((volatile uint32_t *)q)[0];
            ((volatile uint32_t *)q)[1] = p;
#endif
        }
}

static void k_war(void)
{
    double lines = 2.0 * NLINES;
    cycle_ok = 0;
    war_words(1);
    begin();
    war_words(2);
    end();
    report("war", "load word 0, store word 1 of each line (store independent of the load), 2 passes",
           2 * lines, lines * LINE);
    near("bus-lfb-requests (one per line)", C(LFBR), lines, dallow());
    near("bus-write-requests (dirty evictions)", C(WRR), lines, dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    /* The store may not merge ahead of the older load of its line. */
    atleast("mshr-store-waits (store behind its line's load)", C(MSTW), lines);
}

static void k_copy(void)
{
    double lines = 2.0 * ARR_LINES;
    cycle_ok = 0;
    place(1);
    copy_words(1);
    begin();
    copy_words(2);
    end();
    report("copy", "c[i] = a[i], 256 KiB arrays, 2 repetitions", 2 * 2.0 * ARR_WORDS, 2 * lines * LINE);
    near("bus-lfb-requests (source and destination lines)", C(LFBR), 2 * lines, dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    near("bus-write-requests (destination lines)", C(WRR), lines, dallow());
    atmost("cycles per line (blocking store misses: 121)", C(CYC) / lines, 105.0);
    printf("   AR wait per read: %.2f here, %.2f in chase1 (no writes)\n",
           ratio(C(ARST), C(LFBR) + C(IFR) + C(DRR)), ar_chase1);
}

static void k_add(void)
{
    double lines = 2.0 * ARR_LINES;
    cycle_ok = 0;
    place(1);
    add_words(1);
    begin();
    add_words(2);
    end();
    report("add", "c[i] = a[i] + b[i], padded 256 KiB arrays, 2 repetitions", 2 * 3.0 * ARR_WORDS,
           3 * lines * LINE);
    near("bus-lfb-requests (two sources, destination)", C(LFBR), 3 * lines, dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    near("bus-write-requests (destination lines)", C(WRR), lines, dallow());
    atmost("cycles per line (blocking store misses: 171)", C(CYC) / lines, 150.0);
    lfb_add = C(LFBR);
}

static void k_add_aligned(void)
{
    double lines = 2.0 * ARR_LINES;
    cycle_ok = 0;
    place(0);
    add_words(1);
    begin();
    add_words(2);
    end();
    report("add-aligned", "as add, arrays 256 KiB apart (all three map to the same sets)",
           2 * 3.0 * ARR_WORDS, 3 * lines * LINE);
    atleast("bus-lfb-requests (conflict refetches)", C(LFBR), 1.5 * 2 * lines);
    if (lfb_add > 0) printf("   line fills: %.2fx the padded layout\n", C(LFBR) / lfb_add);
}

static void k_icache(void)
{
    double lines = 8.0 * CODE_LINES;
    bigcode();
    begin();
    for (int i = 0; i < 8; i++) bigcode();
    end();
    report("icache", "64 KiB of straight-line code, 8 passes", 8.0 * 16384, 0);
    near("bus-ifetch-requests (one per code line)", C(IFR), lines, callow());
    check("instructions", C(INS), 8.0 * 16384, 8.0 * 16384 * 1.03 + ticks() * INSN_TICK);
    atmost("bus-lfb-requests", C(LFBR), dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    atmost("bus-write-requests", C(WRR), dallow());
}

/*
 * Dirty `kib` of the D-cache, then FENCE.I writes every dirty line back.
 * With 32 KiB both ways of every set are ours, so each line the timer tick
 * brings in costs two refills on the next pass (it evicts the LRU way, then
 * becomes the LRU way itself); with 16 KiB the tick uses the free way.
 */
static void fencei_run(const char *name, uint32_t kib)
{
    uint32_t lines_per = kib * 1024 / LINE;
    double lines = 16.0 * lines_per;
    char desc[96], w[64];
    cycle_ok = 0;
    dirty_and_clean(kib * 256, 1);
    begin();
    dirty_and_clean(kib * 256, 16);
    end();
    snprintf(desc, sizeof(desc), "dirty %u KiB, FENCE.I writes it back; 16 times", kib);
    report(name, desc, 16.0 * kib * 256, lines * LINE);
    snprintf(w, sizeof(w), "bus-write-requests (%u per FENCE.I)", lines_per);
    near(w, C(WRR), lines, dallow());
    if (kib == 32)
        atmost("bus-lfb-requests (tick lines, 3x by LRU)", C(LFBR), 3.0 * dallow());
    else
        atmost("bus-lfb-requests", C(LFBR), dallow());
    atmost("bus-dread-requests", C(DRR), dallow());
    printf("   posted writes: %.2f in flight on average, %.1f cycles each, %.1f cycles per write-back\n",
           ratio(C(WRI), C(CYC)), ratio(C(WRI), C(WRR)), ratio(C(CYC), C(WRR)));
}
static void k_fencei(void) { fencei_run("fencei", 32); }
static void k_fencei_half(void) { fencei_run("fencei-half", 16); }

static void k_uncached(void)
{
    volatile uint32_t *t = (volatile uint32_t *)(uintptr_t)TIMER_LO;
    uint32_t s = 0, n = 65536;
#ifdef __riscv
    s += *t;
    begin();
    for (uint32_t i = 0; i < n; i++) s += *t;
    end();
#else
    (void)t;
    begin();
    end();
#endif
    sink = s;
    report("uncached", "65536 loads of the timer register (MMIO)", n, 0);
    near("bus-dread-requests (one per load)", C(DRR), n, dallow());
    near("uncached-accesses", C(UNC), n, dallow());
    atmost("bus-lfb-requests", C(LFBR), dallow());
    atmost("D-side cycles per read (MMIO, no SDRAM)", ratio(C(DRI), C(DRR)), 15.0);
}

static const struct { const char *name; void (*fn)(void); } kernels[] = {
    {"idle", k_idle}, {"resident", k_resident}, {"chase1", k_chase1}, {"chase2", k_chase2},
    {"chase4", k_chase4}, {"chase8", k_chase8}, {"seqread", k_seqread}, {"seqread4", k_seqread4},
    {"seqwrite", k_seqwrite}, {"rmw", k_rmw}, {"war", k_war}, {"copy", k_copy}, {"add", k_add},
    {"add-aligned", k_add_aligned}, {"icache", k_icache}, {"fencei", k_fencei}, {"fencei-half", k_fencei_half},
    {"uncached", k_uncached},
};
#define NKERNELS (sizeof(kernels) / sizeof(kernels[0]))

int main(int argc, char **argv)
{
    uint64_t start[32], stop[32];
    snap(start);
    if (argc > 1 && (!strcmp(argv[1], "-l") || !strcmp(argv[1], "--help"))) {
        puts("usage: zcore-membench [kernel ...]   (default: all, in this order)");
        for (unsigned i = 0; i < NKERNELS; i++) printf("  %s\n", kernels[i].name);
        return 0;
    }
    region = mmap(NULL, REGION, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (region == MAP_FAILED) {
        perror("zcore-membench: mmap 1 MiB");
        return 2;
    }
    memset(region, 0, REGION);
    printf("zcore-membench: 16-byte lines, 32 KiB D/I-caches, 1 MiB region at %p\n", (void *)region);
    printf("checks allow 3%% plus %.0f data / %.0f code line requests per 10 ms timer tick\n",
           DATA_TICK, CODE_TICK);
    flush_out();
    for (unsigned i = 0; i < NKERNELS; i++) {
        int run = argc == 1;
        for (int a = 1; a < argc; a++)
            if (!strcmp(argv[a], kernels[i].name)) run = 1;
        if (!run) continue;
        kernels[i].fn();
        flush_out();
    }
    printf("\n%d checks, %d failed (%d invariants checked, %d failed)\n", nchk + ninv, nfail, ninv, ninvfail);
    flush_out();
    snap(stop);
    printf("RAW TOTAL");
    for (int i = 0; i < 32; i++)
        if (i != 1) printf(" %llu", (unsigned long long)(stop[i] - start[i]));
    printf("\n");
    return nfail != 0;
}
