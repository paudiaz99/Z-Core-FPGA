// SPDX-License-Identifier: GPL-2.0-only
/* Z-Core-only publication: this CPU's FENCE.I cleans the entire write-back
 * D-cache and drains the write buffer before completing (see hardware.md).
 * Generic RISC-V FENCE.I or dma_map_single on this noncoherent port does not
 * establish that contract. DMA is read-only; no post-transfer invalidation.
 *
 * Asynchronous presentation (module parameter `async`, default on):
 * the panel takes ~0.5 us per pixel, so a full 320x200 frame keeps the LCD
 * busy for ~35 ms. Synchronous PRESENT blocked the caller for all of it.
 *
 *  - PRESENT (ABI unchanged): the rectangle is copied into one of two kernel
 *    bounce buffers, the transfer is started and the call returns. The caller
 *    may reuse its buffer at once, exactly as before. The copy goes into the
 *    buffer that is not being read, so it overlaps the previous transfer.
 *  - PRESENT with ZCORE_LCD_NOCOPY in `format`: zero-copy. The DMA reads the
 *    caller's buffer after return; the caller must keep it mapped and
 *    unchanged until its next call on the device (any ioctl waits for the
 *    previous transfer first) or ZCORE_LCD_WAIT. The DMA only reads memory,
 *    so a caller that breaks the rule gets a wrong picture, nothing worse.
 *  - Module parameter `zerocopy` (default off): treat every PRESENT as
 *    NOCOPY. For programs that only write their frame buffer right before
 *    presenting it (SDL games that blit a shadow surface at the end of the
 *    frame: Wolf4SDL, SDLPoP). They skip the bounce copy (~13 ms for a full
 *    RGB565 frame, about as long as the transfer itself). A program that
 *    draws into the buffer while it is still being sent shows a torn frame;
 *    nothing worse. Game wrappers enable it for the games that qualify.
 *  - Every other operation (FILL, palette upload, MMIO path, release, DMA
 *    info) first waits for the transfer in flight.
 *
 * Waiting sleeps for most of the predicted transfer time (learnt per pixel)
 * and only then polls, instead of waking every 50 us for the whole frame.
 * A transfer error found while waiting is logged and returned by the next
 * PRESENT or WAIT. */
#define DMA_CAP 0x20
#define DMA_COMMAND 0x30
#define DMA_STATUS 0x34
#define DMA_SOURCE 0x38
#define DMA_PITCH 0x3c
#define DMA_GEOMETRY 0x40
#define DMA_FORMAT 0x44
#define DMA_FRAMES 0x48
#define DMA_READ_BYTES 0x4c
#define DMA_HASH 0x50
#define DMA_PALETTE 0x3f0
#define BOUNCE_BYTES (ZCORE_LCD_WIDTH * ZCORE_LCD_HEIGHT * 2)
static bool dma_supported;
static bool dma = true;
module_param(dma, bool, 0644);
MODULE_PARM_DESC(dma, "Use read-only LCD DMA when supported (disable for MMIO comparison)");
static bool async = true;
module_param(async, bool, 0644);
MODULE_PARM_DESC(async, "Return from PRESENT while the DMA runs (bounce copy or NOCOPY)");
static bool zerocopy;
module_param(zerocopy, bool, 0644);
MODULE_PARM_DESC(zerocopy, "Treat every PRESENT as ZCORE_LCD_NOCOPY (see lcd-zcore-dma.h)");
static const struct zcore_lcd_palette *loaded_palette;
static void *bounce[2];
static unsigned bounce_free; /* index of the bounce buffer not being read */
static struct {
    bool active;
    u32 pixels;
    u64 started;
} inflight;
static int deferred_error;
static u32 ns_per_px = 400; /* learnt; starts optimistic (never oversleep) */

static int dma_poll(void)
{
    u32 status;
    int ret = readl_poll_timeout(base + DMA_STATUS, status, !(status & 1), 50, 1000000);
    if (ret) {
        /* ABORT cannot cancel a captured CDC request. Hardware keeps BUSY until
         * its response and all physical LCD strobes have drained. */
        put(DMA_COMMAND, 2);
        ret = readl_poll_timeout(base + DMA_STATUS, status, !(status & 1), 50, 1000000);
        if (ret)
            panic("zcore-lcd: DMA failed to drain, cold reset required (status=%x)", status);
        return -ETIMEDOUT;
    }
    return status & 2 ? -EIO : 0;
}

/* Wait for the transfer in flight, if any. Called with lcd_lock held. */
static int dma_settle(void)
{
    u64 now, expect, done;
    int ret;
    if (!inflight.active) return 0;
    now = ktime_get_ns();
    expect = inflight.started + (u64)inflight.pixels * ns_per_px;
    /* Sleep through 7/8 of the predicted remainder, then poll. */
    if (!(readl(base + DMA_STATUS) & 1)) {
        done = now;
    } else {
        if (expect > now + 300000) {
            u64 us = div_u64((expect - now) * 7, 8 * 1000);
            usleep_range(us, us + 100);
        }
        ret = dma_poll();
        done = ktime_get_ns();
        if (ret) {
            inflight.active = false;
            pr_warn_ratelimited("zcore-lcd: async DMA failed (%d)\n", ret);
            return ret;
        }
    }
    /* Learn the panel rate from large transfers polled while still busy. */
    if (inflight.pixels >= 8192 && done > now) {
        u32 m = (u32)div_u64(done - inflight.started, inflight.pixels);
        ns_per_px = (ns_per_px * 7 + m) / 8;
    }
    lp_dma(done - inflight.started, inflight.pixels);
    inflight.active = false;
    return 0;
}

static int present_dma(const struct zcore_lcd_blit *b, const struct zcore_lcd_palette *pal)
{
    unsigned long start, end, cursor;
    phys_addr_t physical;
    struct vm_area_struct *vma;
    u64 size;
    u32 bytes, format = b->format & 0xff, row_bytes, row;
    bool nocopy = (b->format & ZCORE_LCD_NOCOPY) || READ_ONCE(zerocopy);
    bool copy = READ_ONCE(async) && !nocopy && bounce[0];
    bool run_async = READ_ONCE(async) && (nocopy || bounce[0]);
    unsigned long source, pitch;
    int ret = -EFAULT;
    struct lp_frame timing=lp_start();
    if (!valid_rect(b->x,b->y,b->width,b->height)) return -EINVAL;
    if (b->format & ~(0xffu | ZCORE_LCD_NOCOPY)) return -EINVAL;
    switch (format) {
    case ZCORE_LCD_RGB332: case ZCORE_LCD_INDEX8: bytes=1; break;
    case ZCORE_LCD_RGB565: case ZCORE_LCD_BGR555: bytes=2; break;
    default: return -EINVAL;
    }
    if (b->pitch < b->width*bytes || b->pixels > ULONG_MAX) return -EINVAL;
    size=(u64)(b->height-1)*b->pitch+b->width*bytes;
    if (size>ULONG_MAX-3 || b->pixels>ULONG_MAX-size-3) return -EINVAL;
    /* The reader fetches containing aligned words, never speculative rows.
     * Validate those edge bytes too and keep all backing VMAs alive until
     * BUSY clears. NOMMU access_ok alone accepts arbitrary MMIO/kernel RAM. */
    start=(unsigned long)b->pixels & ~3UL;
    end=((unsigned long)b->pixels+(unsigned long)size+3)&~3UL;
    if (!virt_addr_valid((void *)start) || !virt_addr_valid((void *)(end-1))) return -EFAULT;
    physical=virt_to_phys((void *)start);
    if (physical<0x10000000 || physical+(end-start)>0x13fe0000) return -EFAULT;
    if (mmap_read_lock_killable(current->mm)) return -EINTR;
    for (cursor=start; cursor<end;) {
        vma=find_vma(current->mm,cursor);
        if (!vma || vma->vm_start>cursor || !(vma->vm_flags & VM_READ) ||
            (vma->vm_flags & (VM_IO|VM_PFNMAP))) goto out;
        cursor=min(vma->vm_end,end);
    }
    source=(unsigned long)b->pixels;
    pitch=b->pitch;
    if (copy) {
        /* Pack the rectangle into the idle bounce buffer while the previous
         * transfer (from the other buffer) is still running. */
        u8 *dst = bounce[bounce_free];
        row_bytes = b->width * bytes;
        for (row = 0; row < b->height; row++)
            if (copy_from_user(dst + (size_t)row * row_bytes,
                    (const void __user *)(source + (size_t)row * b->pitch), row_bytes))
                goto out;
        source=(unsigned long)dst;
        pitch=row_bytes;
        bounce_free ^= 1;
    }
    lp_mark(&timing,LP_PREPARE);
    ret=dma_settle();
    if (!ret) { ret=deferred_error; deferred_error=0; }
    if (ret) goto out;
    lp_mark(&timing,LP_WAIT);
    if (format==ZCORE_LCD_INDEX8 && loaded_palette!=pal) {
        unsigned i;
        for (i=0;i<256;i++) put(DMA_PALETTE+i*4,pal->rgb565[i]);
        loaded_palette=pal;
    }
    lp_mark(&timing,LP_PALETTE);
    window(b->x,b->y,b->width,b->height);
    put(DMA_SOURCE,virt_to_phys((void *)source)-0x10000000);
    put(DMA_PITCH,pitch);
    put(DMA_GEOMETRY,b->width | (b->height<<16));
    put(DMA_FORMAT,format);
    /* Single-core SoC. Interrupts may dirty unrelated kernel data after this
     * publication; the source stays immutable until the transfer completes. */
    lp_mark(&timing,LP_COMMANDS);
    local_flush_icache_all();
    lp_mark(&timing,LP_PUBLISH);
    put(DMA_COMMAND,1);
    inflight.active=true;
    inflight.pixels=b->width*b->height;
    inflight.started=ktime_get_ns();
    if (!run_async) ret=dma_settle();
    lp_mark(&timing,LP_CLEANUP);
out:
    mmap_read_unlock(current->mm);
    lp_end(&timing,ret);
    return ret;
}

/* For every non-PRESENT operation: finish the transfer in flight first. */
static void lcd_quiesce(void)
{
    int ret = dma_settle();
    if (ret && !deferred_error) deferred_error = ret;
}

static int present(const struct zcore_lcd_blit *b, const struct zcore_lcd_palette *pal)
{
    if (dma_supported && READ_ONCE(dma)) return present_dma(b,pal);
    lcd_quiesce();
    if (b->format & ZCORE_LCD_NOCOPY) {
        struct zcore_lcd_blit plain = *b;
        plain.format &= 0xff;
        return present_mmio(&plain,pal);
    }
    return present_mmio(b,pal);
}

static void bounce_alloc(struct device *dev)
{
    bounce[0] = alloc_pages_exact(BOUNCE_BYTES, GFP_KERNEL);
    bounce[1] = bounce[0] ? alloc_pages_exact(BOUNCE_BYTES, GFP_KERNEL) : NULL;
    if (!bounce[1]) {
        if (bounce[0]) free_pages_exact(bounce[0], BOUNCE_BYTES);
        bounce[0] = NULL;
        dev_warn(dev, "no bounce buffers: PRESENT stays synchronous\n");
    }
}
