/**
 * @file ppu.c
 * @brief GameBoy PPU (Pixel Processing Unit) implementation
 */

#include "ppu.h"
#include "gbrt.h"
#include "gbrt_debug.h"
#include "hwtrace.h"
#include <string.h>
#include <stdio.h>

/* ============================================================================
 * Default Color Palette (DMG green shades)
 * ========================================================================== */


/* DMG shades above, reduced to BGR555 exactly as an ARGB8888->BGR555
 * conversion of the upstream values would. */
#define ARGB_TO_555(p) ((uint16_t)((((p) >> 19) & 0x1f) | (((p) >> 6) & 0x3e0) | (((p) << 7) & 0x7c00)))
static const uint16_t dmg_pal16[4] = {
    ARGB_TO_555(0xFFE0F8D0u), ARGB_TO_555(0xFF88C070u),
    ARGB_TO_555(0xFF346856u), ARGB_TO_555(0xFF081820u),
};

static inline uint16_t pal_entry(const uint8_t* ram, int index) {
    return (uint16_t)((ram[index * 2] | (ram[index * 2 + 1] << 8)) & 0x7FFF);
}

static void refresh_palettes(GBPPU* ppu) {
    for (int i = 0; i < 32; i++) {
        ppu->bg_pal16[i] = pal_entry(ppu->bg_palette_ram, i);
        ppu->obj_pal16[i] = pal_entry(ppu->obj_palette_ram, i);
    }
}

/* ============================================================================
 * PPU Initialization
 * ========================================================================== */

/* spread[b]: pixel i (left to right) of tile byte b at bits 2i (bit 7-i of b);
 * spread_rev[b]: the X-flipped order (bit i of b).  A tile row's colours are
 * then spread[lo] | spread[hi] << 1, two bits per pixel. */
static uint16_t spread[256], spread_rev[256];

static void init_spread(void) {
    for (unsigned b = 0; b < 256; b++) {
        uint16_t n = 0, r = 0;
        for (unsigned i = 0; i < 8; i++) {
            n |= (uint16_t)(((b >> (7 - i)) & 1) << (2 * i));
            r |= (uint16_t)(((b >> i) & 1) << (2 * i));
        }
        spread[b] = n;
        spread_rev[b] = r;
    }
}

void ppu_init(GBPPU* ppu) {
    if (!spread[1]) init_spread();
    memset(ppu, 0, sizeof(GBPPU));
    ppu_reset(ppu);
    DBG_PPU("PPU initialized");
}

void ppu_reset(GBPPU* ppu) {
    /* LCD Registers - post-bootrom state */
    ppu->lcdc = 0x91;  /* LCD on, BG on, tiles at 0x8000 */
    ppu->stat = 0x00;
    ppu->scy = 0;
    ppu->scx = 0;
    ppu->ly = 0;
    ppu->lyc = 0;
    ppu->dma = 0;
    ppu->bgp = 0xFC;   /* 11 11 11 00 */
    ppu->obp0 = 0x00;  /* CGB post-bootrom value */
    ppu->obp1 = 0x00;  /* CGB post-bootrom value */
    ppu->wy = 0;
    ppu->wx = 0;

    /* CGB palette registers */
    ppu->bcps = 0;
    ppu->ocps = 0;
    memset(ppu->bg_palette_ram, 0xFF, sizeof(ppu->bg_palette_ram));
    memset(ppu->obj_palette_ram, 0xFF, sizeof(ppu->obj_palette_ram));

    /* HDMA state */
    ppu->hdma_src = 0;
    ppu->hdma_dst = 0;
    ppu->hdma_len = 0xFF;
    ppu->hdma_active = false;

    /* CGB mode - will be set by context init */
    ppu->cgb_mode = true;  /* Default to CGB since we set A=0x11 */

    /* Internal state - start in VBlank mode at LY=144 to match SameBoy's
     * post-bootrom state (STAT=0x01 = VBlank). The first gb_run_frame will
     * complete the VBlank period, render a full frame (LY 0-143), then
     * trigger frame_done at the next VBlank. This ensures frame 0 is a
     * complete visible frame, matching SameBoy's tracing. */
    ppu->mode = PPU_MODE_VBLANK;
    ppu->mode_cycles = 0;
    ppu->ly = 144;
    ppu->window_line = 0;
    ppu->window_triggered = false;
    ppu->frame_ready = false;

    /* Clear framebuffer */
    for (int i = 0; i < GB_FRAMEBUFFER_SIZE; i++) {
        ppu->fb16[i] = dmg_pal16[0];
    }
    refresh_palettes(ppu);
    ppu->vis_gen++;
    for (int i = 0; i < GB_SCREEN_HEIGHT; i++) ppu->line_gen[i] = ppu->vis_gen - 1;
    ppu->dirty_lo = 0;
    ppu->dirty_hi = GB_SCREEN_HEIGHT - 1;

    DBG_PPU("PPU reset - LCDC=0x%02X, BGP=0x%02X, mode=%s, CGB=%d",
            ppu->lcdc, ppu->bgp, ppu_mode_name(ppu->mode), ppu->cgb_mode);
}

/* ============================================================================
 * Scanline Rendering (Z-Core: tile-at-a-time, BGR555 output)
 *
 * Pixel results are identical to the upstream per-pixel renderer: the same
 * window/scroll arithmetic, CGB attributes, priorities and sprite order.
 * ========================================================================== */

static inline uint8_t apply_palette(uint8_t color, uint8_t palette) {
    return (palette >> (color * 2)) & 0x03;
}

#define TILE8(PAL, PRIO)                                                      \
    do {                                                                      \
        for (int i_ = 0; i_ < 8; i_++) {                                      \
            unsigned c_ = (w >> (2 * i_)) & 3;                                \
            o[i_] = (PAL)[c_];                                                \
            p[i_] = (uint8_t)(c_ | (PRIO));                                   \
        }                                                                     \
    } while (0)

/* Render [x0, x1) of one BG or window row.  mx is the tilemap X of pixel x0
 * (wrapped to 0-255), my the tilemap Y, map the tilemap's VRAM offset. */
static void render_bg_span(GBPPU* ppu, GBContext* ctx, uint8_t* bg_prio,
                           uint16_t* out, int x0, int x1, unsigned mx, unsigned my,
                           unsigned map) {
    const uint8_t* vram = ctx->vram;
    const unsigned row = map + (my >> 3) * 32;
    const unsigned py = my & 7;
    const bool cgb = ppu->cgb_mode;
    const bool unsigned_tiles = (ppu->lcdc & LCDC_TILE_DATA) != 0;
    const uint8_t bgp = ppu->bgp;
    int x = x0;

    while (x < x1) {
        unsigned off = row + ((mx >> 3) & 31);
        uint8_t tile_idx = vram[off];
        uint8_t attrs = cgb ? vram[0x2000 + off] : 0;
        unsigned tile = unsigned_tiles ? (unsigned)tile_idx * 16
                                       : (unsigned)(0x1000 + (int8_t)tile_idx * 16);
        unsigned y = (attrs & BG_ATTR_FLIP_Y) ? 7 - py : py;
        const uint8_t* data = vram + ((attrs & BG_ATTR_VRAM_BANK) ? 0x2000 : 0) + tile + y * 2;
        unsigned lo = data[0], hi = data[1];
        unsigned px = mx & 7;
        int n = 8 - (int)px;
        if (n > x1 - x) n = x1 - x;

        if (n == 8) {
            /* Whole tile: table-spread colours, constant shifts. */
            uint16_t* o = out + x;
            uint8_t* p = bg_prio + x;
            if (cgb) {
                const uint16_t* pal = &ppu->bg_pal16[(attrs & BG_ATTR_PALETTE) * 4];
                const uint16_t* sp = (attrs & BG_ATTR_FLIP_X) ? spread_rev : spread;
                unsigned w = sp[lo] | (unsigned)(sp[hi] << 1);
                uint8_t prio = (attrs & BG_ATTR_PRIORITY) ? 0x80 : 0;
                TILE8(pal, prio);
            } else {
                uint16_t pal[4];
                for (int i = 0; i < 4; i++) pal[i] = dmg_pal16[apply_palette((uint8_t)i, bgp)];
                unsigned w = spread[lo] | (unsigned)(spread[hi] << 1);
                TILE8(pal, 0);
            }
            x += 8;
            mx = (mx + 8) & 0xFF;
            continue;
        }

        if (cgb) {
            const uint16_t* pal = &ppu->bg_pal16[(attrs & BG_ATTR_PALETTE) * 4];
            uint8_t prio = (attrs & BG_ATTR_PRIORITY) ? 0x80 : 0;
            if (attrs & BG_ATTR_FLIP_X) {
                for (int i = 0; i < n; i++, px++) {
                    unsigned c = ((lo >> px) & 1) | (((hi >> px) & 1) << 1);
                    out[x + i] = pal[c];
                    bg_prio[x + i] = (uint8_t)(c | prio);
                }
            } else {
                for (int i = 0; i < n; i++, px++) {
                    unsigned bit = 7 - px;
                    unsigned c = ((lo >> bit) & 1) | (((hi >> bit) & 1) << 1);
                    out[x + i] = pal[c];
                    bg_prio[x + i] = (uint8_t)(c | prio);
                }
            }
        } else {
            for (int i = 0; i < n; i++, px++) {
                unsigned bit = 7 - px;
                unsigned c = ((lo >> bit) & 1) | (((hi >> bit) & 1) << 1);
                out[x + i] = dmg_pal16[apply_palette((uint8_t)c, bgp)];
                bg_prio[x + i] = (uint8_t)c;
            }
        }
        x += n;
        mx = (mx + (unsigned)n) & 0xFF;
    }
}

/**
 * @brief Render background/window for current scanline (DMG + CGB)
 */
static void render_bg_scanline(GBPPU* ppu, GBContext* ctx, uint8_t* bg_prio,
                               bool window_enable) {
    uint8_t scanline = ppu->ly;
    uint16_t* out = &ppu->fb16[scanline * GB_SCREEN_WIDTH];
    bool bg_enable = ppu->cgb_mode ? true : (ppu->lcdc & LCDC_BG_ENABLE);
    int win_x = ppu->wx - 7;               /* may be negative */
    int split = window_enable ? (win_x < 0 ? 0 : win_x) : GB_SCREEN_WIDTH;
    if (split > GB_SCREEN_WIDTH) split = GB_SCREEN_WIDTH;

    if (split > 0) {
        if (bg_enable) {
            render_bg_span(ppu, ctx, bg_prio, out, 0, split, ppu->scx,
                           (unsigned)(scanline + ppu->scy) & 0xFF,
                           (ppu->lcdc & LCDC_BG_TILEMAP) ? 0x1C00 : 0x1800);
        } else {
            /* BG disabled (DMG only): colour 0 of the shade table. */
            for (int x = 0; x < split; x++) { out[x] = dmg_pal16[0]; bg_prio[x] = 0; }
        }
    }
    if (split < GB_SCREEN_WIDTH) {
        render_bg_span(ppu, ctx, bg_prio, out, split, GB_SCREEN_WIDTH,
                       (unsigned)(split - win_x), ppu->window_line,
                       (ppu->lcdc & LCDC_WINDOW_TILEMAP) ? 0x1C00 : 0x1800);
    }
}

/**
 * @brief Render sprites for current scanline (DMG + CGB)
 */
static void render_sprites_scanline(GBPPU* ppu, GBContext* ctx, const uint8_t* bg_prio) {
    if (!(ppu->lcdc & LCDC_OBJ_ENABLE)) {
        return;
    }

    uint8_t scanline = ppu->ly;
    int sprite_height = (ppu->lcdc & LCDC_OBJ_SIZE) ? 16 : 8;
    uint16_t* out = &ppu->fb16[scanline * GB_SCREEN_WIDTH];
    const bool cgb = ppu->cgb_mode;
    const bool bg_master = (ppu->lcdc & LCDC_BG_ENABLE) != 0;

    /* Find sprites on this scanline (max 10) */
    int sprite_count = 0;
    int sprites[10];

    for (int i = 0; i < 40 && sprite_count < 10; i++) {
        int sprite_y = ctx->oam[i * 4] - 16;
        if (scanline >= sprite_y && scanline < sprite_y + sprite_height) {
            sprites[sprite_count++] = i;
        }
    }

    /* Render sprites in reverse order (lower index = higher priority, drawn last) */
    for (int i = sprite_count - 1; i >= 0; i--) {
        const OAMEntry* sprite = (const OAMEntry*)(ctx->oam + sprites[i] * 4);
        int sprite_y = sprite->y - 16;
        int sprite_x = sprite->x - 8;
        uint8_t flags = sprite->flags;

        uint8_t tile_idx = sprite->tile;
        if (sprite_height == 16) tile_idx &= 0xFE;

        int line = scanline - sprite_y;
        if (flags & OAM_FLIP_Y) line = sprite_height - 1 - line;

        unsigned bank = (cgb && (flags & OAM_CGB_BANK)) ? 0x2000 : 0;
        const uint8_t* data = ctx->vram + bank + (tile_idx * 16 + line * 2);
        unsigned lo = data[0], hi = data[1];
        if (!(lo | hi)) continue;

        bool behind_bg = (flags & OAM_PRIORITY) != 0;
        const uint16_t* pal = &ppu->obj_pal16[(flags & OAM_CGB_PALETTE) * 4];
        uint8_t dmg_pal = (flags & OAM_PALETTE) ? ppu->obp1 : ppu->obp0;

        for (int px = 0; px < 8; px++) {
            int screen_x = sprite_x + px;
            if (screen_x < 0 || screen_x >= GB_SCREEN_WIDTH) continue;

            int bit_pos = (flags & OAM_FLIP_X) ? px : (7 - px);
            unsigned color = ((lo >> bit_pos) & 1) | (((hi >> bit_pos) & 1) << 1);
            if (color == 0) continue;  /* Transparent */

            uint8_t bg_raw = bg_prio[screen_x];
            if (cgb) {
                /* BG priority attribute (bit 7) or OAM priority; LCDC bit 0
                 * clear puts BG/window behind every object. */
                if (bg_master && (behind_bg || (bg_raw & 0x80)) && (bg_raw & 0x03)) continue;
                out[screen_x] = pal[color];
            } else {
                if (behind_bg && (bg_raw & 0x03) != 0) continue;
                out[screen_x] = dmg_pal16[apply_palette((uint8_t)color, dmg_pal)];
            }
        }
    }
}

static uint32_t row_hash(const uint16_t* row) {
    uint32_t h = 0x811C9DC5u;
    for (int i = 0; i < GB_SCREEN_WIDTH; i += 2)
        h = (h ^ (row[i] | (uint32_t)row[i + 1] << 16)) * 0x01000193u;
    return h;
}

__attribute__((hot)) void ppu_render_scanline(GBPPU* ppu, GBContext* ctx) {
    uint8_t bg_prio[GB_SCREEN_WIDTH];
    uint8_t scanline = ppu->ly;
    bool window_enable = (ppu->lcdc & LCDC_WINDOW_ENABLE) && (ppu->wx <= 166) && (ppu->wy <= scanline);
    if (!ppu->cgb_mode) window_enable = window_enable && (ppu->lcdc & LCDC_BG_ENABLE);
    if (window_enable) ppu->window_triggered = true;

    if (!ppu->skip_render && scanline < GB_SCREEN_HEIGHT) {
        uint16_t win = (uint16_t)(window_enable ? 0x100 | ppu->window_line : 0);
        if (ppu->line_gen[scanline] == ppu->vis_gen && ppu->line_win[scanline] == win) {
            ppu->lines_cached++;
        } else {
            render_bg_scanline(ppu, ctx, bg_prio, window_enable);
            render_sprites_scanline(ppu, ctx, bg_prio);
            uint32_t h = row_hash(&ppu->fb16[scanline * GB_SCREEN_WIDTH]);
            if (h != ppu->line_hash[scanline]) {
                ppu->line_hash[scanline] = h;
                if (scanline < ppu->dirty_lo) ppu->dirty_lo = scanline;
                if (scanline > ppu->dirty_hi) ppu->dirty_hi = scanline;
            }
            ppu->line_gen[scanline] = ppu->vis_gen;
            ppu->line_win[scanline] = win;
            ppu->lines_rendered++;
        }
    }

    if (ppu->window_triggered && window_enable) {
        ppu->window_line++;
    }
}

/* ============================================================================
 * PPU Mode State Machine
 * ========================================================================== */

/**
 * @brief Update STAT register mode bits
 */
static void update_stat(GBPPU* ppu, GBContext* ctx) {
    ppu->stat = (ppu->stat & ~STAT_MODE_MASK) | ppu->mode;
    
    /* Update LY=LYC flag */
    if (ppu->ly == ppu->lyc) {
        ppu->stat |= STAT_LYC_MATCH;
    } else {
        ppu->stat &= ~STAT_LYC_MATCH;
    }
    
    /* Write back to I/O */
    ctx->io[0x41] = ppu->stat;
    ctx->io[0x44] = ppu->ly;
}

/**
 * @brief Request LCD STAT interrupt if conditions met
 */
static void check_stat_interrupt(GBPPU* ppu, GBContext* ctx) {
    bool current_state = false;
    
    if ((ppu->stat & STAT_HBLANK_INT) && ppu->mode == PPU_MODE_HBLANK) {
        current_state = true;
    }
    if ((ppu->stat & STAT_VBLANK_INT) && ppu->mode == PPU_MODE_VBLANK) {
        current_state = true;
    }
    if ((ppu->stat & STAT_OAM_INT) && ppu->mode == PPU_MODE_OAM) {
        current_state = true;
    }
    if ((ppu->stat & STAT_LYC_INT) && (ppu->stat & STAT_LYC_MATCH)) {
        current_state = true;
    }
    
    /* Edge detection: only fire on rising edge */
    if (current_state && !ppu->stat_irq_state) {
        /* Request LCD STAT interrupt (IF bit 1) */
        /* DISABLE STAT INTERRUPTS FOR DEBUGGING TETRIS */
        ctx->io[0x0F] |= 0x02;
        // fprintf(stderr, "[PPU] STAT Interrupt Fired! Mode=%d STAT=0x%02X LY=%d LYC=%d\n", ppu->mode, ppu->stat, ppu->ly, ppu->lyc);
    }
    
    ppu->stat_irq_state = current_state;
}



__attribute__((hot)) void ppu_tick(GBPPU* ppu, GBContext* ctx, uint32_t cycles) {
    if (!(ppu->lcdc & LCDC_LCD_ENABLE)) {
        return;  /* LCD disabled */
    }
    
    ppu->mode_cycles += cycles;
    
    switch (ppu->mode) {
        case PPU_MODE_OAM:
            if (ppu->mode_cycles >= CYCLES_OAM_SCAN) {
                ppu->mode_cycles -= CYCLES_OAM_SCAN;
                ppu->mode = PPU_MODE_DRAW;
                update_stat(ppu, ctx);
            }
            break;
            
        case PPU_MODE_DRAW:
            if (ppu->mode_cycles >= CYCLES_PIXEL_DRAW) {
                ppu->mode_cycles -= CYCLES_PIXEL_DRAW;
                
                /* Render the scanline */
                ppu_render_scanline(ppu, ctx);
                
                ppu->mode = PPU_MODE_HBLANK;

                /* CGB HDMA: transfer 16 bytes per HBlank */
                if (ppu->hdma_active) {
                    uint16_t src = ppu->hdma_src;
                    uint16_t dst = 0x8000 | ppu->hdma_dst;
                    for (int i = 0; i < 16; i++) {
                        uint8_t byte = gb_read8(ctx, src + i);
                        uint8_t* v = &ctx->vram[(ctx->vram_bank * 0x2000) + ((dst + i) & 0x1FFF)];
                        if (*v != byte) { *v = byte; ppu->vis_gen++; }
                    }
                    ppu->hdma_src += 16;
                    ppu->hdma_dst = (ppu->hdma_dst + 16) & 0x1FFF;
                    if (ppu->hdma_len == 0) {
                        ppu->hdma_active = false;
                        ppu->hdma_len = 0xFF;
                    } else {
                        ppu->hdma_len--;
                    }
                }

                update_stat(ppu, ctx);

                /* Hardware trace: dump after STAT updated (HBlank mode), matches SameBoy lcd_line_callback */
                hwtrace_scanline(ctx, ppu->ly);

                check_stat_interrupt(ppu, ctx);
            }
            break;

        case PPU_MODE_HBLANK:
            if (ppu->mode_cycles >= CYCLES_HBLANK) {
                ppu->mode_cycles -= CYCLES_HBLANK;
                ppu->ly++;
                
                if (ppu->ly >= VISIBLE_SCANLINES) {
                    /* Enter VBlank */
                    ppu->mode = PPU_MODE_VBLANK;
                    
                    /* Frame ready - only if not already ready */
                    if (!ppu->frame_ready) {
                        ppu->frame_ready = true;
                        ctx->frame_done = 1;
                    }
                    
                    /* Hardware trace: VBlank state dump */
                    hwtrace_vblank(ctx);

                    /* Request VBlank interrupt (IF bit 0) */
                    ctx->io[0x0F] |= 0x01;
                } else {
                    ppu->mode = PPU_MODE_OAM;
                }
                
                update_stat(ppu, ctx);
                check_stat_interrupt(ppu, ctx);
            }
            break;
            
        case PPU_MODE_VBLANK:
            if (ppu->mode_cycles >= CYCLES_SCANLINE) {
                ppu->mode_cycles -= CYCLES_SCANLINE;
                ppu->ly++;
                
                if (ppu->ly >= TOTAL_SCANLINES) {
                    /* Frame complete - start new frame */
                    ppu->ly = 0;
                    ppu->window_line = 0;
                    ppu->window_triggered = false;
                    ppu->mode = PPU_MODE_OAM;
                }
                
                update_stat(ppu, ctx);
                check_stat_interrupt(ppu, ctx);
            }
            break;
    }
}

/* ============================================================================
 * Register Access
 * ========================================================================== */

uint8_t ppu_read_register(GBPPU* ppu, uint16_t addr) {
    switch (addr) {
        case 0xFF40: return ppu->lcdc;
        case 0xFF41: return ppu->stat | 0x80;
        case 0xFF42: return ppu->scy;
        case 0xFF43: return ppu->scx;
        case 0xFF44: return ppu->ly;
        case 0xFF45: return ppu->lyc;
        case 0xFF46: return ppu->dma;
        case 0xFF47: return ppu->bgp;
        case 0xFF48: return ppu->obp0;
        case 0xFF49: return ppu->obp1;
        case 0xFF4A: return ppu->wy;
        case 0xFF4B: return ppu->wx;
        /* CGB palette registers */
        case 0xFF68: return ppu->bcps;
        case 0xFF69: return ppu->bg_palette_ram[ppu->bcps & 0x3F];
        case 0xFF6A: return ppu->ocps;
        case 0xFF6B: return ppu->obj_palette_ram[ppu->ocps & 0x3F];
        default: return 0xFF;
    }
}

void ppu_write_register(GBPPU* ppu, GBContext* ctx, uint16_t addr, uint8_t value) {
    static int ppu_write_count = 0;
    ppu_write_count++;
    
    /* Only log first 100 and special values */
    if (ppu_write_count <= 100 || (addr == 0xFF40 && (value == 0x91 || value == 0x00))) {
        DBG_REGS("PPU write #%d: addr=0x%04X value=0x%02X (A=0x%02X)", 
                 ppu_write_count, addr, value, ctx->a);
    }
    
    switch (addr) {
        case 0xFF40:
            DBG_REGS("LCDC: 0x%02X -> 0x%02X (LCD=%s, BG=%s, OBJ=%s)", 
                     ppu->lcdc, value,
                     (value & 0x80) ? "ON" : "OFF",
                     (value & 0x01) ? "ON" : "OFF", 
                     (value & 0x02) ? "ON" : "OFF");
            /* Check if LCD is being turned off */
            if ((ppu->lcdc & LCDC_LCD_ENABLE) && !(value & LCDC_LCD_ENABLE)) {
                /* LCD turned off - reset to line 0 */
                ppu->ly = 0;
                ppu->window_line = 0;
                ppu->window_triggered = false;
                ppu->mode = PPU_MODE_HBLANK; /* Mode 0 */
                ppu->mode_cycles = 0;
                ctx->io[0x44] = 0;
                /* Clear frame ready to avoid stale frame rendering */
                ppu->frame_ready = false;
                DBG_REGS("LCD turned OFF - reset LY to 0");
            }
            if (ppu->lcdc != value) ppu->vis_gen++;
            ppu->lcdc = value;
            break;
        case 0xFF41:
            /* Bits 0-2 are read-only */
            ppu->stat = (ppu->stat & 0x07) | (value & 0x78);
            break;
        case 0xFF42: if (ppu->scy != value) ppu->vis_gen++; ppu->scy = value; break;
        case 0xFF43: if (ppu->scx != value) ppu->vis_gen++; ppu->scx = value; break;
        case 0xFF45: 
            ppu->lyc = value;
            /* Immediately check for LYC match */
            if (ppu->lcdc & LCDC_LCD_ENABLE) {
                update_stat(ppu, ctx);
                check_stat_interrupt(ppu, ctx);
            }
            break;
        case 0xFF46:
            /* OAM DMA transfer */
            DBG_REGS("DMA transfer from 0x%04X", (uint16_t)(value << 8));
            ppu->dma = value;
            {
                uint16_t src = value << 8;
                for (int i = 0; i < OAM_SIZE; i++) {
                    uint8_t b = gb_read8(ctx, src + i);
                    if (ctx->oam[i] != b) { ctx->oam[i] = b; ppu->vis_gen++; }
                }
            }
            break;
        case 0xFF47: 
            DBG_REGS("BGP palette: 0x%02X -> 0x%02X", ppu->bgp, value);
            /* BGP uniform color logging disabled */
            if (ppu->bgp != value) ppu->vis_gen++;
            ppu->bgp = value;
            break;
        case 0xFF48: if (ppu->obp0 != value) ppu->vis_gen++; ppu->obp0 = value; break;
        case 0xFF49: if (ppu->obp1 != value) ppu->vis_gen++; ppu->obp1 = value; break;
        case 0xFF4A: if (ppu->wy != value) ppu->vis_gen++; ppu->wy = value; break;
        case 0xFF4B: if (ppu->wx != value) ppu->vis_gen++; ppu->wx = value; break;
        /* CGB palette registers */
        case 0xFF68: ppu->bcps = value; break;
        case 0xFF69: {
            uint8_t idx = ppu->bcps & 0x3F;
            if (ppu->bg_palette_ram[idx] != value) ppu->vis_gen++;
            ppu->bg_palette_ram[idx] = value;
            ppu->bg_pal16[idx >> 1] = pal_entry(ppu->bg_palette_ram, idx >> 1);
            if (ppu->bcps & 0x80) { /* Auto-increment, bit 6 can overflow */
                ppu->bcps = 0x80 | (((ppu->bcps & 0x7F) + 1) & 0x7F);
            }
            break;
        }
        case 0xFF6A: ppu->ocps = value; break;
        case 0xFF6B: {
            uint8_t idx = ppu->ocps & 0x3F;
            if (ppu->obj_palette_ram[idx] != value) ppu->vis_gen++;
            ppu->obj_palette_ram[idx] = value;
            ppu->obj_pal16[idx >> 1] = pal_entry(ppu->obj_palette_ram, idx >> 1);
            if (ppu->ocps & 0x80) { /* Auto-increment, bit 6 can overflow */
                ppu->ocps = 0x80 | (((ppu->ocps & 0x7F) + 1) & 0x7F);
            }
            break;
        }
    }
}

/* ============================================================================
 * Frame Handling
 * ========================================================================== */

bool ppu_frame_ready(GBPPU* ppu) {
    return ppu->frame_ready;
}

void ppu_clear_frame_ready(GBPPU* ppu) {
    ppu->frame_ready = false;
}

const uint16_t* ppu_get_framebuffer16(GBPPU* ppu) {
    return ppu->fb16;
}
