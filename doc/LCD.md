# WPSH412 LCD on DE10-Lite

The panel is a Whadda/Velleman WPSH412. It uses an ILI9341 and an 8-bit parallel bus, not VGA. The demo runs at 320 by 240 in landscape, RGB565, two bytes per pixel. The hardware writer on the same wires is in [LCD_ACCEL.md](LCD_ACCEL.md).

The buffers on the shield are marked LVC245, so the FPGA pins stay at 3.3 V. Do not plug the shield into the Arduino headers. This software uses the JP1 pins below.

## Power check

1. With power off, connect shield GND to JP1 pin 12 and shield 5V to JP1 pin 11. Leave 3V3 unconnected. Do not tie 5V to 3V3.
2. Power the board and measure the buffer supply. On a 20-pin LVC245, VCC is pin 20 and GND is pin 10. Expect about 3.3 V.
3. If that supply is missing or is 5 V, stop. Do not drive an FPGA pin with 5 V.
4. Power off, then connect the signals below. Keep the wires short.

## Wiring

J1 and J2 on the LCD are not JP1 on the FPGA. JP1 is the 40-pin GPIO header. Find the pin-1 mark before you wire it.

| LCD marking | GPIO bit | JP1 pin | FPGA pin |
|---|---|---:|---|
| LCD_D0 | 0 | 1 | V10 |
| LCD_D1 | 1 | 2 | W10 |
| LCD_D2 | 2 | 3 | V9 |
| LCD_D3 | 3 | 4 | W9 |
| LCD_D4 | 4 | 5 | V8 |
| LCD_D5 | 5 | 6 | W8 |
| LCD_D6 | 6 | 7 | V7 |
| LCD_D7 | 7 | 8 | W7 |
| LCD_RST | 8 | 13 | W5 |
| LCD_CS | 11 | 16 | W13 |
| LCD_RS | 12 | 17 | W12 |
| LCD_WR | 13 | 18 | AB13 |
| LCD_RD | 14 | 19 | AB12 |
| GND | supply | 12 or 30 | — |
| 5V | shield supply | 11 | — |

UART uses JP1 pins 9 and 10. The 2x16 character display uses pin 14 (SCL, GPIO 9) and pin 15 (SDA, GPIO 10). Do not connect the TFT to those pins. Leave the SD card pins and the unsoldered 2x9 connector open. `LCD_RD` stays high. The design does not read the controller ID.

The QSF sets these pins to 3.3 V LVTTL and enables weak pull-ups on RST, CS, WR and RD. External 10 kΩ pull-ups to 3.3 V hold those lines before the FPGA is configured.

## Build and run

```sh
make lcd-test
make test-lcd
make fpga
python3 scripts/upload.py /dev/ttyUSB0 build/lcd/lcd_test.bin --reset
```

The bootloader uses 115200 baud. `LCD_DEMO_READY` means the program finished its writes. It is not a read from the panel. Exit the uploader with Ctrl-C, then open the console. It does not reset the board.

```sh
python3 scripts/console.py --port /dev/ttyUSB0 --interactive
```

`b` draws dimmer color bars. `r` sends one full RGB332 frame. Ctrl-] leaves the console. The demo keeps running until you reset the board.

`lcd_blit_rgb332` can copy a software framebuffer. It does not read the VGA scanout. The demo leaves GPIO 9 and 10 alone so the character display can still use them.

## Character display

The 2x16 display is a separate HD44780 on an I2C backpack, usually at address 0x27 or 0x3f. The bare-metal demo stops Linux, so the status monitor is not running at the same time.

## What was checked

A host model and an RTL replay of the C program checked pixel order, bounds and the I2C pins. On the board, the bars, the gradient and the moving square were visible. A full generated frame took about 333 ms, and a full clear took about 282 ms. Those times include the CPU writes. They are not the panel refresh rate.

Logs from that bring-up are in `build/lcd/`.

If the UART does not sync, check power, RX, TX and GND, and program the bitstream first. If the backlight is on and the picture stays white, check the buffer supply, reset, CS, RS, WR and the data wires.

## Sources

- [WPSH412 product page](https://www.velleman.eu/products/view/2-8-inch-touch-screen-for-uno-mega-development-board-wpsh412/?country=be&id=459242&lang=en)
- [VMA412 manual](https://cdn.velleman.eu/downloads/29/vma412_a4v02.pdf)
- [ILI9341 datasheet](https://www.olimex.com/Products/ARM/ST/STM32-LCD/resources/ILI9341.pdf)
- [DE10-Lite manual](https://e2e.ti.com/cfs-file/__key/communityserver-discussions-components-files/73/DE10_2D00_Lite_5F00_User_5F00_Manual.pdf)
- [LVC245 datasheet](https://www.ti.com/lit/ds/symlink/sn74lvc245a.pdf)
