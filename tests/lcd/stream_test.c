// SPDX-License-Identifier: MIT
// Interpret WR edges produced by the actual C GPIO backend as an LCD would.
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "lcd.h"
#include "lcd_bus.h"

static uint32_t pins=0x400, direction=0x200, ticks;
static unsigned count, commands, reset_seen, reset_release, expected_params;
static unsigned x0,x1,y0,y1,cursor_x,cursor_y,param_index,bytes,pixel_high;
static unsigned cmd, params[4], have_high, display_on, pixel_format, madctl;
static uint16_t framebuffer[LCD_HEIGHT][LCD_WIDTH];
static FILE *trace;

uint32_t mock_read(unsigned offset) { return offset==8 ? direction : pins; }
void mock_pause(void) { ticks+=8; }
uint32_t mock_cycles(void) { ticks+=10000; return ticks; }

static void byte_received(unsigned data, unsigned value)
{
    ++bytes;
    if (!data) {
        assert(!expected_params);
        assert(!have_high);
        cmd=value; ++commands; param_index=0;
        expected_params = cmd==0x2a || cmd==0x2b ? 4 :
                          cmd==0x36 || cmd==0x3a ? 1 : 0;
        if (cmd==0x29) display_on=1;
        if (cmd==0x2c) { cursor_x=x0; cursor_y=y0; }
        return;
    }
    if (expected_params) {
        params[param_index++]=value;
        if (--expected_params) return;
        if (cmd==0x3a) pixel_format=value;
        if (cmd==0x36) madctl=value;
        if (cmd==0x2a) { x0=params[0]*256+params[1]; x1=params[2]*256+params[3]; }
        if (cmd==0x2b) { y0=params[0]*256+params[1]; y1=params[2]*256+params[3]; }
        return;
    }
    assert(cmd==0x2c && display_on && pixel_format==0x55 && madctl==LCD_MADCTL);
    if (!have_high) { pixel_high=value; have_high=1; return; }
    assert(cursor_x<LCD_WIDTH && cursor_y<LCD_HEIGHT);
    framebuffer[cursor_y][cursor_x]=(uint16_t)(pixel_high*256+value);
    have_high=0; ++count;
    if (++cursor_x>x1) { cursor_x=x0; if (++cursor_y>y1) cursor_y=y0; }
}

void mock_write(unsigned offset, uint32_t value)
{
    fprintf(trace,"%x %08x\n",offset,value);
    // Existing SCL held low (output), SDA released high (input) must survive.
    assert((LCD_GPIO_MASK & 0x600)==0);
    assert((value & 0x600)==(offset==8 ? 0x200u : 0x400u));
    if (offset==8) {
        assert((pins & (LCD_RST|LCD_CS|LCD_RS|LCD_WR|LCD_RD))==
               (LCD_RST|LCD_CS|LCD_RS|LCD_WR|LCD_RD));
        direction=value;
        return;
    }
    assert(offset==0 && (value & LCD_RD));
    if ((direction & LCD_GPIO_MASK)==LCD_GPIO_MASK) {
        if (!(value & LCD_RST)) reset_seen=ticks;
        if (!(pins & LCD_RST) && (value & LCD_RST)) {
            assert(ticks-reset_seen>=1000000u); // >=20 ms
            reset_release=ticks;
        }
        if (!(value & LCD_WR)) {
            assert((value & (LCD_CS|LCD_RST))==LCD_RST);
            assert((pins & (LCD_RS|0xff))==(value & (LCD_RS|0xff)));
        }
        if (!(pins & LCD_WR) && (value & LCD_WR)) {
            assert((value & (LCD_CS|LCD_RST))==LCD_RST);
            assert((pins & (LCD_RS|0xff))==(value & (LCD_RS|0xff)));
            assert(ticks-reset_release>=7500000u);
            byte_received(!!(value & LCD_RS),value&0xff);
        }
    }
    pins=value;
}

int main(int argc, char **argv)
{
    assert(argc==2);
    trace=fopen(argv[1],"w"); assert(trace);
    lcd_init();
    assert(display_on && pixel_format==0x55 && madctl==LCD_MADCTL && commands==7);
    assert(pins & LCD_CS);
    assert(lcd_fill_rect(0,0,LCD_WIDTH,LCD_HEIGHT,0x1234));
    assert(count==LCD_WIDTH*LCD_HEIGHT);
    for (unsigned y=0;y<LCD_HEIGHT;++y)
        for (unsigned x=0;x<LCD_WIDTH;++x) assert(framebuffer[y][x]==0x1234);
    assert(lcd_fill_rect(319,239,1,1,0xf800));
    assert(framebuffer[239][319]==0xf800);
    const uint16_t rgb[] = {0xf800,0x07e0,0xdead,0x001f,0xffff,0xbeef};
    assert(lcd_blit_rgb565(1,2,2,2,rgb,3));
    assert(framebuffer[2][1]==0xf800 && framebuffer[2][2]==0x07e0);
    assert(framebuffer[3][1]==0x001f && framebuffer[3][2]==0xffff);
    const uint8_t packed[] = {0xe0,0x1c,0x03,0xff};
    assert(lcd_blit_rgb332(0,20,4,1,packed,4));
    assert(framebuffer[20][0]==0xf800 && framebuffer[20][1]==0x07e0);
    assert(framebuffer[20][2]==0x001f && framebuffer[20][3]==0xffff);
    assert(lcd_rgb332_to_rgb565(0)==0);
    unsigned before=bytes;
    assert(!lcd_fill_rect(320,0,1,1,0));
    assert(!lcd_fill_rect(319,0,2,1,0));
    assert(!lcd_fill_rect(0,239,1,2,0));
    assert(!lcd_fill_rect(0,0,0,1,0));
    assert(!lcd_fill_rect(~0u,0,1,1,0));
    assert(!lcd_blit_rgb565(0,0,2,1,rgb,1));
    assert(!lcd_blit_rgb565(0,0,1,1,NULL,1));
    assert(!lcd_blit_rgb565(0,0,1,1,rgb,~0u));
    assert(bytes==before && !have_high && !expected_params && (pins & LCD_CS));
    fclose(trace);
    printf("PASS: LCD initialization, reset timing, full frame, RGB565 byte order, "
           "stride, RGB332 conversion, bounds and 1602 I2C data/direction preservation (%u pixels)\n",count);
    return 0;
}
