/* SPDX-License-Identifier: MIT */
#ifndef ZCORE_LCD_H
#define ZCORE_LCD_H
#include <linux/types.h>
#include <linux/ioctl.h>
#define ZCORE_LCD_WIDTH 320
#define ZCORE_LCD_HEIGHT 240
#define ZCORE_LCD_ID 0x4c434431u
#define ZCORE_LCD_RGB332 1
#define ZCORE_LCD_RGB565 2
#define ZCORE_LCD_BGR555 3
#define ZCORE_LCD_INDEX8 4
#define ZCORE_LCD_NOCOPY 0x100
/* PRESENT: pixels remain caller-owned and may change as soon as the call
 * returns. pitch is in bytes; pixels points at the first pixel of the
 * supplied rectangle. Hardware handles pixel conversion. With the driver's
 * `async` parameter (default on) the rectangle is copied to a kernel buffer
 * and the call returns while the LCD is still being written.
 * ZCORE_LCD_NOCOPY (or'ed into format): zero-copy; the DMA may read the buffer
 * after return, so keep it unchanged until the next ioctl on this device or
 * ZCORE_LCD_WAIT. Older drivers reject the flag with EINVAL. */
struct zcore_lcd_blit {
    __u64 pixels;
    __u32 x, y, width, height, pitch, format;
};
struct zcore_lcd_info { __u32 id, width, height, formats; };
struct zcore_lcd_palette { __u16 rgb565[256]; };
struct zcore_lcd_stats { __u32 busy, bytes_sent; };
struct zcore_lcd_dma_info { __u32 supported, enabled, frames, read_bytes, source_hash; };
struct zcore_lcd_fill { __u32 x, y, width, height, rgb565; };
#define ZCORE_LCD_PRESENT _IOW('L', 0x20, struct zcore_lcd_blit)
#define ZCORE_LCD_GETINFO _IOR('L', 0x21, struct zcore_lcd_info)
#define ZCORE_LCD_PALETTE _IOW('L', 0x22, struct zcore_lcd_palette)
#define ZCORE_LCD_FILL _IOW('L', 0x23, struct zcore_lcd_fill)
#define ZCORE_LCD_GETSTATS _IOR('L', 0x24, struct zcore_lcd_stats)
#define ZCORE_LCD_GETDMAINFO _IOR('L', 0x25, struct zcore_lcd_dma_info)
#define ZCORE_LCD_WAIT _IO('L', 0x26) /* wait for the transfer in flight */
static __inline__ __attribute__((__always_inline__)) __u16 zcore_lcd_bgr555(__u16 p)
{
    unsigned g = (p >> 5) & 31;
    return ((p & 31) << 11) | (((g << 1) | (g >> 4)) << 5) | ((p >> 10) & 31);
}
#endif
