/* SPDX-License-Identifier: MIT
 * Optional completed-frame wall-clock attribution, single SDL main thread.
 * POKE_PROFILE=1 enables it. First 30 completed frames are warmup.
 * This is observability, not an optimization. clock_gettime overhead and the
 * existing tick/logging work are included in total and unattributed time.
 */
#ifndef ZCORE_POKE_PROFILE_H
#define ZCORE_POKE_PROFILE_H
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

enum { ZCP_EVENTS, ZCP_LOGIC, ZCP_DRAW, ZCP_CHECKSUM, ZCP_BLIT,
       ZCP_VBLANK, ZCP_PACING, ZCP_PHASES };
static const char *const zcp_names[] = {
    "events", "MainLoop", "DrawFrame_with_HBlank_callbacks", "checksum", "blit_inclusive",
    "RunDMAsAndVBlank", "pacing"
};
static struct {
    int enabled, active, failed, headless, phase;
    const char *reason;
    unsigned completed, warmup, measured, discarded;
    uint64_t start, phase_start, last, total, residual, steady_start, steady_end;
    uint64_t frame[ZCP_PHASES], sum[ZCP_PHASES];
    unsigned present[ZCP_PHASES], samples[ZCP_PHASES];
} zcp;

static void zcp_fail(const char *reason)
{
    if (!zcp.failed) zcp.reason = reason;
    zcp.failed = 1;
}

static uint64_t zcp_now(void)
{
    struct timespec t;
    uint64_t ns;
    if (clock_gettime(CLOCK_MONOTONIC, &t) != 0) {
        zcp_fail("clock_gettime_failed");
        return 0;
    }
    if (t.tv_sec < 0 || t.tv_nsec < 0 || t.tv_nsec >= 1000000000L ||
        (uint64_t)t.tv_sec > (UINT64_MAX - 999999999ULL) / 1000000000ULL) {
        zcp_fail("invalid_clock_value");
        return 0;
    }
    ns = (uint64_t)t.tv_sec * 1000000000ULL + (uint64_t)t.tv_nsec;
    if (ns < zcp.last) zcp_fail("clock_went_backwards");
    zcp.last = ns;
    return ns;
}

static void zcp_report(void)
{
    unsigned i;
    if (!zcp.enabled) return;
    if (zcp.active) zcp_fail("incomplete_frame");
    if (!zcp.measured) zcp_fail("no_measured_frames");
    fprintf(stderr, "POKE_PROFILE {\"version\":1,\"valid\":%s,"
        "\"reason\":\"%s\",\"clock\":\"CLOCK_MONOTONIC\",\"headless\":%s,"
        "\"warmup_requested\":30,\"warmup_completed\":%u,"
        "\"measured_completed\":%u,\"completed_frames\":%u,\"discarded_iterations\":%u",
        zcp.failed ? "false" : "true", zcp.failed ? zcp.reason : "ok",
        zcp.headless ? "true" : "false", zcp.warmup, zcp.measured,
        zcp.completed, zcp.discarded);
    if (!zcp.failed) {
        uint64_t span = zcp.steady_end - zcp.steady_start;
        fprintf(stderr, ",\"frame_total_ns\":%llu,\"steady_span_ns\":%llu,"
            "\"between_frame_ns\":%llu,\"unattributed_ns\":%llu,\"phase_ns\":{",
            (unsigned long long)zcp.total, (unsigned long long)span,
            (unsigned long long)(span - zcp.total), (unsigned long long)zcp.residual);
        for (i = 0; i < ZCP_PHASES; i++) {
            fprintf(stderr, "%s\"%s\":", i ? "," : "", zcp_names[i]);
            if (zcp.samples[i]) fprintf(stderr, "%llu", (unsigned long long)zcp.sum[i]);
            else fputs("null", stderr); /* skipped phase is not measured zero */
        }
        fputs("},\"phase_samples\":{", stderr);
        for (i = 0; i < ZCP_PHASES; i++)
            fprintf(stderr, "%s\"%s\":%u", i ? "," : "", zcp_names[i], zcp.samples[i]);
        fputc('}', stderr);
    }
    fputs("}\n", stderr);
}

static void zcp_init(int headless)
{
    const char *flag = getenv("POKE_PROFILE");
    zcp.enabled = flag && !strcmp(flag, "1");
    zcp.headless = headless;
    zcp.phase = -1;
    if (zcp.enabled && atexit(zcp_report) != 0) {
        zcp_fail("atexit_registration_failed");
        zcp_report();
        zcp.enabled = 0;
    }
}

static void zcp_begin(void)
{
    if (!zcp.enabled || zcp.failed) return;
    if (zcp.active) { zcp_fail("overlapping_frame"); return; }
    memset(zcp.frame, 0, sizeof(zcp.frame));
    memset(zcp.present, 0, sizeof(zcp.present));
    zcp.active = 1;
    zcp.phase = -1;
    zcp.start = zcp_now();
}

static void zcp_phase_begin(unsigned phase)
{
    if (!zcp.enabled || zcp.failed) return;
    if (!zcp.active || phase >= ZCP_PHASES || zcp.phase != -1 || zcp.present[phase]) {
        zcp_fail("invalid_phase_begin"); return;
    }
    zcp.phase = (int)phase;
    zcp.phase_start = zcp_now();
}

static void zcp_phase_end(unsigned phase)
{
    uint64_t end;
    if (!zcp.enabled || zcp.failed) return;
    if (!zcp.active || phase >= ZCP_PHASES || zcp.phase != (int)phase) {
        zcp_fail("invalid_phase_end"); return;
    }
    end = zcp_now();
    if (zcp.failed) return;
    zcp.frame[phase] = end - zcp.phase_start;
    zcp.present[phase] = 1;
    zcp.phase = -1;
}

static void zcp_cancel(void)
{
    if (!zcp.enabled || zcp.failed) return;
    zcp.discarded++;
    zcp.active = 0;
    zcp.phase = -1;
}

static void zcp_complete(void)
{
    uint64_t end, elapsed, attributed = 0;
    unsigned i;
    if (!zcp.enabled || zcp.failed) return;
    end = zcp_now();
    if (zcp.failed) return;
    if (!zcp.active || zcp.phase != -1) { zcp_fail("invalid_completion"); return; }
    for (i = 0; i < ZCP_PHASES; i++) {
        if (!zcp.present[i] && !(i == ZCP_BLIT && zcp.headless) && i != ZCP_PACING) {
            zcp_fail("missing_phase"); return;
        }
        attributed += zcp.frame[i];
    }
    elapsed = end - zcp.start;
    if (attributed > elapsed) { zcp_fail("negative_residual"); return; }
    zcp.active = 0;
    zcp.completed++;
    if (zcp.completed <= 30) { zcp.warmup++; return; }
    if (UINT64_MAX - zcp.total < elapsed) { zcp_fail("duration_overflow"); return; }
    zcp.measured++;
    if (zcp.measured == 1) zcp.steady_start = zcp.start;
    zcp.steady_end = end;
    zcp.total += elapsed;
    zcp.residual += elapsed - attributed;
    for (i = 0; i < ZCP_PHASES; i++) {
        zcp.sum[i] += zcp.frame[i];
        zcp.samples[i] += zcp.present[i];
    }
}
#endif
