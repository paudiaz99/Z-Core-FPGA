// SPDX-License-Identifier: GPL-2.0-only
/* Optional aggregate DMA timings; no per-frame printk or pixel-buffer copy.
 * Read/reset serialized with presentation. Default off, including time reads. */
#include <linux/ktime.h>
#include <linux/moduleparam.h>
enum { LP_PREPARE,LP_PALETTE,LP_COMMANDS,LP_PUBLISH,LP_WAIT,LP_CLEANUP,LP_PHASES };
static bool lcd_profile;
static struct { u64 frames,failed,ns[LP_PHASES],dma_ns,dma_pixels,dma_transfers; } lp_stats;
struct lp_frame { bool active;u64 last,ns[LP_PHASES]; };
static struct lp_frame lp_start(void)
{
    struct lp_frame f={.active=lcd_profile};
    if(f.active)f.last=ktime_get_ns();
    return f;
}
static void lp_mark(struct lp_frame *f,unsigned phase)
{
    u64 now;
    if(!f->active)return;
    now=ktime_get_ns();f->ns[phase]=now-f->last;f->last=now;
}
static void lp_end(struct lp_frame *f,int result)
{
    unsigned i;
    if(!f->active)return;
    if(result){lp_stats.failed++;return;}
    lp_stats.frames++;
    for(i=0;i<LP_PHASES;i++)lp_stats.ns[i]+=f->ns[i];
}
/* Completed transfer: busy time from start to observed completion. */
static void lp_dma(u64 ns,u32 pixels)
{
    if(!lcd_profile)return;
    lp_stats.dma_ns+=ns;lp_stats.dma_pixels+=pixels;lp_stats.dma_transfers++;
}
static int lp_set(const char *value,const struct kernel_param *kp)
{
    int ret;
    mutex_lock(&lcd_lock);
    ret=param_set_bool(value,kp);
    if(!ret && lcd_profile)memset(&lp_stats,0,sizeof(lp_stats));
    mutex_unlock(&lcd_lock);return ret;
}
static int lp_get_stats(char *buffer,const struct kernel_param *kp)
{
    int n;
    (void)kp;
    mutex_lock(&lcd_lock);
    n=scnprintf(buffer,PAGE_SIZE,"LCD_PROFILE {\"version\":1,\"frames\":%llu,\"failed\":%llu,"
        "\"phase_ns\":{\"prepare\":%llu,\"palette\":%llu,\"commands\":%llu,"
        "\"cache_publication\":%llu,\"dma_and_lcd_wait\":%llu,\"cleanup\":%llu},"
        "\"transfers\":%llu,\"transfer_ns\":%llu,\"transfer_pixels\":%llu}\n",
        lp_stats.frames,lp_stats.failed,lp_stats.ns[LP_PREPARE],lp_stats.ns[LP_PALETTE],
        lp_stats.ns[LP_COMMANDS],lp_stats.ns[LP_PUBLISH],lp_stats.ns[LP_WAIT],lp_stats.ns[LP_CLEANUP],
        lp_stats.dma_transfers,lp_stats.dma_ns,lp_stats.dma_pixels);
    mutex_unlock(&lcd_lock);return n;
}
static const struct kernel_param_ops lp_ops={.set=lp_set,.get=param_get_bool};
static const struct kernel_param_ops lp_stats_ops={.get=lp_get_stats};
module_param_cb(profile,&lp_ops,&lcd_profile,0644);
module_param_cb(profile_stats,&lp_stats_ops,NULL,0444);
MODULE_PARM_DESC(profile,"Collect aggregate LCD DMA phase timings; enabling resets counters");
