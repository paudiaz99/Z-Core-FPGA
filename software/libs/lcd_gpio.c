// SPDX-License-Identifier: MIT
#include "lcd_bus.h"
#include "lcd.h"
#ifdef LCD_ACCEL
#include "uart.h"
static inline void lcd_put(unsigned offset, uint32_t value)
{
    *(volatile uint32_t *)(0x04001000u + offset) = value;
}
#endif

#ifndef CPU_HZ
#define CPU_HZ 50000000u
#endif

#ifndef LCD_MMIO_WRITE
#define LCD_MMIO_READ(off) (*(volatile uint32_t *)(0x04001000u + (off)))
static inline void lcd_mmio_write(unsigned offset, uint32_t value)
{
    *(volatile uint32_t *)(0x04001000u + offset) = value;
    __asm__ volatile ("fence iorw, iorw" ::: "memory");
}
#define LCD_MMIO_WRITE(off, value) lcd_mmio_write(off, value)
static inline void lcd_bus_pause(void)
{
    __asm__ volatile (".rept 8\n\tnop\n\t.endr" ::: "memory");
}
#define LCD_BUS_PAUSE() lcd_bus_pause()
static inline uint32_t lcd_cycles(void)
{
    uint32_t value;
    __asm__ volatile ("rdcycle %0" : "=r"(value));
    return value;
}
#define LCD_CYCLES() lcd_cycles()
#endif

static uint32_t pins;

void lcd_bus_delay_us(uint32_t us)
{
    uint32_t start = LCD_CYCLES();
    uint32_t duration = us * (CPU_HZ / 1000000u);
    while ((uint32_t)(LCD_CYCLES() - start) < duration)
        ;
}

void lcd_bus_init(void)
{
    uint32_t direction = LCD_MMIO_READ(8);
    pins = (LCD_MMIO_READ(0) & ~LCD_GPIO_MASK) |
           LCD_RST | LCD_CS | LCD_RS | LCD_WR | LCD_RD;
    LCD_MMIO_WRITE(0, pins);
    LCD_MMIO_WRITE(8, direction | LCD_GPIO_MASK);
    lcd_bus_delay_us(1000);
    pins &= ~LCD_RST;
    LCD_MMIO_WRITE(0, pins);
    lcd_bus_delay_us(20000);
    pins |= LCD_RST;
    LCD_MMIO_WRITE(0, pins);
    lcd_bus_delay_us(150000);
#ifdef LCD_ACCEL
    if (LCD_MMIO_READ(60) != 0x4c434431u) {
        uart_puts("ERROR: LCD1 accelerator bitstream required\r\n");
        for (;;) ;
    }
    LCD_MMIO_WRITE(16, 3);
#endif
}

void lcd_bus_select(int selected)
{
#ifdef LCD_ACCEL
    if (!selected) while (LCD_MMIO_READ(20) & 1u) ;
#else
    if (selected) pins &= ~LCD_CS;
    else pins |= LCD_CS;
    LCD_MMIO_WRITE(0, pins);
    LCD_BUS_PAUSE();
#endif
}

void lcd_bus_write(int data, uint8_t byte)
{
#ifdef LCD_ACCEL
    lcd_put(24, (data ? 0x100u : 0) | byte);
#else
    pins = (pins & ~(0xffu | LCD_RS)) | byte | (data ? LCD_RS : 0);
    LCD_MMIO_WRITE(0, pins);
    LCD_BUS_PAUSE();
    LCD_MMIO_WRITE(0, pins & ~LCD_WR);
    LCD_BUS_PAUSE();
    LCD_MMIO_WRITE(0, pins);
    LCD_BUS_PAUSE();
#endif
}


void lcd_bus_fill(uint16_t color, unsigned pixels)
{
#ifdef LCD_ACCEL
    lcd_put(40, pixels);
    lcd_put(36, color);
#else
    for (unsigned i=0; i<pixels; ++i) {
        lcd_bus_write(1, color >> 8); lcd_bus_write(1, color & 255);
    }
#endif
}

void lcd_bus_pixels565(const uint16_t *pixels, unsigned count)
{
#ifdef LCD_ACCEL
    while (count >= 2) {
        uint32_t pair = pixels[0] | ((uint32_t)pixels[1] << 16);
        lcd_put(28, pair); pixels+=2; count-=2;
    }
#endif
    while (count--) {
        uint16_t c=*pixels++;
        lcd_bus_write(1,c>>8); lcd_bus_write(1,c&255);
    }
}

void lcd_bus_pixels332(const uint8_t *pixels, unsigned count)
{
#ifdef LCD_ACCEL
    typedef uint32_t alias32 __attribute__((may_alias));
    while (count >= 4) {
        uint32_t pack;
        if (((uintptr_t)pixels & 3u)==0) pack=*(const alias32 *)pixels;
        else pack=pixels[0] | ((uint32_t)pixels[1]<<8) |
                  ((uint32_t)pixels[2]<<16) | ((uint32_t)pixels[3]<<24);
        lcd_put(32,pack); pixels+=4; count-=4;
    }
#endif
    while (count--) {
        uint16_t c=lcd_rgb332_to_rgb565(*pixels++);
        lcd_bus_write(1,c>>8); lcd_bus_write(1,c&255);
    }
}
