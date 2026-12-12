// SPDX-License-Identifier: MIT
#include "lcd.h"
#include "lcd_bus.h"
#include "uart.h"

static uint32_t cycles(void)
{
    uint32_t value;
    __asm__ volatile ("rdcycle %0" : "=r"(value));
    return value;
}

int main(void)
{
    static uint16_t row[LCD_WIDTH];
    static const uint16_t bars[] = {
        0xffff, 0xffe0, 0x07ff, 0x07e0, 0xf81f, 0xf800, 0x001f, 0x0000
    };
    uart_puts("LCD WPSH412 / ILI9341, GPIO write-only, 320x240 RGB565\r\n");
#ifdef LCD_ACCEL
    uart_puts("Hardware FIFO: packed pixels, conversion and fill\r\n");
#endif
    uart_puts("Initializing (controller ID assumed; no readback)...\r\n");
    lcd_init();
    uint32_t start = cycles();
    lcd_fill_rect(0,0,LCD_WIDTH,LCD_HEIGHT,0);
    uart_puts("Full-screen clear, microseconds: ");
    uart_putint((int)((uint32_t)(cycles() - start) / 50u));
    uart_puts("\r\nColor bars and gradient...\r\n");
    for (unsigned i = 0; i < 8; ++i) lcd_fill_rect(i*40,0,40,80,bars[i]);
    for (unsigned y = 0; y < 80; ++y) {
        for (unsigned x = 0; x < LCD_WIDTH; ++x)
            row[x] = LCD_RGB565(x*255/(LCD_WIDTH-1), y*255/79,
                                255-x*255/(LCD_WIDTH-1));
        lcd_blit_rgb565(0,80+y,LCD_WIDTH,1,row,LCD_WIDTH);
    }
    uart_puts("LCD_DEMO_READY: animated square in lower band\r\n");
    int x=0, y=160, dx=3, dy=2;
    unsigned frame=0;
    for (;;) {
        lcd_fill_rect((unsigned)x,(unsigned)y,12,12,0);
        x += dx; y += dy;
        if (x < 0 || x > LCD_WIDTH-12) { dx=-dx; x+=dx; }
        if (y < 160 || y > LCD_HEIGHT-12) { dy=-dy; y+=dy; }
        lcd_fill_rect((unsigned)x,(unsigned)y,12,12,bars[frame++ % 7]);
        lcd_bus_delay_us(20000);
        if (UART_STAT & UART_STAT_RX_VALID) {
            char key = uart_getc();
            if (key == 'b') {
                for (unsigned i=0; i<8; ++i) {
                    uint16_t c = bars[i];
                    uint16_t dim = (uint16_t)((((c >> 11) & 31) >> 2) << 11 |
                                              (((c >> 5) & 63) >> 2) << 5 |
                                              ((c & 31) >> 2));
                    lcd_fill_rect(i*40,0,40,80,dim);
                }
                uart_puts("LCD_DIM_BARS_READY\r\n");
            }
            if (key == 'v') {
                uint8_t *fb=(uint8_t *)0x10000000u;
                uart_puts("Generating SDRAM RGB332 framebuffer...\r\n");
                for (unsigned sy=0; sy<LCD_HEIGHT; ++sy)
                    for (unsigned sx=0; sx<LCD_WIDTH; ++sx)
                        fb[sy*LCD_WIDTH+sx]=(uint8_t)(((sx*7/(LCD_WIDTH-1))<<5) |
                                                     ((sy*7/(LCD_HEIGHT-1))<<2) | (frame&3));
#ifdef LCD_ACCEL
                uint32_t bytes_before=*(volatile uint32_t *)0x0400102cu;
#endif
                start=cycles();
                lcd_blit_rgb332(0,0,LCD_WIDTH,LCD_HEIGHT,fb,LCD_WIDTH);
                uint32_t elapsed=cycles()-start;
                uart_puts("RGB332 SDRAM framebuffer transfer, microseconds: ");
                uart_putint((int)(elapsed/50u)); uart_puts("\r\n");
#ifdef LCD_ACCEL
                uart_puts("LCD bytes physically emitted: ");
                uart_putint((int)(*(volatile uint32_t *)0x0400102cu-bytes_before));
                uart_puts("\r\n");
#endif
                lcd_bus_delay_us(2000000);
                lcd_fill_rect(0,160,LCD_WIDTH,80,0);
            }
            if (key == 'r') {
                uint8_t scanline[LCD_WIDTH];
                start = cycles();
                for (unsigned sy=0; sy<LCD_HEIGHT; ++sy) {
                    for (unsigned sx=0; sx<LCD_WIDTH; ++sx)
                        scanline[sx] = (uint8_t)(((sx*7/(LCD_WIDTH-1)) << 5) |
                                               ((sy*7/(LCD_HEIGHT-1)) << 2) | (frame&3));
                    lcd_blit_rgb332(0,sy,LCD_WIDTH,1,scanline,LCD_WIDTH);
                }
                uart_puts("RGB332 full-frame stream, microseconds: ");
                uart_putint((int)((uint32_t)(cycles()-start)/50u));
                uart_puts("\r\n");
                lcd_bus_delay_us(2000000);
                lcd_fill_rect(0,160,LCD_WIDTH,80,0);
            }
            if (key == 's') {
                uint8_t scanline[LCD_WIDTH];
                uart_puts("LCD_STREAM_START: 120 generated full frames\r\n");
#ifdef LCD_ACCEL
                uint32_t bytes_before=*(volatile uint32_t *)0x0400102cu;
#endif
                start=cycles();
                for (unsigned vf=0; vf<120; ++vf) {
                    for (unsigned sy=0; sy<LCD_HEIGHT; ++sy) {
                        for (unsigned sx=0; sx<LCD_WIDTH; ++sx)
                            scanline[sx]=(uint8_t)((((sx*7/(LCD_WIDTH-1)+vf/4)&7)<<5) |
                                                  (((sy*7/(LCD_HEIGHT-1)+vf/4)&7)<<2) |
                                                  ((vf/8)&3));
                        lcd_blit_rgb332(0,sy,LCD_WIDTH,1,scanline,LCD_WIDTH);
                    }
                }
                uint32_t elapsed=cycles()-start;
                uart_puts("120-frame stream average, microseconds/frame: ");
                uart_putint((int)(elapsed/50u/120u)); uart_puts("\r\n");
#ifdef LCD_ACCEL
                uart_puts("Stream LCD bytes physically emitted: ");
                uart_putint((int)(*(volatile uint32_t *)0x0400102cu-bytes_before));
                uart_puts("\r\n");
#endif
                uart_puts("LCD_STREAM_DONE\r\n");
                lcd_bus_delay_us(2000000);
                lcd_fill_rect(0,160,LCD_WIDTH,80,0);
            }
        }
    }
}
