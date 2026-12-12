// SPDX-License-Identifier: GPL-2.0-only
/* Native-buffer, read-only LCD DMA (asynchronous) with packed MMIO compatibility. */
#include <linux/io.h>
#include <linux/mm.h>
#include <linux/iopoll.h>
#include <linux/delay.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/platform_device.h>
#include <linux/uaccess.h>
#include <linux/of.h>
#include <linux/slab.h>
#include <linux/sched.h>
#include <asm/cacheflush.h>
#include "zcore_lcd.h"

static DEFINE_MUTEX(lcd_lock);
#define present present_mmio
#include "lcd-zcore-stream.h"
#undef present
#include "lcd-zcore-profile.h"
#include "lcd-zcore-dma.h"

static long lcd_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
    struct zcore_lcd_palette *pal = file->private_data;
    void __user *up = (void __user *)arg;
    struct zcore_lcd_blit b;
    struct zcore_lcd_fill f;
    struct zcore_lcd_stats stats;
    struct zcore_lcd_dma_info di;
    struct zcore_lcd_info info = { ZCORE_LCD_ID, ZCORE_LCD_WIDTH, ZCORE_LCD_HEIGHT,
        BIT(ZCORE_LCD_RGB332) | BIT(ZCORE_LCD_RGB565) | BIT(ZCORE_LCD_BGR555) | BIT(ZCORE_LCD_INDEX8) };
    int ret;
    if (cmd == ZCORE_LCD_GETINFO)
        return copy_to_user(up, &info, sizeof(info)) ? -EFAULT : 0;
    if (cmd == ZCORE_LCD_PRESENT) {
        if (copy_from_user(&b, up, sizeof(b))) return -EFAULT;
    } else if (cmd == ZCORE_LCD_FILL) {
        if (copy_from_user(&f, up, sizeof(f))) return -EFAULT;
    } else if (cmd != ZCORE_LCD_PALETTE && cmd != ZCORE_LCD_GETSTATS && cmd != ZCORE_LCD_GETDMAINFO &&
               cmd != ZCORE_LCD_WAIT) return -ENOTTY;
    if (mutex_lock_interruptible(&lcd_lock)) return -ERESTARTSYS;
    if (cmd == ZCORE_LCD_WAIT) {
        ret = dma_settle();
        if (!ret) { ret = deferred_error; deferred_error = 0; }
    } else if (cmd == ZCORE_LCD_GETDMAINFO) {
        lcd_quiesce();
        di.supported=dma_supported; di.enabled=dma_supported && READ_ONCE(dma);
        di.frames=dma_supported ? readl(base+DMA_FRAMES) : 0;
        di.read_bytes=dma_supported ? readl(base+DMA_READ_BYTES) : 0;
        di.source_hash=dma_supported ? readl(base+DMA_HASH) : 0;
        ret=copy_to_user(up,&di,sizeof(di)) ? -EFAULT : 0;
    } else if (cmd == ZCORE_LCD_GETSTATS) {
        stats.busy = readl(base + STATUS) & 1;
        stats.bytes_sent = readl(base + 0x1c);
        ret = copy_to_user(up, &stats, sizeof(stats)) ? -EFAULT : 0;
    } else if (cmd == ZCORE_LCD_PALETTE) {
        loaded_palette=NULL;
        ret = copy_from_user(pal, up, sizeof(*pal)) ? -EFAULT : 0;
    }
    else if (cmd == ZCORE_LCD_FILL) { lcd_quiesce(); ret = fill_rect(&f); }
    else ret = present(&b, pal);
    mutex_unlock(&lcd_lock);
    return ret;
}
static int lcd_open(struct inode *inode, struct file *file)
{
    struct zcore_lcd_palette *pal = kzalloc(sizeof(*pal), GFP_KERNEL);
    struct zcore_lcd_fill black = { 0, 0, ZCORE_LCD_WIDTH, ZCORE_LCD_HEIGHT, 0 };
    int ret;
    if (!pal) return -ENOMEM;
    ret = mutex_lock_interruptible(&lcd_lock);
    if (!ret) { lcd_quiesce(); ret = fill_rect(&black); mutex_unlock(&lcd_lock); }
    if (ret) { kfree(pal); return ret; }
    file->private_data = pal;
    return nonseekable_open(inode, file);
}
static int lcd_release(struct inode *inode, struct file *file)
{
    mutex_lock(&lcd_lock);
    lcd_quiesce(); /* a NOCOPY source may be about to go away */
    if (loaded_palette==file->private_data) loaded_palette=NULL;
    mutex_unlock(&lcd_lock);
    kfree(file->private_data);
    return 0;
}
static const struct file_operations ops = {
    .owner = THIS_MODULE, .open = lcd_open, .release = lcd_release,
    .unlocked_ioctl = lcd_ioctl,
};
static struct miscdevice dev = {
    .minor = MISC_DYNAMIC_MINOR, .name = "zcore-lcd", .fops = &ops, .mode = 0600,
};
static int probe(struct platform_device *p)
{
    int ret;
    base = devm_platform_ioremap_resource(p, 0);
    if (IS_ERR(base)) return PTR_ERR(base);
    if (readl(base + ID) != ZCORE_LCD_ID) return -ENODEV;
    dma_supported=readl(base+DMA_CAP)==0x4c444d31;
    if(dma_supported && readl(base+DMA_STATUS)&1) return -EBUSY;
    ret = drain();
    if (ret) return ret;
    /* Only accelerator CTRL is changed; GPIO[10:9] I2C stays owned by GPIO. */
    put(CTRL, 1); msleep(20);
    put(CTRL, 3); msleep(150);
    command(0x01); if ((ret = drain())) return ret; msleep(150);
    command(0x28);
    command(0x3a); data(0x55);
    command(0x36); data(0xe8);
    command(0x13);
    command(0x11); if ((ret = drain())) return ret; msleep(150);
    command(0x29); if ((ret = drain())) return ret; msleep(20);
    if (dma_supported) bounce_alloc(&p->dev);
    ret = misc_register(&dev);
    if (!ret) dev_info(&p->dev, "LCD1 320x240 native-buffer %s\n", dma_supported ? (bounce[0] ? "async DMA + hardware conversion" : "DMA + hardware conversion") : "packed MMIO");
    return ret;
}
static const struct of_device_id ids[] = { { .compatible = "zcore,lcd-stream" }, {} };
static struct platform_driver zcore_lcd_driver = {
    .probe = probe, .driver = { .name = "zcore-lcd", .of_match_table = ids },
};
builtin_platform_driver(zcore_lcd_driver);
