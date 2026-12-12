// SPDX-License-Identifier: GPL-2.0-only
/* Shared with the host command-stream tests; OS primitives supplied by caller. */
/* DT resource starts at GPIO + 0x10; legacy GPIO DATA/DIR are untouched. */
#define CTRL 0x00
#define STATUS 0x04
#define BYTE 0x08
#define RGB565 0x0c
#define RGB332 0x10
#define FILL 0x14
#define COUNT 0x18
#define ID 0x2c
static void __iomem *base;

/* This Z-Core has ordered, single-outstanding uncached MMIO. AXI backpressure
 * waits for FIFO space. Avoid writel's pipeline fence on every packed word.
 * This is specific to this SoC, not a portable relaxed-MMIO assumption. */
static inline __attribute__((always_inline)) void put(unsigned reg, u32 value)
{
    __raw_writel(value, base + reg);
    barrier();
}
static int drain(void)
{
    u32 status;
    /* Acceptance != physical completion: includes final WR edge/hold. */
    return readl_poll_timeout(base + STATUS, status, !(status & 1), 50, 1000000);
}
static void command(u8 c) { put(BYTE, c); }
static void data(u8 d) { put(BYTE, 0x100 | d); }
static void window(u32 x, u32 y, u32 w, u32 h)
{
    u32 end = x + w - 1;
    command(0x2a); data(x >> 8); data(x); data(end >> 8); data(end);
    end = y + h - 1;
    command(0x2b); data(y >> 8); data(y); data(end >> 8); data(end);
    command(0x2c);
}
static bool valid_rect(u32 x, u32 y, u32 w, u32 h)
{
    return w && h && x < ZCORE_LCD_WIDTH && y < ZCORE_LCD_HEIGHT &&
        w <= ZCORE_LCD_WIDTH - x && h <= ZCORE_LCD_HEIGHT - y;
}
static int fill_rect(const struct zcore_lcd_fill *f)
{
    if (!valid_rect(f->x, f->y, f->width, f->height) || f->rgb565 > 65535)
        return -EINVAL;
    window(f->x, f->y, f->width, f->height);
    put(COUNT, f->width * f->height);
    put(FILL, f->rgb565);
    return drain();
}
static int present(const struct zcore_lcd_blit *b, const struct zcore_lcd_palette *pal)
{
    u32 bytes, row, x;
    u64 size;
    const u8 __user *src;
    if (!valid_rect(b->x, b->y, b->width, b->height)) return -EINVAL;
    switch (b->format) {
    case ZCORE_LCD_RGB332: case ZCORE_LCD_INDEX8: bytes = 1; break;
    case ZCORE_LCD_RGB565: case ZCORE_LCD_BGR555: bytes = 2; break;
    default: return -EINVAL;
    }
    if (b->pitch < b->width * bytes || b->pixels > ULONG_MAX) return -EINVAL;
    size = (u64)(b->height - 1) * b->pitch + b->width * bytes;
    if (size > ULONG_MAX || b->pixels > ULONG_MAX - size) return -EINVAL;
    src = (const u8 __user *)(unsigned long)b->pixels;
    /* NOMMU access_ok alone accepts every address. Keep pixel reads in
     * the board's mapped RAM, excluding NULL, ROM and peripheral pages. */
    if (!virt_addr_valid(src) || !virt_addr_valid(src + (size_t)size - 1) ||
        !access_ok(src, size)) return -EFAULT;
    window(b->x, b->y, b->width, b->height);
    for (row = 0; row < b->height; row++) {
        const u8 __user *p = src + (size_t)row * b->pitch;
        x = 0;
        /* Native aligned buffers: one CPU load per packed device write. */
        if (b->format == ZCORE_LCD_RGB332 && !((unsigned long)p & 3)) {
            for (; x + 4 <= b->width; x += 4) {
                u32 word;
                if (get_user(word, (const u32 __user *)__builtin_assume_aligned(p + x, 4))) goto fault;
                put(RGB332, word);
            }
        } else if (b->format == ZCORE_LCD_RGB565 && !((unsigned long)p & 3)) {
            for (; x + 2 <= b->width; x += 2) {
                u32 word;
                if (get_user(word, (const u32 __user *)__builtin_assume_aligned(p + x * 2, 4))) goto fault;
                put(RGB565, word);
            }
        }
        if (b->format == ZCORE_LCD_BGR555 && !((unsigned long)p & 3)) {
            for (; x + 2 <= b->width; x += 2) {
                u32 word;
                if (get_user(word, (const u32 __user *)__builtin_assume_aligned(p + x * 2, 4))) goto fault;
                put(RGB565, zcore_lcd_bgr555(word) |
                    ((u32)zcore_lcd_bgr555(word >> 16) << 16));
            }
        } else if (b->format == ZCORE_LCD_INDEX8 && !((unsigned long)p & 3)) {
            for (; x + 4 <= b->width; x += 4) {
                u32 word;
                if (get_user(word, (const u32 __user *)__builtin_assume_aligned(p + x, 4))) goto fault;
                put(RGB565, pal->rgb565[word & 255] |
                    ((u32)pal->rgb565[(word >> 8) & 255] << 16));
                put(RGB565, pal->rgb565[(word >> 16) & 255] |
                    ((u32)pal->rgb565[word >> 24] << 16));
            }
        }
        for (; x < b->width; ) {
            u32 word = 0;
            unsigned n, count = min_t(u32, 2, b->width - x);
            for (n = 0; n < count; n++, x++) {
                u16 color;
                u8 lo, hi;
                if (get_user(lo, p + x * bytes)) goto fault;
                if (bytes == 2) {
                    if (get_user(hi, p + x * bytes + 1)) goto fault;
                    color = lo | (hi << 8);
                    if (b->format == ZCORE_LCD_BGR555) color = zcore_lcd_bgr555(color);
                } else if (b->format == ZCORE_LCD_INDEX8) color = pal->rgb565[lo];
                else {
                    /* Expand RGB332 tails in registers; never overrun a row. */
                    color = ((lo & 0xe0) << 8) | ((lo & 0xc0) << 5) |
                        ((lo & 0x1c) << 6) | ((lo & 0x1c) << 3) |
                        ((lo & 3) << 3) | ((lo & 3) << 1) | ((lo >> 1) & 1);
                }
                word |= (u32)color << (16 * n);
            }
            if (count == 2) put(RGB565, word);
            else { put(COUNT, 1); put(FILL, word); }
        }
        cond_resched();
    }
    return drain();
fault:
    /* Drain accepted packets before releasing the shared command stream. */
    drain();
    return -EFAULT;
}
