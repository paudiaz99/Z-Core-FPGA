// SPDX-License-Identifier: MIT
#ifndef ZCORE_LCD_H
#define ZCORE_LCD_H

#include <stdint.h>

#define LCD_WIDTH 320
#define LCD_HEIGHT 240
#ifndef LCD_MADCTL
#define LCD_MADCTL 0xe8
#endif
#define LCD_RGB565(r,g,b) ((uint16_t)((((r) & 0xf8) << 8) | \
                                    (((g) & 0xfc) << 3) | ((b) >> 3)))

void lcd_init(void);
int lcd_fill_rect(unsigned x, unsigned y, unsigned w, unsigned h, uint16_t color);
int lcd_blit_rgb565(unsigned x, unsigned y, unsigned w, unsigned h,
                    const uint16_t *pixels, unsigned stride_pixels);
int lcd_blit_rgb332(unsigned x, unsigned y, unsigned w, unsigned h,
                    const uint8_t *pixels, unsigned stride_pixels);
uint16_t lcd_rgb332_to_rgb565(uint8_t pixel);

#endif
