// SPDX-License-Identifier: MIT
#ifndef ZCORE_LCD_BUS_H
#define ZCORE_LCD_BUS_H
#include <stdint.h>

#define LCD_RST (1u << 8)
#define LCD_CS  (1u << 11)
#define LCD_RS  (1u << 12)
#define LCD_WR  (1u << 13)
#define LCD_RD  (1u << 14)
#define LCD_GPIO_MASK 0x79ffu

void lcd_bus_init(void);
void lcd_bus_select(int selected);
void lcd_bus_write(int data, uint8_t byte);
void lcd_bus_delay_us(uint32_t us);
void lcd_bus_fill(uint16_t color, unsigned pixels);
void lcd_bus_pixels565(const uint16_t *pixels, unsigned count);
void lcd_bus_pixels332(const uint8_t *pixels, unsigned count);
#endif
