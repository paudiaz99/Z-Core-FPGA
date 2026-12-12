// SPDX-License-Identifier: MIT
#include "lcd.h"
#include "lcd_bus.h"

static void command(uint8_t cmd)
{
    lcd_bus_write(0, cmd);
}

static void data16(uint16_t data)
{
    lcd_bus_write(1, data >> 8);
    lcd_bus_write(1, data & 0xff);
}

void lcd_init(void)
{
    lcd_bus_init();
    lcd_bus_select(1);
    command(0x01);
    lcd_bus_delay_us(150000);
    command(0x28);
    command(0x3a); lcd_bus_write(1, 0x55);
    command(0x36); lcd_bus_write(1, LCD_MADCTL);
    command(0x13);
    command(0x11);
    lcd_bus_delay_us(150000);
    command(0x29);
    lcd_bus_delay_us(20000);
    lcd_bus_select(0);
}

static int valid_rect(unsigned x, unsigned y, unsigned w, unsigned h)
{
    return w && h && x < LCD_WIDTH && y < LCD_HEIGHT &&
           w <= LCD_WIDTH - x && h <= LCD_HEIGHT - y;
}

static void window(unsigned x, unsigned y, unsigned w, unsigned h)
{
    lcd_bus_select(1);
    command(0x2a); data16(x); data16(x + w - 1);
    command(0x2b); data16(y); data16(y + h - 1);
    command(0x2c);
}

int lcd_fill_rect(unsigned x, unsigned y, unsigned w, unsigned h, uint16_t color)
{
    if (!valid_rect(x,y,w,h)) return 0;
    window(x,y,w,h);
    lcd_bus_fill(color, w*h);
    lcd_bus_select(0);
    return 1;
}

int lcd_blit_rgb565(unsigned x, unsigned y, unsigned w, unsigned h,
                    const uint16_t *pixels, unsigned stride_pixels)
{
    if (!pixels || stride_pixels < w || !valid_rect(x,y,w,h) ||
        stride_pixels > UINT32_MAX / (LCD_HEIGHT * sizeof(*pixels))) return 0;
    window(x,y,w,h);
    for (unsigned row = 0; row < h; ++row)
        lcd_bus_pixels565(pixels + row*stride_pixels, w);
    lcd_bus_select(0);
    return 1;
}

uint16_t lcd_rgb332_to_rgb565(uint8_t pixel)
{
    unsigned r = pixel >> 5, g = (pixel >> 2) & 7, b = pixel & 3;
    return (uint16_t)((((r << 2) | (r >> 1)) << 11) |
                      (((g << 3) | g) << 5) | (b << 3) | (b << 1) | (b >> 1));
}

int lcd_blit_rgb332(unsigned x, unsigned y, unsigned w, unsigned h,
                    const uint8_t *pixels, unsigned stride_pixels)
{
    if (!pixels || stride_pixels < w || !valid_rect(x,y,w,h) ||
        stride_pixels > UINT32_MAX / (LCD_HEIGHT * sizeof(*pixels))) return 0;
    window(x,y,w,h);
    for (unsigned row = 0; row < h; ++row)
        lcd_bus_pixels332(pixels + row*stride_pixels, w);
    lcd_bus_select(0);
    return 1;
}
