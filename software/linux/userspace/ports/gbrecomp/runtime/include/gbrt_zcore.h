/* SPDX-License-Identifier: MIT */
/* Z-Core additions to the gb-recompiled runtime API. */
#ifndef GBRT_ZCORE_H
#define GBRT_ZCORE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
struct GBContext;

/* Like gb_context_load_rom() but takes ownership of a malloc'd buffer. */
bool gb_context_adopt_rom(struct GBContext* ctx, uint8_t* data, size_t size);

/* 160x144 BGR555 pixels (bit 15 clear), row-major, ready for the LCD engine. */
const uint16_t* gb_get_framebuffer16(struct GBContext* ctx);

/* Frameskip: when disabled the PPU keeps exact timing, LY/STAT and window
 * state but draws no pixels, leaving the previous frame in the buffer. */
void gb_set_render_enabled(struct GBContext* ctx, bool enabled);

#ifdef __cplusplus
}
#endif
#endif
